# PB active backlog

**Rule**: top of list gets done next. Priority descends down the file. Move finished items to the "Done" tail or delete; move deferred items down.

See `docs/gotchas.md` for persistent hazards and `CHANGELOG.md` for shipped history.

Method (permanent): beastie is a client. `mkproj` runs from the `~/Apps/project-bootstrap` clone. Dev work happens here, reaches the client by push then `git -C ~/Apps/project-bootstrap pull --ff-only`.

---

## Next up (recommended order)

- [ ] **Fleet scan** (changes other projects): use v3.10.2 or later. Run `mkproj scan DIR --yes` per managed project. A scan of the whole folder asks a question per conflict, and `--yes` there adopts every unmanaged project. Skipped projects need a commit or a closed session first.
- [ ] **Fleet audit** (direction in `CLAUDE.md`; plan in `~/Projects/cc-proj-cleanup/docs/mkproj-plan.md` section 7). Step 1 released in v3.4.0: `mkproj audit`, `protect`, `unprotect`, ledger in `.mkproj`, gates (dirty, live session, lock, not git), 9 tests. Next: (b) rename check with fix and `undo`, covering the history folder, stale venv paths, `venv` as well as `.venv`, a bare repo with another name, `projectName`; (c) template sync check; (d) purpose block; (e) session-start hook. Open question for the user: 7 of 42 proposed renames fail `validate_name` (capitals, spaces). Relax the rule for existing folders?
- [ ] **Fix the ineffective deny rules** in generated `.claude/settings.json`: `Write(**/secrets/**)`, `Write(**/*.pem)`, `Write(**/*.key)` are not matched by Claude Code (only `Edit(path)` rules apply). Use `Edit(...)` and add `Read(...)` denies. Check `generate_settings_json`.
- [ ] **`block-dangerous-commands.sh` false positive**: a redirect to `/dev/null` directly followed by `;` or `)` is denied as a device write, because the safe-list pattern wants a space or line end after the name. Fix the pattern in the template, with a test.
- [ ] **Public cutover** (needs your yes): `git remote add public <github url>`, drop the GitHub push URL from origin, run `scripts/publish-public.sh` once. Public history still holds the old dev files unless you also want a fresh-history force push.
- [ ] `mkproj dedupe-md --apply` on the 10 projects with a removable AGENTS.md (cc-accelo, cc-statusline, claude_skills, cx-goldmine, cx-todolist, gmail_incremental, model_router, ollama, pfsense_wazuh, syncro). mktg_leads needs `--agent=` first. wazuh-lab: hand review.
- [ ] `mkproj rename-prefix`: 39 proposed, 24 blocked by dirty trees, 5 by invalid new names. Review cx-goldmine and cx-todolist (proposed cx- to cc-) before any apply.
- [ ] `mkproj reap`: dry run found nothing to remove.
- [ ] Known gaps: `rename-prefix` has no rollback on mid-rename failure (untested); `mkproj update DIR` still asks preflight questions; `docs/governance.md` and `HOOK-LATENCY-FIX.md` timeouts not updated; privacy-sweep workflow has not run on GitHub yet.

## Needs a human at the keyboard (tooling exists, the run does not)

These change other projects. Each needs per-project review or confirmation by design, so they are not run unattended.

- [ ] **Phase 1 REVIEW group: 15 projects.** Hand-review each per `responses/internal/phase1-inventory.md` section 3.
- [ ] **Phase 2: adopt non-Claude git projects** (17 candidates, inventory section 4). Run `mkproj adopt --no-global` per project, interactive.
- [ ] **Resolve `both_changed` and `gone` files** in model_router, claude_skills, cc-accelo, pfsense_wazuh, claude-skill-goal (see `responses/internal/migrate-pilot-findings.md`).
- [ ] **`mkproj rename FROM_ABS_PATH TO_ABS_PATH`**: one command that renames a project completely. Run it from outside the folder. Steps, in order: refuse when either path is inside the other, when a `claude` or `codex` process or a screen session uses the folder, or when the target exists; commit and push any pending change first; move the folder; move the bare repo in `~/Repositories/` to the new name and repoint `origin` (and `pushurl`); rewrite the old path inside `.venv/` (`pyvenv.cfg`, `bin/*`), `.mkproj`, `.claude/settings*.json`, `.git/config`; rename the Python package `src/<old_module>/` and replace the old project name and module name in text files; move the Claude state (`~/.claude/projects/<encoded old path>`, the entry in `~/.claude.json`) so history and trust follow; set `name_prefix` when the new name's prefix differs from the template's; run `mkproj connect` for the new folder; verify (git status, venv imports, `claude -p` starts); every file backed up first and an undo log written. New name must pass `validate_new_name`. Reuse `_rename_apply_one` in `lib/rename.sh`. After it exists, `rename-prefix` and the underscore-to-hyphen cleanup of older folders should call it.
- [ ] **`mkproj update DIR` refuses a project with real commits** ("STOP: project contains real project commits"): `phase1_preflight` runs `check_project_repo` for update and accept modes. Update and accept exist for projects that have history. Skip the check for them (the plan and the prompt still run). Blocks the 3.5.0 -> 3.7.0 sync of cc-connectwise (audit shows DRIFT).
- [ ] **`Read(*)`, `Write(*)`, `Edit(*)`, `Glob(*)`, `Grep(*)` permission warnings** print at every `claude` start in new projects. Replace them with the plain tool names in the template `.claude/settings.json` (check first that it is the template and not the global file that holds them).
- [ ] **Audit finding for underscore folder names** (propose the hyphen name) once `mkproj rename` exists.
- [ ] **Python tutorial overlay for PS projects**, only when a project needs it (script with all options, pytest, lint, docs page).
- [ ] **Migrate arkitekton (was auto-brain) from v2.1.0**, after its active session ends.
- [ ] **Run `mkproj update`** to push the pending template_changed files into migrated projects.
- [ ] **Run the TODO-B, TODO-A, TODO-E sweeps** with `--apply` once the dry-run output looks right.

