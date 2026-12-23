//! `agent-hooks`: hooks that get coding agents to batch their file reads.
//!
//! By default, a Claude Code `PreToolUse` hook for `Bash` that blocks
//! single-command file reads so the agent uses parallel `Read` calls instead.
//! With `--codex`, Codex hooks that block nothing: they remind the model to
//! batch reads and count down its tokens (see [`codex`]).
//!
//! The Claude Code hook reads hook JSON from stdin and prints a deny decision
//! on stdout when the command is a lone file read (`sed -n`, `cat`, `head`,
//! `tail`, `nl`).
//! Searches (`grep`/`rg`, since Opus 5.5 lacks a `Grep` tool), batched
//! commands, non-trivial pipelines, edits, log following, and temporary/log
//! paths are allowed. Any parse or I/O error exits cleanly without output so
//! the hook never breaks a tool call.

use std::{
    io::{self, Read, Write},
    mem,
};

use serde::{Deserialize, Serialize};

mod codex;

fn main() {
    let mut input = String::new();
    if io::stdin().lock().read_to_string(&mut input).is_err() {
        return;
    }
    let output = match std::env::args().nth(1).as_deref() {
        Some("--codex") => codex::handle(&input),
        None => handle_payload(&input),
        _ => None,
    };
    if let Some(out) = output {
        let _ = writeln!(io::stdout().lock(), "{out}");
    }
}

/// Hook input JSON supplied by Claude Code on stdin.
#[derive(Deserialize)]
struct HookInput {
    tool_name: Option<String>,
    tool_input: Option<ToolInput>,
}

#[derive(Deserialize)]
struct ToolInput {
    command: Option<String>,
}

