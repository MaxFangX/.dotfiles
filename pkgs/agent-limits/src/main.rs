//! `agent-limits`: shows how much of the Claude and Codex subscriptions is
//! used, and says which model family a new worker should start on.
//!
//! Fable use counts toward two weekly Claude limits: its own and the one all
//! Claude models share. Opus workers use only the shared one, so they start
//! only while it is at most `--max-lead` points ahead of Fable's. Otherwise
//! new workers start on Astra, which saves the shared limit for Fable.
//!
//! The numbers come from `paseo usage`, so this needs a running Paseo daemon
//! and never reads credentials.

use std::{
    io::{self, Write},
    process::ExitCode,
};

use anyhow::Context;
use chrono::{DateTime, Utc};
use clap::Parser;
use serde::{Deserialize, Serialize};

/// The window of a 5-hour session, shared by all of a subscription's models.
const SESSION: &str = "five_hour";
/// The weekly window shared by all of a subscription's models.
const WEEKLY: &str = "weekly";
/// The weekly window for Fable alone.
const WEEKLY_FABLE: &str = "weekly_model_fable";

fn main() -> ExitCode {
    let args = AgentLimitsArgs::parse();
    match args.run(&mut io::stdout().lock()) {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("Error: {err:#}");
            ExitCode::FAILURE
        }
    }
}

/// Show Claude and Codex usage, and which model to start a new worker on.
#[derive(Parser)]
#[command(name = "agent-limits", version)]
struct AgentLimitsArgs {
    /// Start Opus only if Claude's weekly usage is at most this many points
    /// ahead of Fable's
    #[arg(long, default_value_t = 3.0)]
    max_lead: f64,
    /// Fetch new numbers instead of using Paseo's cache
    #[arg(long)]
    refresh: bool,
    /// Print JSON
    #[arg(long)]
    json: bool,
}

/// What we print: the pick, and the usage behind it.
#[derive(Serialize)]
struct Summary {
    /// `None` if new workers shouldn't start on either family.
    start: Option<Family>,
    reason: String,
    claude: Option<Usage>,
    codex: Option<Usage>,
}

/// A family of worker models, each on its own subscription.
#[derive(Copy, Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
enum Family {
    /// On the Claude subscription.
    Opus,
    /// On the Codex subscription.
    Astra,
}

/// One subscription's usage.
#[derive(Serialize)]
struct Usage {
    as_of: DateTime<Utc>,
    /// Only windows that haven't reset since `as_of`.
    windows: Vec<Window>,
}

/// One usage limit and how much of it is used.
#[derive(Clone, Serialize, Deserialize)]
#[serde(rename_all(deserialize = "camelCase"))]
struct Window {
    id: String,
    label: String,
    used_pct: f64,
    resets_at: Option<DateTime<Utc>>,
}

