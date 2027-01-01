# Changelog

## [3.10.2] - 2026-12-31 -- CRC32(bootstrap.sh) `efa4e0f0`

### Fixed
- `mkproj scan` listed agent worktrees (`.claude/worktrees/`, `.codex/worktrees/`, `.worktrees/`) as unmanaged projects, and `--yes` adopted them. `scan`, `status`, `pending` and the privacy scan now leave them out.
- An updated project kept its old version in `.mkproj`, so `status` and `audit` reported it as outdated. `scan` and `update` now record the applied version. `update --safe`, a stopped review and a failed write keep the old version, because some template changes were not applied.
- `scan` ended with "mkproj failed" and exit 1 after it kept the user's version of a file, or after the user answered every conflict. That is now a success. Exit 1 remains for a deferred or stopped review, a directive file that needs review, a missing agent and a failed write, and the output names the projects.
- `scan` and `update` ignored a template file that could not be written. They now report it.

## [3.10.1] - 2026-12-31 -- CRC32(bootstrap.sh) `a3c4e251`

### Fixed
- `mkproj scan` wrote template files into protected projects, projects with uncommitted changes and projects with a live claude or codex session. It now skips them, writes nothing there, prints the reason and a count, and does not offer to adopt them. A skip does not change the exit code.

## [3.10.0] - 2026-12-31 -- CRC32(bootstrap.sh) `37fc7abb`

### Added
- Every template ignores `.claude/worktrees/`, `.codex/worktrees/` and `.worktrees/`, plus private files that were not covered: `CLAUDE.local.md`, `AGENTS.override.md`, `.claude/agent-memory-local/`, `.codex/history.jsonl`, `*.ppk`, `id_rsa`, `id_ecdsa`, `id_ed25519`, `.netrc`.
- `.worktreeinclude` in every template: Claude Code and the Codex desktop app copy the listed ignored files (`.env`, `.claude/private-identifiers.txt`) into a new worktree. The next `scan` installs it in managed projects that do not have one.
- `scan` and `update --safe` add missing private and worktree lines to a `.gitignore` the user edited, after a backup. They skip protected projects, uncommitted changes and live sessions. A line that matches a tracked file is reported and not added.

### Fixed
- `adopt` added 7 ignore lines and left `.env.local`, `secrets/`, `*.pem`, `*.key`, `.codex/auth.json` and `.claude/private-identifiers.txt` unprotected. It now adds the full list.
- Setup in a folder that already had a `.gitignore` stopped at the verify step when a private path was missing from it. It now adds the missing lines.
- `save-response.sh` saved the body of an invoked skill as the query. It now saves the typed prompt.

## [3.9.0] - 2026-12-13 -- CRC32(bootstrap.sh) `b7e69101`

### Added
- `skill` template for projects that ship one Claude Code skill: `mkproj --template skill cc-NAME`. It has `skill/SKILL.md` (front-matter `name:` is NAME without the cc- prefix), an `install.sh` that copies `skill/` to `~/.claude/skills/NAME/` (reports identical files, backs up a changed installed copy, never deletes), a `test.sh`, and `tests/test_install.sh`. It has no `run.sh`, `src/`, `config/`, `docs/api-keys.md`, `docs/adding-agents.md` or `docs/customizing.md`.
- Overlay rule `.remove`: list base paths for `build-templates.sh` to drop from a built template.
- `{{SKILL_NAME}}` placeholder in template files.

### Changed
- `test.sh` in new projects runs `tests/test_*.sh`, then pytest when `tests/test_*.py` exist. The old one ran `tools/startup_tests.py`, which no template ships, so it failed in every new project.
- New projects no longer get a `tasks/skills-manifest.md` stub. `auto-import-skill.sh` creates it on the first skill import.

