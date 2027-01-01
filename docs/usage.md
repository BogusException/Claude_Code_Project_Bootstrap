# Usage

## Create a Linux project

    cd ~/Projects
    mkproj my-tool

For an existing empty directory, cd into it and run mkproj with no name.
Only missing scaffold files are generated. Live or dirty repositories are refused.

## Inputs and options

Names (kebab-case): 1-64 ASCII characters, starting with a lowercase letter and
followed by lowercase letters, digits, or hyphens. Hyphens cannot appear at the
end or consecutively (e.g. `my--tool`). Underscores are refused for a new project
(`my_tool` -> use `my-tool`). The Python package under `src/` is the name with
hyphens turned into underscores (`claude-skill-goal` -> `src/claude_skill_goal/`),
so the folder, the repo and the package never disagree. Python keywords, uppercase,
punctuation, whitespace, control characters, Unicode lookalikes, and longer names
are rejected. Folders made before this rule (with an underscore) keep working with
every command except a new setup. A name starts with the prefix of what the project
is: `cc-` (Claude Code), `cx-` (Codex), `ps-` (powershell template).
A project that must keep a prefix other than its template's sets
`"name_prefix": "cc-"` in `.mkproj` (for example a Claude workspace that writes
PowerShell, which uses the powershell template but stays `cc-`). `mkproj audit` and
`mkproj rename-prefix` use that prefix, not `ps-`.
The full target path is limited to 2048 bytes. Invalid input fails before setup.

    mkproj preview --agent=none my-tool
    mkproj diagnose
    mkproj test
    mkproj --no-global --agent=claude my-tool
    mkproj --no-global --agent=codex my-tool
    mkproj --no-global --agent=none my-tool
    mkproj --template claude-code my-tool   # select a named template
    mkproj --list-templates                 # print available templates
    mkproj ps-my-tool                       # PowerShell project (see "PowerShell projects")

Choose one command and at most one project name. Duplicate or unknown
options fail. `help` takes no additional arguments. `test` takes only `--template NAME`.
`diagnose` takes only an optional name. `diagnose --hooks [SETTINGS_JSON]` runs every hook
in a Claude settings file (see config.md). `--agent` accepts exactly claude/codex/none.

## PowerShell projects

    mkproj ps-user-report                   # name starts with ps-: powershell template
    mkproj --template powershell user-report

The `powershell` template is the `claude-code` project (hooks, rules, docs, Python venv)
plus these files:

| File | Purpose |
|------|---------|
| `src/program.ps1` | Tutorial script: comment-based help, `[CmdletBinding()]` with `-WhatIf`/`-Confirm`, parameter sets, pipeline input, validation, begin/process/end, logging, retries, settings and `.env`, output formats, exit codes. Delete the sections you do not need. |
| `tests/program.Tests.ps1` | Pester tests (5 or later) for the script. |
| `test.ps1`, `test.sh` | PSScriptAnalyzer, then Pester. `test.sh` then runs Python tests when there are any. |
| `run.sh` | Runs `src/program.ps1` with `pwsh`. |
| `PSScriptAnalyzerSettings.psd1` | Lint rules, including syntax checks for PowerShell 5.1 and 7. |
| `.editorconfig` | UTF-8 with BOM for `.ps1`/`.psm1`/`.psd1`. |
| `.gitattributes`, `.gitignore` | LF for PowerShell files, CRLF for `.cmd`/`.bat`, Windows binaries, Pester results. |
| `config/settings.json` | Settings that `program.ps1` reads. |
| `docs/powershell.md` | Run, test, sign, 5.1 compatibility, execution policy. |

`CLAUDE.md` gets a "PowerShell project" section with the coding rules.

The template choice:

1. `--template NAME` wins.
2. Else a name that starts with a template prefix picks that template (`ps-` -> `powershell`).
   At a terminal, the template menu offers it as the default. Enter picks `claude-code`.
3. Else the default template (`templates/.default`).

A project made from a template with a prefix keeps that prefix. `.mkproj` records
`template_name`, and `mkproj audit` and `rename-prefix` propose `ps-NAME` for a
`powershell` project (not `cc-` or `cx-`). A folder whose name already starts with
`ps-` and has no recorded template keeps its name. The agent choice (Claude, Codex, none)
works the same for every template.

PowerShell tools: `pwsh` for `run.sh`, `test.sh` and the self-test parse check;
Pester 5+ and PSScriptAnalyzer for the tests. `docs/powershell.md` in the new
project has the install commands. The `auto-test` hook runs the matching
`*.Tests.ps1` file after Claude edits a `.ps1` or `.psm1` file, when `pwsh` and Pester 5+
are installed.

## Non-interactive usage