/// Hook output JSON returned on stdout to deny a `Bash` call.
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct HookOutput {
    hook_specific_output: HookSpecificOutput,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct HookSpecificOutput {
    hook_event_name: &'static str,
    permission_decision: &'static str,
    permission_decision_reason: &'static str,
}

// --- impl HookInput / HookOutput --- //

impl HookInput {
    fn into_bash_command(self) -> Option<String> {
        if self.tool_name.as_deref() != Some("Bash") {
            return None;
        }
        self.tool_input?.command
    }
}

impl HookOutput {
    const DENY_REASON: &str = "Use parallel Read tool calls instead of a \
        single Bash sed/cat/head/tail command; read full relevant \
        files/sections once, or batch multiple independent checks in one turn.";

    fn deny() -> Self {
        Self {
            hook_specific_output: HookSpecificOutput {
                hook_event_name: "PreToolUse",
                permission_decision: "deny",
                permission_decision_reason: Self::DENY_REASON,
            },
        }
    }
}

// --- Guard logic --- //

/// Evaluates a raw hook JSON payload, returning deny JSON or `None` to allow.
fn handle_payload(raw: &str) -> Option<String> {
    let cmd = serde_json::from_str::<HookInput>(raw)
        .ok()?
        .into_bash_command()?;
    if !is_single_serial_read(&cmd) {
        return None;
    }
    serde_json::to_string(&HookOutput::deny()).ok()
}

fn is_single_serial_read(raw_cmd: &str) -> bool {
    matches_read(raw_cmd, |_, _| true)
}

fn matches_read(
    raw_cmd: &str,
    accept: impl FnOnce(&str, &[String]) -> bool,
) -> bool {
    const EXEMPT_PATHS: &[&str] = &[
        "/tmp/",
        "/private/tmp/",
        "/var/folders/",
        "/dev/",
        "/proc/",
        ".claude/projects",
    ];

    let cmd = raw_cmd.trim();
    if cmd.is_empty() || cmd.contains('\n') {
        return false;
    }

    let Some((cmds, ops)) = shell::parse(cmd) else {
        return false;
    };

    // Strip a single leading `cd <dir> &&` or `cd <dir>;`.
    let (cmds, ops) = match (cmds.as_slice(), ops.as_slice()) {
        (
            [first, rest_cmds @ ..],
            [shell::Op::And | shell::Op::Semi, rest_ops @ ..],
        ) if first.first().map(String::as_str) == Some("cd")
            && first.len() <= 2 =>
        {
            (rest_cmds, rest_ops)
        }
        pair => pair,
    };

    // Only a lone command, or a lone command piped to `head` or `tail`.
    let words = match (cmds, ops) {
        ([words], []) => words,
        ([words, rhs], [shell::Op::Pipe])
            if matches!(
                rhs.first().map(String::as_str),
                Some("head" | "tail")
            ) =>
        {
            words
        }
        _ => return false,
    };

    if words
        .iter()
        .any(|w| EXEMPT_PATHS.iter().any(|path| w.contains(path)))
    {
        return false;
    }

    let Some((prog, args)) = words.split_first() else {
        return false;
    };
    if args.is_empty()
        || args
            .iter()
            .any(|a| matches!(a.as_str(), "--help" | "--version" | "-V"))
    {
        return false;
    }

    let read = match prog.as_str() {
        "sed" => {
            let quiet = args.iter().any(|a| shell::has_short_flag(a, 'n'));
            let in_place = args
                .iter()
                .any(|a| a.starts_with("-i") || a == "--in-place");
            quiet && !in_place
        }
        "tail" => {
            let following = args.iter().any(|a| {
                a == "--follow"
                    || shell::has_short_flag(a, 'f')
                    || shell::has_short_flag(a, 'F')
            });
            !following
        }
        "cat" | "head" | "nl" => true,
        _ => false,
    };
    read && accept(prog, args)
}

/// Single-pass quote-aware shell tokenizer for single-line commands.
mod shell {
    use super::*;

    #[derive(Copy, Clone, Debug, Eq, PartialEq)]
    pub(super) enum Op {
        And,
        Or,
        Semi,
        Pipe,
    }

    #[derive(Copy, Clone, Eq, PartialEq)]
    enum Quote {
        None,
        Single,
        Double,
    }

    /// Parses a single-line command into word lists separated by unquoted
    /// `&&`, `||`, `;`, or `|`.
    ///
    /// Returns `None` if the command contains redirections (other than
    /// `2>/dev/null` or `2>&1`), command substitution, subshells,
    /// backgrounding, or unclosed quotes.
    pub(super) fn parse(cmd: &str) -> Option<(Vec<Vec<String>>, Vec<Op>)> {
        let mut cmds = Vec::new();
        let mut ops = Vec::new();
        let mut words = Vec::new();
        let mut cur: Option<String> = None;
        let mut quote = Quote::None;
        let mut rest = cmd;

        while let Some(ch) = rest.chars().next() {
            let after_ch = &rest[ch.len_utf8()..];
            match quote {
                Quote::Single => {
                    if ch == '\'' {
                        quote = Quote::None;
                    } else {
                        cur.get_or_insert_default().push(ch);
                    }
                    rest = after_ch;
                }
                Quote::Double => {
                    if ch == '"' {
                        quote = Quote::None;
                        rest = after_ch;
                    } else if ch == '`' || rest.starts_with("$(") {
                        return None;
                    } else if ch == '\\' {
                        let buf = cur.get_or_insert_default();
                        match after_ch.chars().next() {
                            Some(c @ ('"' | '\\' | '$' | '`')) => {
                                buf.push(c);
                                rest = &after_ch[c.len_utf8()..];
                            }
                            _ => {
                                buf.push('\\');
                                rest = after_ch;
                            }
                        }
                    } else {
                        cur.get_or_insert_default().push(ch);
                        rest = after_ch;
                    }
                }
                Quote::None => {
                    // Stderr-only redirects do not change whether a command is
                    // a lone read, so skip them before rejecting other `>`.
                    if cur.is_none()
                        && let Some(after) = strip_token(rest, "2>/dev/null")
                            .or_else(|| strip_token(rest, "2>&1"))
                    {
                        rest = after;
                        continue;
                    }

                    if let Some((op, after)) = strip_op(rest) {
                        if let Some(word) = cur.take() {
                            words.push(word);
                        }
                        cmds.push(mem::take(&mut words));
                        ops.push(op);
                        rest = after;
                        continue;
                    }

                    // Allow backgrounding, redirections, subshells, and
                    // command substitution.
                    if matches!(ch, '&' | '`' | '<' | '>' | '(' | ')')
                        || rest.starts_with("$(")
                    {
                        return None;
                    }

                    rest = after_ch;
                    match ch {
                        ' ' | '\t' | '\r' | '\n' => {
                            if let Some(word) = cur.take() {
                                words.push(word);
                            }
                        }
                        '\'' => {
                            quote = Quote::Single;
                            cur.get_or_insert_default();
                        }
                        '"' => {
                            quote = Quote::Double;
                            cur.get_or_insert_default();
                        }
                        '\\' => {
                            let buf = cur.get_or_insert_default();
                            if let Some(next) = after_ch.chars().next() {
                                buf.push(next);
                                rest = &after_ch[next.len_utf8()..];
                            }
                        }
                        _ => cur.get_or_insert_default().push(ch),
                    }
                }
            }
        }

        if quote != Quote::None {
            return None;
        }
        if let Some(word) = cur.take() {
            words.push(word);
        }
        cmds.push(words);
        Some((cmds, ops))
    }

    /// Whether `arg` is a short-flag cluster (not `--...`) containing `flag`.
    pub(super) fn has_short_flag(arg: &str, flag: char) -> bool {
        arg.starts_with('-')
            && !arg.starts_with("--")
            && arg[1..].contains(flag)
    }

    fn strip_op(rest: &str) -> Option<(Op, &str)> {
        const OPS: &[(&str, Op)] = &[
            ("&&", Op::And),
            ("||", Op::Or),
            (";", Op::Semi),
            ("|", Op::Pipe),
        ];
        OPS.iter()
            .find_map(|&(pat, op)| rest.strip_prefix(pat).map(|s| (op, s)))
    }

    fn strip_token<'a>(rest: &'a str, token: &str) -> Option<&'a str> {
        let after = rest.strip_prefix(token)?;
        let bounded = matches!(
            after.chars().next(),
            None | Some(' ' | '\t' | ';' | '|' | '&')
        );
        bounded.then_some(after)
    }
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn denies_serial_reads() {
        let cases = [
            "sed -n 1,200p foo.rs",
            "cd /some/dir && sed -n '1,200p' foo.rs",
            "cd '/path with spaces' ; sed -n 1,200p foo.rs",
            "sed -n 's/foo;bar/baz/p' foo.rs 2>/dev/null | head -20",
            "cat src/main.rs",
            "cat src/main.rs 2>&1 | tail -n 30",
            "head -n 50 foo.rs",
            "tail -n 30 foo.rs",
            "nl -ba src/lib.rs | head -40",
            "sed -n 120,390p lexebot/src/connectors/catalog.rs",
        ];
        for cmd in cases {
            assert!(is_single_serial_read(cmd), "expected deny for: {cmd}");
        }
    }

    #[test]
    fn allows_batches_searches_edits_pipes_and_logs() {
        let cases = [
            "grep -rn 'foo' src/",
            "rg -n 'bar' src/ | head -20",
            "rg -n 'foo|bar' src/",
            "grep -rn 'foo;bar' src/ 2>/dev/null | head -20",
            "rg -n 'baz' src/ 2>&1 | tail -n 30",
            concat!(
                r#"cd lexe-bot && grep -n "nowhere\|fn holds_\|memory\b" "#,
                "client/src/remote/test.rs | head -30",
            ),
            "sed -i '' 's/a/b/' foo.rs",
            "sed -i 's/a/b/' foo.rs",
            "sed -n 1,50p a.rs; sed -n 1,50p b.rs",
            "cd /repo && sed -n 1,50p a.rs && sed -n 1,50p b.rs",
            "cat file.json | jq .",
            "cat src/main.rs | sort | uniq -c",
            "tail -f /tmp/log",
            "tail -f server.log",
            "cat /tmp/build.log",
            "tail -20 /private/tmp/claude-501/tasks/abc.output",
            "cat ~/.claude/projects/foo/bar.jsonl",
            "cat > /tmp/x <<'EOF'\nhello\nEOF",
            "cat foo.rs > bar.rs",
            "git diff",
            "cat --version",
            "cat $(echo foo.rs)",
            r#"cat "$(echo hi)" foo.rs"#,
            "cat \"/tmp/my log\"",
            "cat a.rs 2>/dev/null;cat b.rs",
            "sed -n '1,10p' foo.rs &",
            "sed -n 'unterminated foo.rs",
            "cat foo.rs 2>/dev/null_extra",
            "",
        ];
        for cmd in cases {
            assert!(!is_single_serial_read(cmd), "expected allow for: {cmd}");
        }
    }

    #[test]
    fn payload_round_trip() {
        let deny_json = concat!(
            r#"{"tool_name":"Bash","#,
            r#""tool_input":{"command":"sed -n 1,50p foo.rs"}}"#,
        );
        let out = handle_payload(deny_json).expect("should deny");
        let v: serde_json::Value = serde_json::from_str(&out).unwrap();
        assert_eq!(v["hookSpecificOutput"]["hookEventName"], "PreToolUse");
        assert_eq!(v["hookSpecificOutput"]["permissionDecision"], "deny");

        let allow_json =
            r#"{"tool_name":"Bash","tool_input":{"command":"git status"}}"#;
        assert!(handle_payload(allow_json).is_none());

        let non_bash =
            r#"{"tool_name":"Read","tool_input":{"file_path":"foo.rs"}}"#;
        assert!(handle_payload(non_bash).is_none());

        assert!(handle_payload("not valid json {{{").is_none());
        assert!(handle_payload("").is_none());
    }
}