### Fixed
- A project made from a built template (codex, powershell, python, skill) in a fresh clone had no `responses/`, and the self-test failed, because the template `.gitkeep` is git-ignored. Bootstrap now creates `responses/internal/` itself.
- New projects git-ignore `/t[A-Z]*` (tNEXT-SESSION.md and other machine-instruction files). The self-test checks for the line.

## [3.8.0] - 2026-12-12 -- CRC32(bootstrap.sh) `65139c8a`

### Added
- `codex` and `python` templates (built from claude-code plus `overlays/codex` and `overlays/python`). The template menu is now claude-code, codex, powershell, python. Enter picks claude-code. The `python` template adds a `pyproject.toml` (pytest and ruff settings). Each template can name its default agent in `templates/NAME/.agent`.
- Agent menu: Claude Code, Codex, Claude Desktop, Codex Desktop, None. Enter picks Claude Code (Codex for the codex template). A desktop choice writes the same files as its CLI, starts nothing, prints the project folder (and copies it to the clipboard when wl-copy, xclip or clip.exe exists), and warns when you are on SSH. `--agent=claude-desktop` and `--agent=codex-desktop` do the same without the menu. Desktop projects get no connect scripts.
- Launch choice just before the final review: `launch MODEL in tmux` (default), `in screen`, or `in bash`. The session title is the project name (`NAME-2` when that title is taken). When the agent exits, a shell stays open in the project folder. Inside tmux, mkproj switches to the new session instead of nesting. `--mux=tmux|screen|bash` skips the question. Without a terminal, mkproj uses tmux, else screen, else bash.
- `mkproj delete NAME|DIR [--confirm=NAME]`: removes a project and its traces outside the folder: the bare repo in ~/Repositories, the Claude Code chat history, the entry in ~/.claude.json (backed up first), and tmux or screen sessions with the project name. It lists everything first, warns about uncommitted work, unpushed commits and responses/ files, shows a warning banner, and needs the project name typed. It refuses a folder without `.mkproj`, a protected project, a live agent session and a shell inside the folder. GitHub and other remotes are never touched.
- `mkproj` with no name prints a short help text instead of a name error.
- A warning before any work when git user.name or user.email is not set.

### Changed
- Model default is `opusplan` and effort default is `medium`. The Claude options (bypass, model, effort) are asked during setup, before the final review, not after the project is built.
- The global shell and hooks question explains what it changes, defaults to Y, and is skipped when the setup is already on the machine.
- Setup no longer restarts itself inside screen at the start. This also removes the repeated template question.
- The SYNOPSIS in `mkproj help` is in alphabetical order.

## [3.7.0] - 2026-12-04 -- CRC32(bootstrap.sh) `4d1ea5c6`

### Added
- `mkproj connect [DIR] [--agent=claude|codex|none]` and the same step in setup: writes `connect.ps1` (Windows PowerShell 5.1 and 7) and `connect.sh` (Linux, macOS) into the project root. Each script runs ssh to the mkproj host and opens or re-attaches to the screen session `NAME-rc`, which runs `claude remote-control` (Codex: `codex`) in the project folder. Host and user come from `~/.config/mkproj/remote.conf` (created on first use; `MKPROJ_REMOTE_HOST` and `MKPROJ_REMOTE_USER` override). The folder name is read when the script is written, so one generator serves every project. The scripts name the host, so they are in the project `.gitignore`. An edited script is backed up before it is replaced.
- `.mkproj` field `name_prefix` (for example `"cc-"`). `mkproj audit` and `mkproj rename-prefix` use it instead of the template prefix, so a Claude workspace that uses the powershell template can stay `cc-`.
- The self-test checks `connect.ps1` and `connect.sh`. 9 tests in `tests/test_reliability.py`, 18 input checks.

### Changed
- New project names are kebab-case: an underscore is refused (`my_tool` -> `my-tool`). The Python package under `src/` still uses underscores, so folder, repo and package agree. Folders made earlier with an underscore keep working with every other command.