To create a project without answering prompts (useful in scripts or CI), pipe
newlines to accept all defaults. With `--agent=claude --no-global`, only three
prompts remain (path confirm, bare repo, final proceed) -- all default to yes:

    printf '\n\n\n' | bash /path/to/project-bootstrap/bootstrap.sh \
        --agent=claude --no-global my-project-name

`--agent=claude` skips the agent selection prompt. `--no-global` skips the global
shell/hooks prompt. The three remaining prompts all default to yes, so piped
newlines select each default without manual input.

If `mkproj` is on your PATH:

    printf '\n\n\n' | mkproj --agent=claude --no-global my-project-name

Prompt answers accept one ASCII character. Confirmations accept y/n or Y/N.
The agent menu lists only the supported agents (Claude, Codex) that are installed
when setup runs, then None, and names the project and template it applies to.
Agent choice accepts the listed numbers, Claude model choice 1-8, and effort choice 1-4.
Enter selects the displayed default; invalid and overlong answers reprompt;
EOF aborts. Input is never truncated into a valid choice.

Setup confirms the target, offers a local bare origin, selects an agent if none
was specified, offers optional global setup (default No), and shows a final plan.
New directories are created only after preflight confirmations. Existing origins
are never rewritten and unrelated bare collisions abort without changes.

## Delete a project

    mkproj delete NAME|DIR [--confirm=NAME]

Removes a project that mkproj made, and its traces outside the folder: the bare repo in
~/Repositories, the Claude Code chat history for the folder, the folder's entry in
~/.claude.json (backed up first), and tmux or screen sessions named after the project.
GitHub and other remotes, ~/.bashrc and the global hooks are not touched. mkproj lists
everything, warns about uncommitted work, unpushed commits and responses/ files, then you
type the project name to go on. Enter or any other text cancels. Without a terminal, pass
`--confirm=NAME`; without it, mkproj prints the plan and deletes nothing.

## Remote connect scripts

    mkproj connect [DIR] [--agent=claude|codex|none]

Setup writes two scripts into the project root. `mkproj connect` writes them again,
or writes them for an older project.

1. `connect.ps1` for Windows (Windows PowerShell 5.1 and PowerShell 7).
2. `connect.sh` for Linux and macOS.

Each script runs `ssh -t USER@HOST` and then `screen -dRR -S NAME-rc` on the mkproj
host. That opens the screen session, or re-attaches to it, and runs the agent in the
project folder: `claude remote-control` (for a Codex project, `codex`). Close the
window to leave the session running. Run the script again to return to it.

The values are fixed when the script is written, so one generator serves every project name:

1. Host and user: `~/.config/mkproj/remote.conf` (`host=`, `user=`). mkproj creates it from this
   machine the first time, and prints it. `MKPROJ_REMOTE_HOST` and `MKPROJ_REMOTE_USER` override
   it, when the script is written and when it runs. Set `MKPROJ_CONFIG_DIR` to use another folder.
2. Folder: the project folder on the host. `~/Projects/NAME` is written as `~/Projects/NAME`.
3. Session: `NAME-rc`. It differs from `NAME`, the name of the session that setup starts.

The scripts name the host, so `connect.ps1` and `connect.sh` are in the project `.gitignore`
and never reach a remote. A client that mounts the project folder runs them from there.
A script you edited is copied to `backups/connect-TIMESTAMP/` (verified) before it is
replaced. Run `mkproj connect` again after you rename the project folder or change `remote.conf`.

## Verification and launch

The project `.venv` interpreter is verified before dependency installation.
Private-path guards and ignore rules are checked before committing only files
generated by this run. Failures retain the project and report the failing phase.
A configured origin is pushed after successful verification. Inspect all push
URLs when configuring an origin with multiple destinations.

Claude launch offers model/effort/bypass choices without changing status settings.
Codex launch uses its existing configuration. `--agent=none` finishes without
launching either agent. `--no-global` skips shell/global hook configuration.

## Tests and diagnostics

    bash tests/test-input.sh
    .venv/bin/python -m unittest discover -s tests -p 'test_reliability.py' -v
    mkproj test
    mkproj diagnose

`test` is isolated and never pushes or edits user-global configuration.
`preview` and `diagnose` are read-only.
See reliability.md for backups, recovery, failure handling, and guard limitations.

## Updating existing projects

After upgrading mkproj, update a single project:

    cd ~/Projects/my-tool && mkproj update

Update every mkproj-managed project under a directory:

    mkproj scan ~/Projects

A scan skips a project that is protected, has uncommitted changes, or has a live
claude or codex session. It writes nothing there and prints the reason. Agent
worktrees (`.claude/worktrees/`, `.codex/worktrees/`, `.worktrees/`) are not
treated as projects. The scan exits 1 and names the project when a file needs
review or could not be written.

See which projects have pending changes without touching anything (exits 2 if any):

    mkproj status ~/Projects

The update decision for each file follows this table:

