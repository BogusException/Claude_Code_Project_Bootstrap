# PB active backlog

**Rule**: top of list gets done next. Priority descends down the file. Move finished items to the "Done" tail or delete; move deferred items down.

See `docs/gotchas.md` for persistent hazards and `CHANGELOG.md` for shipped history.

Method (permanent): beastie is a client. `mkproj` runs from the `~/Apps/project-bootstrap` clone. Dev work happens here, reaches the client by push then `git -C ~/Apps/project-bootstrap pull --ff-only`.

---

## Next up (recommended order)

- [ ] Fix the mempalace hooks (exit 127, SessionStart 5s timeout) and the MCP connection.
- [ ] `mkproj dedupe-md` dry-run on the 25 managed projects, review, then `--apply`.
- [ ] `mkproj reap` dry-run, review, then `--apply`.
- [ ] `mkproj rename-prefix` dry-run, review, then `--apply` (last: touches venvs and remotes).
- [ ] Known gaps: `rename-prefix` has no rollback on mid-rename failure (untested); `mkproj update DIR` still asks preflight questions; `docs/governance.md` and `HOOK-LATENCY-FIX.md` timeouts not updated; privacy-sweep workflow has not run on GitHub yet.

## Needs a human at the keyboard (tooling exists, the run does not)

These change other projects. Each needs per-project review or confirmation by design, so they are not run unattended.

- [ ] **Phase 1 REVIEW group: 15 projects.** Hand-review each per `responses/internal/phase1-inventory.md` section 3.
- [ ] **Phase 2: adopt non-Claude git projects** (17 candidates, inventory section 4). Run `mkproj adopt --no-global` per project, interactive.
- [ ] **Resolve `both_changed` and `gone` files** in model_router, claude_skills, cc-accelo, pfsense_wazuh, claude-skill-goal (see `responses/internal/migrate-pilot-findings.md`).
- [ ] **Migrate arkitekton (was auto-brain) from v2.1.0**, after its active session ends.
- [ ] **Run `mkproj update`** to push the pending template_changed files into migrated projects.
- [ ] **Run the TODO-B, TODO-A, TODO-E sweeps** with `--apply` once the dry-run output looks right.

## Next

- [ ] **Public/dev split.** Public GitHub repo holds only the files a user needs to install and run. `~/Repositories/project-bootstrap.git` stays the full dev repo. Decide the file set, then publish from a filtered tree.

## Done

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
