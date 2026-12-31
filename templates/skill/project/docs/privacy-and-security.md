# Privacy and Security

## 1. Data handled

*Describe what personal or sensitive data this project processes, stores, or transmits. If none, say so explicitly.*

- (example) Email addresses collected during signup -- stored in the database, never logged.
- (example) No personal data handled by this project.

## 2. Secret management

*Which `.env` keys are sensitive, how often they rotate, and what the never-commit rules are.*

- Sensitive keys: (list them -- e.g. `DATABASE_URL`, `STRIPE_SECRET_KEY`)
- Rotation policy: (e.g. rotate every 90 days or on team member departure)
- Rule: never commit `.env` to git. If a secret is exposed, revoke it immediately and create a new one.

## 3. Access controls

*Who or what can access this system, and how is that access managed.*

- (example) Admin panel requires a valid session token.
- (example) API endpoints are public except `/admin/*` which requires `ADMIN_TOKEN` header.
- (example) Production database access is restricted to the deploy server by firewall rule.

## 4. Claude Code boundaries

*Any project-specific restrictions on what Claude Code can do beyond the defaults in `.claude/settings.json`.*

- (example) Claude must not read or write files in `data/private/`.
- (example) Claude must not call external APIs without explicit user instruction.
- If none, write: No additional restrictions beyond defaults.

## 5. Worktrees and ignored files

An agent can work in a git worktree, which is a second checkout of this repo. A new worktree has only tracked files, so it has no `.env` and no `.venv`.

- Location: Claude Code uses `.claude/worktrees/`, which git ignores here. Codex uses `$CODEX_HOME/worktrees` (default `~/.codex/worktrees`), outside this folder. `.worktrees/` is ignored for worktrees you make by hand.
- `.worktreeinclude` lists the ignored files to copy into a new worktree. Claude Code and the Codex desktop app read it. For a Codex CLI worktree or `git worktree add`, copy the files yourself.
- Rule: list only the secrets the project needs to run. Each line puts another copy on disk until the worktree is removed. If no agent needs `.env`, delete that line.
- Never use `git add -f` on an ignored file to get it into a worktree.
- Base: Claude Code starts a worktree from the default branch on the remote (`"worktree": {"baseRef": "fresh"}`). To start from your unpushed local commits, set `"baseRef": "head"` in `.claude/settings.json`.
- Create `.venv` again in the worktree if you run the tests there.