## [3.6.0] - 2026-12-04 -- CRC32(bootstrap.sh) `b8d4598b`

### Fixed
- A Codex project got an `AGENTS.md` that said "Read and follow CLAUDE.md", but Codex projects do not get `CLAUDE.md`. `AGENTS.md` now holds the full directives (same rules, response format, git workflow, backups, archive procedure). This applies to every template.

### Changed
- `scripts/build-templates.sh` generates `project/AGENTS.md` in every template, `claude-code` included, from that template's `project/CLAUDE.md`. `--check` fails when it is out of date. The build stops when `CLAUDE.md` no longer has the text the rewrite looks for. A PowerShell Codex project gets the PowerShell rules.
- Existing Codex projects keep their old 4-line `AGENTS.md`. It is a directive file, so mkproj never replaces it by itself. To take the new one, back up the old file and copy `templates/<name>/project/AGENTS.md` over it.
- 3 tests in `tests/test_reliability.py`.

## [3.5.1] - 2026-12-03 -- CRC32(bootstrap.sh) `41d40a36`

### Fixed
- Setup asked for the template twice when more than one template exists. Setup restarts inside `screen` before it launches an agent, and the restart did not carry the choice. It now passes `--template NAME`.
- The agent menu offered Claude and Codex even when one was not installed, and then failed with "Selected agent is not installed". It now lists only the installed agents, then None, and shows the project and template: `Agent to start in ps-x (powershell template): 1) Claude 2) Codex 3) None [1]:`.
- 2 tests in `tests/test_reliability.py`.

## [3.5.0] - 2026-12-03 -- CRC32(bootstrap.sh) `6150fab0`

### Added
- `powershell` template for PowerShell projects. A project name that starts with `ps-` picks it; `--template powershell` also works. It has everything in `claude-code` plus `src/program.ps1` (a commented tutorial script for Windows PowerShell 5.1 and PowerShell 7: help, `-WhatIf`/`-Confirm`, parameter sets, pipeline input, validation, begin/process/end, logging, retries, settings, `.env`, output formats, exit codes), `tests/program.Tests.ps1` (Pester, 18 tests), `test.ps1`, `PSScriptAnalyzerSettings.psd1`, `.editorconfig`, PowerShell rules in `.gitattributes` and `.gitignore`, `config/settings.json`, `docs/powershell.md`, and a PowerShell section in `CLAUDE.md`. `run.sh` and `test.sh` call `pwsh`.
- `overlays/` and `scripts/build-templates.sh`: a template is built from `claude-code` plus an overlay (`FILE.append` adds to the end of a base file). `--check` fails when a built template is out of date. `release.sh` runs it.
- Template folder prefix (`templates/<name>/.prefix`). `mkproj audit` and `rename-prefix` propose `ps-NAME` for a `powershell` project, and keep a `ps-` folder that has no recorded template.
- `mkproj --test --template NAME` runs the self-test on one template. The self-test now checks that every template file is installed, that no `{{PROJECT_NAME}}` is left, that `.mkproj` records the template, and that PowerShell files parse (when `pwsh` is installed). `release.sh` runs it for every template.
- The `auto-test` hook runs the matching `*.Tests.ps1` with Pester 5+ after an edit to a `.ps1` or `.psm1` file.
- 11 tests in `tests/test_reliability.py`, 6 input checks in `tests/test-input.sh`.

### Changed
- `.mkproj` records `template_name`. Before this, `scan`, `update` and `audit` always used the default template.
- The setup summary shows the template.

## [3.4.1] - 2026-12-03 -- CRC32(bootstrap.sh) `c2e40fec`

### Fixed
- `mkproj audit .` (or any relative path) reported "." as the project name and proposed `cc-.`. Audit and protect now resolve the path first.
- `mkproj audit --help` failed with "Choose one command mode". `--help`, `-h` or `--usage` after a command word now prints the usage text.

