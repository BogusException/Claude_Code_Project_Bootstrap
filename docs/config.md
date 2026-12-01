# Configuration and hook diagnostics

## User config file

mkproj reads one optional file:

    ${XDG_CONFIG_HOME:-$HOME/.config}/mkproj/config

Set `MKPROJ_CONFIG` to use another path (used by the tests). The file is plain
`KEY=VALUE`, one per line. Blank lines and lines starting with `#` are ignored.
Spaces around `=` are allowed. mkproj parses the file itself and never sources
it, so a value cannot run code.

Every value is an integer from 1 to 600 (seconds). A malformed line, an unknown
key, or an out-of-range value prints a warning on stderr and is skipped. The
default for that key stays in force. Without a config file, behavior is the
same as before the file existed.

| Key | Default | Applies to |
|-----|---------|------------|
| HOOK_TIMEOUT_GUARD | 10 | protect-files, warn-large-files, scan-secrets, block-dangerous-commands |
| HOOK_TIMEOUT_AUTO_TEST | 30 | auto-test |
| HOOK_TIMEOUT_FORMAT | 10 | format-on-save |
| HOOK_TIMEOUT_SESSION_START | 10 | session-start |
| HOOK_TIMEOUT_NOTIFY | 10 | notify |
| HOOK_TIMEOUT_SAVE_RESPONSE | 30 | save-response |
| HOOK_TIMEOUT_AUTO_COMMIT | 30 | auto-commit |
| HOOK_TIMEOUT_GLOBAL_SKILL_IMPORT | 15 | the global auto-import-skill hook added by phase 7 |
| DIAGNOSE_HOOK_TIMEOUT | 5 | per-hook limit for `mkproj diagnose --hooks` |

The `HOOK_TIMEOUT_*` keys apply when mkproj writes `.claude/settings.json` (new
projects) and when it compares that file during `update`. Existing projects keep
their current timeouts until the file is regenerated.

Example:

    # ~/.config/mkproj/config
    HOOK_TIMEOUT_SAVE_RESPONSE=60
    HOOK_TIMEOUT_AUTO_COMMIT=60

## mkproj diagnose --hooks

    mkproj diagnose --hooks [SETTINGS_JSON]
    mkproj diagnose SETTINGS_JSON

Reads every hook that has a `command` in the settings file. The default file is
`$CLAUDE_CONFIG_DIR/settings.json`, or `~/.claude/settings.json`. Each command
runs through `bash -c` with `DIAGNOSE_HOOK_TIMEOUT` seconds as a hard limit
(`timeout --kill-after=1`) and a small JSON payload on stdin
(`hook_event_name`, `session_id`, `cwd`, `transcript_path`, `tool_name`,
`tool_input`). Output is a plain table: event, result (PASS, FAIL(n), TIMEOUT,
SKIPPED), milliseconds, owner, command. The owner is `plugin:NAME` for paths
under a `plugins/` directory, otherwise `script:FILE` or `cmd:WORD`.

Exit codes: 0 when all hooks pass, 2 when any hook fails or times out, 1 when
the settings file is missing or is not valid JSON.

Limits:

- Hooks are real programs and they run. The payload is harmless, but a hook
  that writes files or calls services when given any input will do so.
- mkproj skips (SKIPPED, not counted as a failure) commands whose text contains
  a mutating word such as `rm`, `mv`, `cp`, `sudo`, `chmod`, `kill`, `curl`,
  `wget`, or `git commit/push/reset/clean/checkout/add`. This is a text match on
  the command line only. It cannot see inside a script file.
- Hook types without a `command` (prompt and agent hooks) are not run.
- A hook that needs events or tools only Claude Code provides can fail here
  although it works in a session. Use the payload fields above as the baseline.
- `mkproj diagnose` without `--hooks` is unchanged: it checks project health.
