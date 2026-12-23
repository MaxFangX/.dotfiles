//! Codex has no separate Read tool. Keep shell results intact and remind
//! the model to batch reads. The countdown is padded like Claude's and
//! resets each turn, independently of automatic compaction.

use std::{
    fs::{self, OpenOptions},
    io::{Read, Seek},
    os::unix::fs::OpenOptionsExt,
    path::PathBuf,
};

use serde::{Deserialize, Serialize};
use serde_json::json;

const BUDGET: u64 = 15_000_000;
const REMINDER: &str = "Batch independent reads in one shell command.";

#[derive(Deserialize)]
struct Hook {
    session_id: String,
    turn_id: String,
    hook_event_name: Event,
    status: Option<String>,
    token_usage: Option<Usage>,
    tool_name: Option<String>,
    tool_input: Option<serde_json::Value>,
}

#[derive(Deserialize)]
enum Event {
    PreModelRequest,
    PostModelRequest,
    PostToolUse,
}

#[derive(Deserialize)]
struct Usage {
    total_tokens: u64,
}

// A single locked file per session, shared by concurrent tool results.
// Never store the hook payload, command, or tool output.
#[derive(Default, Deserialize, Serialize)]
struct State {
    turn: String,
    remaining: u64,
    previous_read: bool,
    // None until the first tool, false for a non-read or multiple tools.
    current_read: Option<bool>,
}

impl State {
    fn update(&mut self, hook: &Hook) -> Option<String> {
        // A fast tool can finish before PostModelRequest. Start the batch
        // here and let any late usage count toward the next reminder.
        if matches!(hook.hook_event_name, Event::PreModelRequest) {
            if self.turn != hook.turn_id {
                *self = Self {
                    turn: hook.turn_id.clone(),
                    remaining: BUDGET,
                    ..Self::default()
                };
            }
            self.previous_read = self.current_read.take() == Some(true);
            return None;
        }
        if self.turn != hook.turn_id {
            return None;
        }
        if matches!(hook.hook_event_name, Event::PostModelRequest) {
            if hook.status.as_deref() == Some("completed") {
                let used = hook.token_usage.as_ref()?.total_tokens;
                self.remaining = self.remaining.saturating_sub(used);
            }
            return None;
        }

        if self.current_read.is_some() {
            self.current_read = Some(false);
            return None;
        }
        let read = hook.tool_name.as_deref() == Some("Bash")
            && hook
                .tool_input
                .as_ref()
                .and_then(|v| v.get("command"))
                .and_then(|v| v.as_str())
                .is_some_and(single_file);
        self.current_read = Some(read);
        let mut messages = Vec::new();
        if self.remaining > 0 {
            let n = self.remaining;
            messages
                .push(format!("<total_tokens>{n} tokens left</total_tokens>"));
        }
        if read && self.previous_read {
            messages.push(REMINDER.to_owned());
        }
        (!messages.is_empty()).then(|| messages.join("\n"))
    }
}

fn single_file(command: &str) -> bool {
    super::matches_read(command, |prog, args| {
        // Ignore scripts and counts when checking for multiple operands.
        let mut args = args.iter().map(String::as_str);
        let mut script = prog == "sed";
        let mut file = None;
        while let Some(arg) = args.next() {
            match (prog, arg) {
                ("head" | "tail", "-n" | "-c" | "--lines" | "--bytes") => {
                    args.next();
                }
                ("sed", "-e" | "--expression") => {
                    args.next();
                    script = false;
                }
                (_, opt) if opt.starts_with('-') => {}
                _ if script => script = false,
                _ if file.is_some() => return false,
                _ => file = Some(arg),
            }
        }
        file.is_some_and(|f| !f.contains(['*', '?', '[', '{', '$']))
    })
}