### Changed
- `mkproj --version` and `mkproj diagnose` print `MAJOR.MINOR.PATCH+SHORTHASH` (for example `3.4.1+5f32efc`) when run from a git clone. Outside a clone they print the plain version.

## [3.4.0] - 2026-12-03 -- CRC32(bootstrap.sh) `eccd0735`

### Added
- `mkproj audit [DIR] [--quiet] [--porcelain] [--exclude NAME]...`: fleet audit, report only. One walker over one project or a folder of many. Findings: UNMANAGED, DRIFT, RENAME, AMBIGUOUS, NOAGENT. A BLOCKED line gives the reason a project could not be changed (uncommitted changes, live `claude` or `codex` session, held lock, not a git repository). Exit 0 clean, 2 findings. A full run over 109 folders takes about 6 seconds.
- `mkproj protect [DIR]` and `mkproj unprotect [DIR]`: a `protected` mark that audit reports and never changes. Stored in `.mkproj`, or in `~/.local/state/mkproj/ledger.json` for a project without `.mkproj`. `declined` entries in the same ledger show their date in the audit and are asked again on apply.
- `lib/audit.sh` and 9 tests in `tests/test_reliability.py`.

## [3.3.1] - 2026-12-01 -- CRC32(bootstrap.sh) `7184e38b`

### Fixed
- `mkproj diagnose --hooks` uses each hook's own `timeout` from settings.json. The global default no longer reports slow-but-allowed hooks (a 9 s SessionStart hook with a 30 s limit) as TIMEOUT.
- `mkproj --test` skips the input suite when `tests/test-input.sh` is absent, so the public tree passes its self-test.

### Added
- `public-files.txt` and `scripts/publish-public.sh`: publish only the install-and-run files to a `public` remote as one snapshot commit per release. `release.sh` calls it when a `public` remote exists.

## [3.3.0] - 2026-12-01 -- CRC32(bootstrap.sh) `891cf584`

### Added
- `mkproj scan --privacy [DIR]`: read-only sweep of tracked files in each managed project for patterns in `.claude/private-identifiers.txt`. Prints file:line only, never the match. Exit 0 clean, 2 on hits. `.github/workflows/privacy-sweep.yml` runs it on pull requests (patterns come from the `PRIVATE_IDENTIFIERS` secret).
- `mkproj diagnose --hooks [SETTINGS_JSON]`: runs every hook command in a settings.json under a hard timeout with a JSON stdin payload, prints a table of result, duration and owner, exits 0 or 2. Hooks whose command text looks mutating are skipped (text match only, see docs/config.md).
- Per-user config file `${XDG_CONFIG_HOME:-~/.config}/mkproj/config` (KEY=VALUE, parsed without sourcing, range 1-600). Hook timeouts in generated settings.json and the global skill-import hook read it. Defaults equal the old hardcoded values.
- `mkproj dedupe-md [DIR] [--apply]`: finds the vestigial CLAUDE.md or AGENTS.md. Logs, makes a verified backup, then deletes.
- `mkproj reap [DIR] [--apply] [--min-age-days N]`: removes unmodified, unreferenced optional template files after 60 days, with a verified backup and a log line first.
- `mkproj rename-prefix [DIR] [--apply] [--exclude NAME]`: proposes cc-/cx- folder prefixes and rewrites old paths in .venv, .mkproj, origin URL, bare repo and settings.json. Asks per rename, declines on closed stdin, skips dirty or locked projects.
- `templates/.default-crcs.json` and `scripts/record-default-crcs.sh`: scan and update silently overwrite files that still equal an older template default.

### Changed
- The agent choice (claude, codex, none) gates which directive files, hooks, rules and settings install, and is stored as `agent` in `.mkproj`. With no stored agent and no terminal, scan, update, safe-update and adopt stop and ask for `--agent=X`.
- `--apply` is valid only with migrate, dedupe-md, reap and rename-prefix.