- Template unchanged, disk unchanged: skip (up to date)
- Template changed, disk unchanged: apply silently
- Template unchanged, disk changed: skip (keep user edits)
- Both changed: conflict prompt (update / keep / defer / stop)
- File deleted by user: skip permanently
- New file in template: install

Add `--yes` to skip conflict prompts and keep all user edits. Add `--quiet` to
suppress informational output. Add `--verbose` to see every file decision,
including up-to-date skips.

The `.mkproj` file in each project tracks the installed mkproj version,
install/update timestamps, and per-file hash pairs. It is gitignored and
never committed.

Deferred conflicts are saved with status `deferred` in `.mkproj`. Review them
all at once:

    mkproj pending ~/Projects

## Enrolling an existing project

If you have a Claude Code project (one with `.claude/` or `CLAUDE.md`) that was
not bootstrapped with mkproj, enroll it:

    cd ~/Projects/legacy_project && mkproj adopt

Adopt changes one existing file: it adds the missing private and worktree paths to
`.gitignore`, after a backup in `backups/` (see
[privacy-and-security.md](privacy-and-security.md)). Then it writes `.mkproj`
recording the current state. After adoption, `update` can install new template files and track
further changes.

## Keybindings

By default mkproj does not touch `~/.claude/keybindings.json`. Pass
`--keybindings` to install or update it from the bundled template:

    mkproj --keybindings my-tool

The template is at `templates/global/keybindings.json`. mkproj records the installed
hash in `~/.claude/keybindings.json.last-installed-hash` and updates the file
only when the template changes. If you have customized keybindings, do not use
`--keybindings` -- that flag is for machines where you want the managed defaults.

## Maintenance commands added in 3.3.0

Every command below is a dry run unless you pass `--apply`. Each `--apply` writes a line to `responses/internal/migration-changelog-<project>.txt` first, makes a verified backup, and only then changes the file.

- `mkproj dedupe-md [DIR] [--apply]` finds the vestigial one of `CLAUDE.md` and `AGENTS.md`. If only one differs from every known template default, the other is removable. If both are defaults, the agent stored in `.mkproj` decides. With no stored agent, nothing is removable.
- `mkproj reap [DIR] [--apply] [--min-age-days N]` removes optional template files that are at least N days old (default 60), still equal the template they came from, and are not mentioned by any tracked file.
- `mkproj rename-prefix [DIR] [--apply] [--exclude NAME]` proposes `cc-` (Claude Code) or `cx-` (Codex) folder prefixes. It also rewrites the old path in `.venv`, `.mkproj`, the origin URL and `settings.json`. `--apply` asks per rename and treats closed stdin as no. Dirty or locked projects are never renamed. `auto-brain` and `arkitekton` are excluded by default.

The agent choice (`claude`, `codex` or `none`) now decides which directive files, hooks, rules and settings install. It is stored as `agent` in `.mkproj`. Without a terminal and without a stored agent, `scan`, `update`, `safe-update` and `adopt` stop and ask for `--agent=X`.

Files that still equal an older template default are overwritten silently on update. The table of old defaults is `templates/.default-crcs.json`. Run `bash scripts/record-default-crcs.sh` at every release to extend it.

## Fleet audit (in progress)

`mkproj audit [DIR]` walks one project, or every project folder under DIR, and reports what differs from the standard. It writes nothing.

```
mkproj audit ~/Projects                 # human report
mkproj audit ~/Projects --quiet         # finding lines only; a clean run prints nothing
mkproj audit ~/Projects --porcelain     # STATUS, NAME, DETAIL separated by tabs, for scripts and cron
```

| Line | Meaning |
|------|---------|
| `UNMANAGED` | A Claude Code or Codex project without `.mkproj` |
| `DRIFT` | `.mkproj` records an older mkproj version |
| `RENAME` | The folder name does not carry the right prefix: `cc-` or `cx-` from the agent, or the template prefix (`ps-`) when `.mkproj` records a template that has one. A note says when the new name breaks the mkproj name rules (capitals, spaces). |
| `AMBIGUOUS` | `CLAUDE.md` and `AGENTS.md` both look real, so the agent cannot be decided |
| `NOAGENT` | The name has a prefix but the project has no directive file |
| `BLOCKED` | The project cannot be changed now: uncommitted changes, a live `claude` or `codex` session, a held lock, or not a git repository |
| `PROTECTED` | The project carries a `protected` mark and is never changed |

Exit status: 0 when clean, 2 when there are findings.

`mkproj protect [DIR]` sets the mark. `mkproj unprotect [DIR]` removes it. The mark lives in `.mkproj`. A project without `.mkproj` uses `~/.local/state/mkproj/ledger.json` (override the folder with `MKPROJ_STATE_DIR`).

Fixes (rename, template sync, purpose block) are not part of audit yet. Direction and safety rules: `CLAUDE.md`, section "Direction".

