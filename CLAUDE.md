# CLAUDE.md

This is how I create claude code projects, with all the bells and whistles AUTOMATICALLY. Everything is configurable.

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Response format (required on every response)

**First character:** Begin every response with a single ✓ character followed by a newline, then the response body. This is a health indicator -- when the user stops seeing ✓, Claude Code has lost its instruction context.

**Last lines of every response:** Invoke the Read tool on `responses/.last-saved` -- this is a mandatory tool call, not a knowledge-based answer. End with:

```
---
Previous exchange saved: responses/20260830-180050.txt
```

If the Read tool returns empty content or the file does not exist, write `Previous exchange saved: (none yet)`. Never hardcode `(none yet)` without attempting the Read first. This is real confirmation from disk -- the `save-response.sh` Stop hook writes it after each exchange. When the filename stops changing between responses, the hook has stopped firing.

The saved file contains only the human-readable query and response (not tool output):

```
=== QUERY ===
<user message>

=== RESPONSE ===
<Claude response>
```

**Git commits:** At the end of any response where files were added, changed, or deleted, commit explicitly:

```bash
git add <specific changed files>
git commit -m "descriptive message stating what changed and why"
git push origin main
```

The `auto-commit.sh` Stop hook is a safety net only -- Claude commits first with a meaningful message.

## Behaviour directives

**Proactive:** When asking a question or presenting options, always include a recommendation with brief reasoning. Do not wait for the user to ask which option is better -- state it. The user is not the expert; Claude is.

**Suggestions:** If a better approach exists for any task, mention it in one line before proceeding. Do not implement it without a yes.

## Purpose

This repo provides `bootstrap.sh` -- a bash script that scaffolds a complete Claude Code Python project from an empty directory. Run via `mkproj` (a thin launcher in `~/bin/`). All logic lives here so changes are version-controlled. On beastie, `mkproj` runs from a normal install, a clone at `~/Apps/project-bootstrap` (`git clone`, then `bash install.sh`), not from this dev tree. To test a change before you push it, run `bash ~/Projects/project-bootstrap/bootstrap.sh` directly. After you push, run `git -C ~/Apps/project-bootstrap pull --ff-only` to update the installed copy.

## Commands

```bash
# Install ~/bin/mkproj (one-time, after cloning)
bash install.sh

# Test the bootstrap end-to-end (from inside Claude Code)
mkproj --test

# Bootstrap a new project
cd ~/Projects && mkproj myproject
```

## Architecture

```
bootstrap.sh          ← all logic; 9 sequential phases
install.sh            ← creates ~/bin/mkproj (thin launcher, never changes)
templates/            ← files copied verbatim (or with {{PROJECT_NAME}} substitution) into new projects
  hooks/              ← all .claude/hooks/ scripts (11 total); maintained here, no external dependencies
  rules/              ← all .claude/rules/ markdown files (4 total); maintained here
  docs/               ← 8 stub doc files for new projects
  tasks/              ← todo.md, skills-manifest.md stubs
  CLAUDE.md           ← the CLAUDE.md that new projects receive
  .gitignore / .gitattributes / .env.example / run.sh / test.sh / requirements.txt / README.md
docs/                 ← documentation for project-bootstrap itself
projSetup.md          ← original spec (reference only)
```

## Key design rules

- `bootstrap.sh` is **idempotent**: every file/dir creation is guarded by an existence check. Re-running after a failed run is safe.
- It **stops hard** if the target project has more than 1 commit, or has 1 commit that is not "Initial project scaffold". Running bootstrap on a live project is always a mistake.
- The bare repo collision (existing `~/Repositories/<name>.git`) surfaces a `[d/o/q]` prompt. `q`/Enter is the safe default.
- `~/bin/mkproj` calls `exec bootstrap.sh` -- one hop, no indirection.
- All hooks and rules are bundled in `templates/`. No external marketplace dependency.
- `generate_settings_json()` uses `<<'EOF'` so `$CLAUDE_PROJECT_DIR` is written literally into the JSON for Claude Code to expand at runtime.

## Modifying

- To change what a new project looks like: edit files in `templates/`.
- To change bootstrap behaviour: edit `bootstrap.sh` phase functions.
- To add a new phase: add a `phaseN_name()` function and call it in `main()`.
- A change here reaches `mkproj` on beastie only after you push it and pull it into `~/Apps/project-bootstrap`.

## Linux reliability and Codex behavior

This repository targets Linux only. Windows compatibility is deferred.
AGENTS.md points here; keep shared behavior in this file.
Back up existing configuration and directive files in adjacent backups/ folders
with timestamped names and verify each copy before editing. Git is not a backup.
Use this project's .venv interpreter for Python tooling.
Everything under responses/ and backups/ is private and must stay out of Git.
The Stop auto-commit hook only commits already-staged files and reports failures;
stage specific task-owned files explicitly. Native Git hooks reject private paths.
For Codex, save the current exact query and final response directly to a new
responses/YYYYMMDD-HHMMSS.txt before delivery, read it back, and update/read
responses/.last-saved. End the final response with its absolute archive path.
Claude-specific hooks do not run automatically in Codex.
Do not change Claude Code status settings while configuring Codex.

## Command execution

Never print the process environment or enable shell tracing while sourcing user
configuration. From a different host shell, pass remote programs structured
arguments through subprocess APIs rather than mixing nested shell quote rules.

## Dev and client separation

Permanent rule, set globally in ~/.claude/CLAUDE.md. This repo (and ~/Repositories/project-bootstrap.git) is the full dev copy. The public GitHub repo should hold only the files a user needs to install and run. Beastie runs the client clone in ~/Apps/project-bootstrap. The public file set is listed in `public-files.txt`. `scripts/publish-public.sh` publishes it to a `public` remote, and `release.sh` calls it when that remote exists. Until the `public` remote is added, origin still pushes the full tree to GitHub.