## [3.2.3] - 2026-12-01 -- CRC32(bootstrap.sh) `3d4c9fd9`

### Fixed
- Git pre-commit and pre-push guards missed force-added files that `.gitignore` covers (`*.log`, `build/`). `git check-ignore` skips paths already in the index, so the guard now uses `--no-index`.

### Changed
- `tests/test_reliability.py` targets the v3 template layout (`templates/claude-code/...`), sets `TEMPLATE_DIR` for sourced phases, and expects `save-response.sh` to skip silently when a turn has no query. All 28 tests pass.

## [3.2.2] - 2026-11-30 -- CRC32(bootstrap.sh) `04d27fe7`

### Fixed
- A clean clone (one template) printed a false "mkproj failed in phase initialize (line 557, exit 1)" on every run. `list_templates` ended on `[[ ]] && echo`, which returns 1 when the default template is the only one, and the ERR trap fired inside the process substitution. Converted to `if` blocks. Regression test added.
- The template menu and its prompt printed to stdout inside `$(...)`, so they were invisible and `mkproj` looked hung on installs with several templates. They now print to stderr.

### Changed
- `mkproj --test` checks `--version` against the tree under test, not whichever `mkproj` is first on PATH. With a separate install, PATH held an older version and the release gate failed.
- Project `CLAUDE.md` documents that `mkproj` runs from a normal install at `~/Apps/project-bootstrap`, not from the dev tree.

## [3.2.1] - 2026-11-22 -- CRC32(bootstrap.sh) `18765721`

### Added
- `mkproj migrate --porcelain`: always exits 0, even when the dry-run finds pending changes. Intended for CI pipelines where a non-zero exit should mean "command failed", not "diffs found".
- Nested project detection in `mkproj scan`: warns when any managed or unmanaged project path lives inside another, writes a candidate list to `responses/internal/nested-project-candidates.md`.

### Fixed
- `mkproj status ~/Projects` (and any scan over a directory with dangling symlinks or permission-restricted paths) emitted two spurious "mkproj failed in phase initialize" errors before the project list. Root cause: `find -L` can exit non-zero on permission errors or dangling symlinks even with `2>/dev/null`, and `set -E` propagated the ERR trap into the `scan_projects` process substitution subshells. Fixed by adding `|| true` to both `find` invocations in `scan_projects` and converting `[[ ]] && continue` to an `if`-block so the false-branch exit code is never 1.
- `mkproj status` triggered the ERR trap with exit 2 (the "projects have pending changes" signal) when the case-dispatch called `run_status_mode`. Fixed by using `run_status_mode || exit $?` so the informational exit code propagates without the trap firing.

## [3.2.0] - 2026-11-22 -- CRC32(bootstrap.sh) `e39fdc13`

### Added
- `mkproj migrate [DIR] [--apply]`: upgrades a v2.x `.mkproj` registry to v3 format without touching any project file. Dry-run by default -- prints a per-file classification table (unchanged / template_changed / user_edit / both_changed / gone_on_disk / orphan) and tier assignments. Pass `--apply` to stamp tier fields, refresh unchanged template hashes, bump `mkproj_version`, and write an audit log to `responses/internal/migration-changelog-<project>.txt`.

### Fixed
- **Defect 1 (G-009 root cause)**: `TEMPLATE_DIR` was never set for maintenance modes (`check`, `scan`, `status`, `pending`, `safe-update`, `report`, `restore-infra`, `list-tiers`). `template_to_project_path` stripped nothing, causing all tracked files except `.claude/settings.json` to silently drop. Fixed by resolving `TEMPLATE_DIR` from `.mkproj` or the default template in `initialize()` before the early-return for maintenance modes. `mkproj tiers ~/Projects/pfsense_wazuh` now visits 36 files (was 1).
- **Defect 2**: `project_to_template_path` in `lib/update.sh` referenced flat v2 layout paths (`templates/hooks/`, `templates/rules/`) which do not exist in v3. Rewrote as exact inverse of `template_to_project_path` using `$TEMPLATE_DIR/claude/hooks/`, `claude/rules/`, `claude/skills/`, `git-hooks/`, `project/`.
- **Defect 3**: git hooks key mismatch -- `project_to_template_path` mapped `.git/hooks/*` but v3 canonical path is `.githooks/*`. Corrected.