pub(super) fn handle(input: &str) -> Option<String> {
    let hook: Hook = serde_json::from_str(input).ok()?;
    let id = &hook.session_id;
    if id.is_empty() || !id.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-')
    {
        return None;
    }
    let cache = std::env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .filter(|path| path.is_absolute())
        .or_else(|| std::env::home_dir().map(|p| p.join(".cache")))?;
    let dir = cache.join("codex-context");
    fs::create_dir_all(&dir).ok()?;
    let mut file = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .mode(0o600)
        .open(dir.join(id))
        .ok()?;
    file.lock().ok()?;
    let mut buf = String::new();
    file.read_to_string(&mut buf).ok()?;
    let mut state: State = serde_json::from_str(&buf).unwrap_or_default();
    let message = state.update(&hook);
    file.rewind().ok()?;
    file.set_len(0).ok()?;
    serde_json::to_writer(file, &state).ok()?;
    Some(
        json!({
            "hookSpecificOutput": {
                "hookEventName": "PostToolUse",
                "additionalContext": message?,
            }
        })
        .to_string(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn event(name: &str) -> Hook {
        serde_json::from_value(json!({
            "session_id": "abc",
            "turn_id": "first",
            "hook_event_name": name,
        }))
        .unwrap()
    }

    fn read(command: &str) -> Hook {
        Hook {
            tool_name: Some("Bash".into()),
            tool_input: Some(json!({"command": command})),
            ..event("PostToolUse")
        }
    }

    fn usage(tokens: u64) -> Hook {
        Hook {
            status: Some("completed".into()),
            token_usage: Some(Usage {
                total_tokens: tokens,
            }),
            ..event("PostModelRequest")
        }
    }

    #[test]
    fn one_counter_per_request_even_if_usage_is_late() {
        let mut state = State::default();
        let start = event("PreModelRequest");
        let tool = event("PostToolUse");
        assert!(state.update(&start).is_none());
        assert!(state.update(&tool).unwrap().contains("15000000"));
        assert!(state.update(&usage(20)).is_none());
        assert!(state.update(&tool).is_none());
        state.update(&start);
        state.update(&usage(100));
        assert!(state.update(&tool).unwrap().contains("14999880"));
        state.update(&start);
        state.update(&usage(BUDGET));
        assert!(state.update(&tool).is_none());
    }

    #[test]
    fn new_turn_resets_reads_and_ignores_old_usage() {
        let mut state = State::default();
        let mut start = event("PreModelRequest");
        let mut tool = read("cat a");
        state.update(&start);
        state.update(&usage(1));
        state.update(&tool);
        start.turn_id = "second".into();
        tool.turn_id = start.turn_id.clone();
        state.update(&start);
        state.update(&usage(55));
        assert_eq!(
            state.update(&tool).unwrap(),
            "<total_tokens>15000000 tokens left</total_tokens>"
        );
    }

    #[test]
    fn remind_only_after_consecutive_reads() {
        let mut state = State::default();
        let start = event("PreModelRequest");
        for (cmd, expected) in [
            ("cat a", false),
            ("head -1 b", true),
            ("cat a b", false),
            ("sed -n '1,9p' c", false),
            ("git status", false),
            ("cat d", false),
        ] {
            state.update(&start);
            let msg = state.update(&read(cmd)).unwrap();
            assert_eq!(msg.contains(REMINDER), expected, "{cmd}");
        }
        // A second tool in the same request breaks the streak.
        assert!(state.update(&read("cat e")).is_none());
        state.update(&start);
        assert!(!state.update(&read("cat f")).unwrap().contains(REMINDER));
    }

    #[test]
    fn only_simple_single_file_reads_count() {
        for cmd in [
            "cd dir && cat 'a b'",
            "head -n 20 a",
            "nl -ba b",
            "sed -n -e '1,3p' a",
            "tail -c 10 a",
        ] {
            assert!(single_file(cmd), "{cmd}");
        }
        for cmd in [
            "cat a b",
            "sed -n '1,9p' a b",
            "tail -10 a b",
            "cat src/*.rs",
            "cat a; cat b",
            "tail -f a",
            "sed -i 's/a/b/' c",
            "cat /tmp/log",
            "rg text",
        ] {
            assert!(!single_file(cmd), "{cmd}");
        }
    }
}