## Done

- **v3.10.0**: worktree and private paths ignored in every template and by setup, `adopt`, `scan`, `update --safe` (`lib/ignore.sh`); `.worktreeinclude`; `save-response.sh` saves the typed prompt. 115 reliability tests.
- **v3.7.0**: `mkproj connect` and `connect.ps1` / `connect.sh` for every project; kebab-case rule for new names; `name_prefix` in `.mkproj`.
- **v3.6.0**: Codex projects get a full `AGENTS.md` (generated from `CLAUDE.md` by `build-templates.sh`, every template) instead of a pointer to a missing `CLAUDE.md`.
- **v3.5.1**: template menu asked once (choice passed through the screen relaunch); agent menu lists only installed agents and names the project and template.
- **v3.5.0**: `powershell` template (ps- prefix) built from claude-code + `overlays/powershell` by `scripts/build-templates.sh`; tutorial `program.ps1` for 5.1 and 7, Pester tests, PSScriptAnalyzer rules; `.mkproj` records `template_name`; audit and rename-prefix keep `ps-`; `--test --template`; auto-test hook runs Pester.
- **v3.4.1**: `audit .` resolves the real folder name; `audit --help` prints usage; `--version` and diagnose show `+SHORTHASH`.
- **v3.4.0**: `mkproj audit` (report only, fleet walker, gates for dirty tree, live session, lock, not git), `protect`, `unprotect`, ledger. 9 new tests.

- **v3.3.1**: `diagnose --hooks` honors each hook's own timeout; `--test` works without tests/; `public-files.txt` and `scripts/publish-public.sh` (public/dev split tooling, not yet switched on). Mempalace hooks use an absolute path.
- **v3.9.0**: `skill` template (`skill/SKILL.md`, `install.sh`, no run.sh/src/config), `.remove` overlay rule, `/t[A-Z]*` ignored in new projects, bootstrap creates `responses/` (built templates had none on a clone), working base `test.sh`, no skills-manifest stub. 361 input checks, 49 launch checks, 19 delete checks, 104 reliability tests.
- **v3.8.0**: codex and python templates, agent menu with Claude and Codex desktop choices, tmux/screen/bash launch choice before the review, opusplan/medium defaults, `mkproj delete`, short help with no name, alphabetized synopsis. 361 input checks, 41 launch checks, 19 delete checks, 104 reliability tests.
- **v3.3.0**: `scan --privacy` + CI workflow, `diagnose --hooks` + hook timeout config, agent-choice filter, old-default overwrite, `dedupe-md`, `reap`, `rename-prefix`. 325 input checks, 65 reliability tests pass. Client updated.
- **v3.2.3**: pre-commit and pre-push guards now block force-added ignored files (`check-ignore --no-index`); reliability tests updated to the v3 layout, 28 of 28 pass.
- **v3.2.2**: false "failed in phase initialize" on a clean clone; template menu printed to stderr; `mkproj --test` checks the tree under test. Installed from a clone into `~/Apps/project-bootstrap`.
- **v3.2.1**: scan error fixes, `migrate --porcelain`, nested project detection. 8 pre-v3 projects migrated.
- **v3.2.0**: `mkproj migrate` (v2 to v3 manifests), G-009 and G-006 resolved.
- **v3.1.3**: `release.sh` reports `gh release create` failures; scan follows symlinks.
- **v3.1.2**: adopt preflight (G-010) and stale-path fix (G-011). Phase 1 clean-adopt batch done; 25 managed projects.
- **v3.1.1**: scan/check/status/pending/safe-update/report/restore-infra/list-tiers dispatch (G-003).
- Hook `ask` / exit-2 fix (G-001); `release.sh` `--repo` and tag-before-push (G-002).
- Personal-identifier scan class in `scan-secrets.sh`; `docs/privacy-and-security.md`.
- v3.1.0: command-form syntax, governance doc, save-response scan fix.
- Pre-adoption inventory for 43 CLAUDE.md projects (17 ADOPT, 11 SKIP, 15 REVIEW).