## [3.1.3] - 2026-11-22 -- CRC32(bootstrap.sh) `e6daf010`

### Fixed
- `mkproj scan` did not follow symbolic links, so a staging directory of symlinked candidates showed up empty. Added `-L` to both `find` invocations in `scan_projects` (`lib/update.sh:577,587`).
- `release.sh` created the git tag and pushed the commit but silently skipped `gh release create`, because the awk range pattern `/^## \[$VERSION\]/,/^## \[/` tested the end regex against the start line and closed immediately, leaving `NOTES` empty and the gh call with no release body. Rewrote the extraction with explicit state tracking, and added a hard-fail if `gh release create` returns non-zero so the next silent failure surfaces.

## [3.1.2] - 2026-11-22 -- CRC32(bootstrap.sh) `b3270103`

### Fixed
- `mkproj adopt` ran through `phase1_preflight`, which refused any project with real commit history ("STOP: project contains real project commits") — but refusing real history is exactly backwards for a command whose job is enrolling existing projects. Moved `adopt` to the top-level dispatcher so it skips the bootstrap-mode preflight. (G-010)
- `adopt_project()` tried to install `AGENTS.md` from a stale v2 template path (`$TEMPLATES_DIR/AGENTS.md`, no longer exists under the v3 multi-template layout) and did so unconditionally, forcing Codex's directive file into every adopted project regardless of the user's agent choice. Rewrote to only record directive files that already exist in the project, matching the user's agent-choice principle (TODO-D). (G-011)

## [3.1.1] - 2026-11-22 -- CRC32(bootstrap.sh) `4ceb4569`

### Fixed
- `mkproj scan`, `check`, `status`, `pending`, `safe-update`, `report`, `restore-infra`, and `list-tiers` all failed in v3.1.0 because of two bugs (gotcha G-003). First, an `&& ... = "$PWD"` one-liner in `lib/input.sh` returned non-zero when a DIR argument was passed, which propagated as `parse_args` returning 1 under `set -e`. Second, these maintenance modes fell through to `main()`, which ran `phase1_preflight` before the mode dispatch, and preflight read an unset `PROJECT_NAME` under `set -u`. Fixed by converting the `&&` to an `if` block and dispatching maintenance modes at the top-level case before `main()` is called.

## [3.1.0] - 2026-11-22 -- CRC32(bootstrap.sh) `f8725367`

### Added
- Command-form syntax: `mkproj update`, `scan`, `check`, `diagnose`, `restore`, `tiers`, `preview`, `adopt`, `pending`, `status`, `test`, `version`, `help`. Legacy `--option` form still accepted.
- `docs/governance.md`: third-party isolation policy. Clarifies that project-bootstrap owns its own hooks only and is not responsible for patching third-party tools.
- `--safe` option on `mkproj update` (equivalent to legacy `safe-update` mode).

### Fixed
- `save-response.sh`: transcript scan now reads backward from end, fixing high-context Stop hook latency.
- `scan-secrets.sh`: responses/ directory excluded from secret scans (false positives on archived chat text).
- bootstrap.sh execute permission restored (was 644, caused exit 126).

## [3.0.2] - 2026-11-21 -- CRC32(bootstrap.sh) `6b68ba14`

### Changed
- README: two primary commands at the very top, explanatory line, full grouped command reference immediately below.
- README: added both run modes (parent-dir and adopt-current-dir) with naming rules.
- README: expanded command reference with all current flags grouped by use case.
- tasks/todo.md: all v3.0.0 and v3.0.1 tasks checked off; `--prune` logged as deferred feature.
- .gitignore: added `reference/` to cover private local notes.

