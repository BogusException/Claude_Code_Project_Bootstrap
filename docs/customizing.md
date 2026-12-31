# Customizing

## 1. Template structure

Templates live under `templates/<name>/` with three subtrees:

| Subtree | Destination in new project |
|---------|--------------------------|
| `templates/<name>/project/` | project root (verbatim or with `{{PROJECT_NAME}}` / `{{MODULE_NAME}}` substitution) |
| `templates/<name>/claude/hooks/` | `.claude/hooks/` |
| `templates/<name>/claude/rules/` | `.claude/rules/` |
| `templates/<name>/claude/skills/` | `.claude/skills/` |
| `templates/<name>/git-hooks/` | `.githooks/` |

The default template is `claude-code`. The file `templates/.default` names it. Global files not tied to any template live in `templates/global/`.

To list available templates:

    mkproj --list-templates

To create a project with a specific template:

    mkproj --template mytemplate my-tool

## 2. Changing what new projects receive

Edit files directly inside the template subtree. Changes take effect on the next `mkproj` run.

| To change | Edit |
|-----------|------|
| Default `.gitignore` | `templates/claude-code/project/.gitignore`, and `lib/ignore.sh` for lines that existing projects must get too |
| Files copied into agent worktrees | `templates/claude-code/project/.worktreeinclude` |
| Default `.gitattributes` | `templates/claude-code/project/.gitattributes` |
| Standing Claude instructions | `templates/claude-code/project/CLAUDE.md` |
| `.env.example` format | `templates/claude-code/project/.env.example` |
| `run.sh` / `test.sh` patterns | `templates/claude-code/project/run.sh`, `test.sh` |
| `save-response.sh` behaviour | `templates/claude-code/claude/hooks/save-response.sh` |
| `auto-commit.sh` behaviour | `templates/claude-code/claude/hooks/auto-commit.sh` |
| Doc stubs new projects get | `templates/claude-code/project/docs/*.md` |
| Skills installed in new projects | `templates/claude-code/claude/skills/` |
| Keybindings (global, optional) | `templates/global/keybindings.json` |

## 3. Adding a new bootstrap phase

1. Add a `phaseN_name()` function to `bootstrap.sh`
2. Call it in `main()` in the correct order
3. Include an idempotency guard (check before creating/writing)
4. Add a row to the phase table in `docs/how-it-works.md §3`

## 4. Changing the command name

Edit `install.sh` -- change the `LAUNCHER` variable at the top, then re-run it:

```bash
bash ~/Projects/project-bootstrap/install.sh
```

## 5. Disabling branch protection for a repo

`block-dangerous-commands.sh` prevents pushes to `main` by default -- appropriate for team projects, but not for single-developer repos.

### 5.1 Disable protection entirely

```bash
touch .claude/protected-branches   # empty file = no protected branches
```

### 5.2 Protect specific branches other than main/master

```bash
echo "main" > .claude/protected-branches
echo "release" >> .claude/protected-branches
```

The file is read at hook-run time, so changes take effect immediately without restarting Claude Code.

## 6. Maintaining bundled hooks

All hook scripts are bundled in `templates/claude-code/claude/hooks/`. Update those files directly; bootstrap does not depend on an external marketplace.

## 7. Adding custom hooks to all new projects

1. Place the hook script in `templates/claude-code/claude/hooks/`
2. The tree-walker in `install_claude_tree()` in `bootstrap.sh` picks it up automatically
3. Add the corresponding entry to `generate_settings_json()` with the correct event type and matcher

## 8. Adding a new template

A new template is usually `claude-code` plus some files. Build it from an overlay, so a
hook, rule or doc change in `claude-code` reaches it too:

1. Create `overlays/<name>/`. Paths below it mirror `templates/<name>/`.
2. Add new files, or files that replace the `claude-code` version, at the same path.
3. To add text to the end of a `claude-code` file, name the file `FILE.append`
   (for example `project/CLAUDE.md.append`, `project/.gitignore.append`).
4. To drop a `claude-code` file or folder, list its path in `overlays/<name>/.remove`, one per
   line (for example `project/run.sh`). The build stops if a listed path does not exist.
   The `skill` template uses this to drop `run.sh`, `src/`, `config/` and three docs. A template
   without `project/src/` gets no Python package and no `src/` self-test check.
5. Optional: put a folder prefix in `overlays/<name>/.prefix` (one line, like `ps-`).
   A project name with that prefix then picks the template, and `mkproj audit` expects it.
6. Run `bash scripts/build-templates.sh`. It writes `templates/<name>/`. Commit both folders.
7. Run `bash bootstrap.sh --test --template <name>` and `bash scripts/record-default-crcs.sh`.

Never edit `templates/<name>/` of a built template by hand: the next build replaces it.
After any change in `templates/claude-code/` or `overlays/`, run the build again.
`scripts/build-templates.sh --check` (run by `release.sh` and the test suite) fails when a
built template is out of date.

`templates/powershell/` is built this way from `overlays/powershell/`. `overlays/` and
`scripts/build-templates.sh` are in the development repository. The public repository has
the built `templates/powershell/` only.

A template that shares nothing with `claude-code` can still be made by hand: create
`templates/<name>/` with `project/`, `claude/` and `git-hooks/` subtrees, the same layout
as `templates/claude-code/`. Use `.gitkeep` files to keep empty folders.

Every template appears in `mkproj --list-templates` and works with `mkproj --template <name>`.

To make it the default, update `templates/.default`:

```bash
echo "mytemplate" > templates/.default
```

## 9. Codex and shared project directives

A Codex project gets `AGENTS.md` and no `CLAUDE.md`, so `AGENTS.md` holds the full directives.
`scripts/build-templates.sh` generates `project/AGENTS.md` in every template from that template's
`project/CLAUDE.md`. It changes the title, the opening line and the Codex section (which no longer
points at a `CLAUDE.md` or at `.claude/rules/`, neither of which a Codex project has).
Edit `templates/claude-code/project/CLAUDE.md` (or an overlay's `CLAUDE.md.append`) for both agents'
behavior and its Codex-specific section for differences in tooling, then run the build script.
Never edit `AGENTS.md` in a template by hand: `--check` fails when it is out of date, and the build
stops when `CLAUDE.md` no longer contains the text the rewrite looks for. A PowerShell project's
`AGENTS.md` therefore has the PowerShell rules too. No user-level Codex configuration is required.

The adapter covers Git workflow, project venv selection, private exchange
archiving, and verified configuration backups. Claude hooks and permission
settings remain Claude-specific. Bootstrap still launches Claude Code;
Codex can be opened separately in the generated project.

An existing Codex project keeps its old 4-line `AGENTS.md`: it is a directive file, and mkproj never
replaces a directive file by itself. To take the new file, back up the old one (`backups/`, verified),
then copy `templates/<name>/project/AGENTS.md` over it. If you changed `AGENTS.md`, merge the shared
directive changes by hand. Do not rerun
mkproj on a live project or overwrite its CLAUDE.md with the template.

See reliability.md for native Git guards, read-only modes, staged-only auto-commit, and opt-in global setup.