/// An entry of `paseo usage --json`.
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct PaseoUsage {
    source_id: String,
    #[serde(flatten)]
    latest: PaseoFetch,
    /// Set when the latest fetch failed and an earlier one didn't.
    last_successful: Option<PaseoFetch>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct PaseoFetch {
    fetched_at: DateTime<Utc>,
    report: PaseoReport,
}

#[derive(Deserialize)]
struct PaseoReport {
    status: String,
    #[serde(default)]
    windows: Vec<Window>,
}

// --- impl AgentLimitsArgs --- //

impl AgentLimitsArgs {
    fn run(self, out: &mut impl Write) -> anyhow::Result<()> {
        let mut paseo_args = vec!["usage", "--json"];
        if self.refresh {
            paseo_args.push("--refresh");
        }
        let json = duct::cmd("paseo", paseo_args)
            .read()
            .context("Failed to run `paseo usage`")?;

        let summary = Summary::new(&json, self.max_lead, Utc::now())?;
        if self.json {
            writeln!(out, "{}", serde_json::to_string_pretty(&summary)?)?;
        } else {
            summary.write_human(out)?;
        }
        Ok(())
    }
}

// --- impl Summary --- //

impl Summary {
    fn new(
        paseo_json: &str,
        max_lead: f64,
        now: DateTime<Utc>,
    ) -> anyhow::Result<Self> {
        let entries = serde_json::from_str::<Vec<PaseoUsage>>(paseo_json)
            .context("Failed to parse `paseo usage` output")?;
        let claude = Usage::find(&entries, "claude", now);
        let codex = Usage::find(&entries, "codex", now);
        let (start, reason) = pick(claude.as_ref(), codex.as_ref(), max_lead);
        Ok(Self {
            start,
            reason,
            claude,
            codex,
        })
    }

    fn write_human(&self, out: &mut impl Write) -> io::Result<()> {
        for (name, usage) in [("Claude", &self.claude), ("Codex", &self.codex)]
        {
            match usage {
                Some(usage) => usage.write_human(name, out)?,
                None => writeln!(out, "{name}: usage unknown")?,
            }
        }
        let start = match self.start {
            Some(Family::Opus) => "Opus (Claude)",
            Some(Family::Astra) => "Astra (Codex)",
            None => "neither; keep using the workers you have",
        };
        writeln!(out, "\nStart new workers on: {start}")?;
        writeln!(out, "Why: {}", self.reason)
    }
}

// --- impl Usage --- //

impl Usage {
    /// The source's last successful fetch. With several accounts, this is the
    /// first one Paseo lists that has numbers.
    fn find(
        entries: &[PaseoUsage],
        source_id: &str,
        now: DateTime<Utc>,
    ) -> Option<Self> {
        let fetch = entries
            .iter()
            .filter(|entry| entry.source_id == source_id)
            .flat_map(|entry| {
                [Some(&entry.latest), entry.last_successful.as_ref()]
            })
            .flatten()
            .find(|fetch| fetch.report.status == "available")?;
        let windows = fetch
            .report
            .windows
            .iter()
            .filter(|window| window.resets_at.is_none_or(|at| at > now))
            .cloned()
            .collect();
        Some(Self {
            as_of: fetch.fetched_at,
            windows,
        })
    }

    fn used_pct(&self, id: &str) -> Option<f64> {
        let window = self.windows.iter().find(|window| window.id == id)?;
        Some(window.used_pct)
    }

    /// Whether a limit that stops every model on the subscription is used up.
    fn is_used_up(&self) -> bool {
        [SESSION, WEEKLY]
            .into_iter()
            .filter_map(|id| self.used_pct(id))
            .any(|pct| pct >= 100.0)
    }

    fn write_human(&self, name: &str, out: &mut impl Write) -> io::Result<()> {
        writeln!(out, "{name}, as of {}", self.as_of.format("%H:%MZ"))?;
        for window in &self.windows {
            write!(out, "  {:<16}{:>4}%", window.label, window.used_pct)?;
            if let Some(at) = window.resets_at {
                write!(out, "  resets {}", at.format("%a %b %-d %H:%MZ"))?;
            }
            writeln!(out)?;
        }
        Ok(())
    }
}

/// Picks the family to start a new worker on, and says why.
fn pick(
    claude: Option<&Usage>,
    codex: Option<&Usage>,
    max_lead: f64,
) -> (Option<Family>, String) {
    let (opus_ok, reason) = check_opus(claude, max_lead);
    if opus_ok {
        return (Some(Family::Opus), reason);
    }
    // If Codex's usage is unknown, still try it.
    if codex.is_some_and(Usage::is_used_up) {
        return (None, format!("{reason} Codex's limit is used up too."));
    }
    (Some(Family::Astra), reason)
}

/// Whether a new worker may start on Opus, and why.
fn check_opus(claude: Option<&Usage>, max_lead: f64) -> (bool, String) {
    let Some(claude) = claude else {
        return (false, "Claude's usage is unknown.".to_owned());
    };
    if claude.is_used_up() {
        return (false, "Claude's limit is used up.".to_owned());
    }
    let (Some(weekly), Some(fable)) =
        (claude.used_pct(WEEKLY), claude.used_pct(WEEKLY_FABLE))
    else {
        return (false, "Claude's weekly usage is unknown.".to_owned());
    };
    let reason = format!(
        "Claude's weekly usage is {weekly}% and Fable's is {fable}%. Opus \
         needs the weekly one to be at most {max_lead} points ahead."
    );
    (weekly - fable <= max_lead, reason)
}

#[cfg(test)]
mod test {
    use clap::CommandFactory;

    use super::*;

    const NOW: &str = "2027-01-01T12:00:00Z";
    const LATER: &str = "2027-01-02T07:00:00+00:00";

    /// Verify the clap command tree (arg ids, defaults).
    #[test]
    fn verify_cli() {
        AgentLimitsArgs::command().debug_assert();
    }

    fn available(windows: &[(&str, f64, &str)]) -> serde_json::Value {
        let windows = windows
            .iter()
            .map(|(id, used_pct, resets_at)| {
                serde_json::json!({
                    "id": id,
                    "label": id,
                    "usedPct": used_pct,
                    "resetsAt": resets_at,
                })
            })
            .collect::<Vec<_>>();
        serde_json::json!({ "status": "available", "windows": windows })
    }

    fn entry(source: &str, report: serde_json::Value) -> serde_json::Value {
        serde_json::json!({
            "sourceId": source,
            "fetchedAt": NOW,
            "report": report,
        })
    }

    fn claude(weekly: f64, fable: f64) -> serde_json::Value {
        let windows = [(WEEKLY, weekly, LATER), (WEEKLY_FABLE, fable, LATER)];
        entry("claude", available(&windows))
    }

    fn codex(weekly: f64) -> serde_json::Value {
        entry("codex", available(&[(WEEKLY, weekly, LATER)]))
    }

    fn summary(entries: &[serde_json::Value]) -> Summary {
        let json = serde_json::to_string(entries).unwrap();
        Summary::new(&json, 3.0, NOW.parse().unwrap()).unwrap()
    }

    fn start(entries: &[serde_json::Value]) -> Option<Family> {
        summary(entries).start
    }

    #[test]
    fn opus_may_lead_fable_by_3() {
        let opus = Some(Family::Opus);
        let astra = Some(Family::Astra);

        // Right after the weekly reset
        assert_eq!(start(&[claude(0.0, 0.0), codex(9.0)]), opus);
        assert_eq!(start(&[claude(35.0, 40.0), codex(9.0)]), opus);
        assert_eq!(start(&[claude(43.0, 40.0), codex(9.0)]), opus);
        assert_eq!(start(&[claude(44.0, 40.0), codex(9.0)]), astra);
        assert_eq!(start(&[claude(100.0, 100.0), codex(9.0)]), astra);
    }

    #[test]
    fn used_up() {
        assert_eq!(
            start(&[claude(35.0, 40.0), codex(100.0)]),
            Some(Family::Opus)
        );
        assert_eq!(start(&[claude(50.0, 40.0), codex(100.0)]), None);

        // A used-up session stops Opus even if the weekly rule allows it.
        let windows = [
            (SESSION, 100.0, LATER),
            (WEEKLY, 35.0, LATER),
            (WEEKLY_FABLE, 40.0, LATER),
        ];
        let no_session = entry("claude", available(&windows));
        assert_eq!(start(&[no_session, codex(9.0)]), Some(Family::Astra));
    }

    #[test]
    fn unknown_usage_falls_back_to_astra() {
        let astra = Some(Family::Astra);
        let error = serde_json::json!({ "status": "error", "error": "429" });

        assert_eq!(start(&[]), astra);
        assert_eq!(start(&[entry("claude", error.clone())]), astra);

        // Numbers from before a reset say nothing about the current week.
        let past = "2027-01-01T07:00:00Z";
        let windows = [(WEEKLY, 35.0, past), (WEEKLY_FABLE, 40.0, past)];
        assert_eq!(start(&[entry("claude", available(&windows))]), astra);
    }

    #[test]
    fn failed_fetch_uses_the_last_successful_one() {
        let mut failed = claude(35.0, 40.0);
        failed["lastSuccessful"] = serde_json::json!({
            "fetchedAt": "2027-01-01T11:00:00Z",
            "report": failed["report"].take(),
        });
        failed["report"] =
            serde_json::json!({ "status": "error", "error": "429" });

        let summary = summary(&[failed]);
        assert_eq!(summary.start, Some(Family::Opus));
        let as_of = summary.claude.unwrap().as_of;
        assert_eq!(as_of.to_rfc3339(), "2027-01-01T11:00:00+00:00");
    }
}