### Maintenance
- Removed duplicate "Release v3.0.0" commit from history via rebase.
- Retagged v3.0.0 and v3.0.1 to correct post-rebase commits on both remotes.

## [3.0.1] - 2026-11-21 -- CRC32(bootstrap.sh) `766f806a`

### Fixed
- Replace developer-specific absolute home path with generic placeholder in design doc example.
- Update stale GitHub handle to current `BogusException` in bootstrap.sh manpage and impl doc.
- Remove `--no-index` from `git check-ignore` in `guard_path()` so tracked files inside template
  `responses/` subdirectories are not blocked by sub-directory `.gitignore` patterns.
- Fix `.githooks/pre-commit` and `.githooks/pre-push` delegating to old `templates/git-hooks/` path.

### Added
- `/scan` skill bundled in every new project: checks for absolute paths, personal identifiers,
  API key patterns, gitignore misses, and email addresses. Reports findings with severity levels.

### Docs
- All docs updated for v3.0.0 multi-template architecture (template paths, new flags, skills).
- `overview.md` and `README.md` now have a "non-obvious capabilities" section explaining Git-level
  guards, update tracking, file tiers, locked access, staged-only auto-commit, and skills.
- `doc-index.md` updated with entries for skills, `--template`, `--list-templates`, tiers, and
  new maintenance flags.

## [3.0.0] - 2026-11-21 -- CRC32(bootstrap.sh) `23d1dae5`

### Breaking changes
- `templates/` directory restructured into named template folders (`templates/claude-code/`).
  Forks or customizations of the flat `templates/` layout must be migrated.

### Added
- Multi-template architecture: templates live under `templates/<name>/` with `project/`,
  `claude/`, and `git-hooks/` subtrees.
- `templates/.default` file names the default template.
- Interactive template selection at `mkproj` run time: numbered list, default sorted first,
  `[N - name]` bracket in prompt, Enter accepts default.
- `--template NAME` flag to select a template non-interactively.
- `--list-templates` flag to print available templates and exit.
- `/audit` skill bundled in every new project (`.claude/skills/audit.md`).
- `docs/skills.md` in every new project explaining available skills.
- End-of-run tip line pointing users to `/audit` once they have a working draft.
- `templates/global/` for user-scoped installs (keybindings.json).
- `install.sh` now offers opt-in global install of `/audit` skill to `~/.claude/skills/`.
- `CHANGELOG.md`, `release.sh`, `RELEASING.md` added to this repository.

### Changed
- `bootstrap.sh` template-install phases rewritten as tree walkers; scattered
  `copy_template` and `mkdir -p` calls replaced with `install_project_tree`,
  `install_claude_tree`, `install_git_hooks`.
- `lib/input.sh` extended with `list_templates` and `prompt_template_select`.
- `templates/global/keybindings.json` replaces `templates/keybindings.json`.

### Removed
- `templates/backups/` subdirectories (edit artifacts, not template content).

---

## [2.1.0] - 2026-10-21

- Allow hyphens in project names; derive Python module name with underscores.
- Document non-interactive usage and hyphen name support.

## [2.0.0] - 2026-11-05

- File tier system: directive/infrastructure/optional with `--check`, `--safe-update`,
  `--report`, `--force-file`, `--accept`, `--restore-infra`, `--list-tiers`.
- `.mkproj` registry tracking template_hash and installed_hash per file.
- `--update`, `--scan`, `--status`, `--pending`, `--adopt` modes.
- Man-page style `--help` with pager. `--version` flag.
- Five new registry validation tests.

## [1.x] - 2026-08 through 2026-10

- Initial scaffold, `--test` mode, bare repo prompt, hooks/rules bundled in templates,
  name validation, Linux reliability hardening, Codex compatibility, keybindings install.
