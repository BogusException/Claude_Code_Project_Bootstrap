# PB privacy and security

## Scope

PB ships two layers of pre-write protection:

1. `protect-files.sh` denies Edit/Write on sensitive paths (`.env`, keys,
   certs, lockfiles, `.git/`, `secrets/`) and asks before touching
   `settings.json` or any `.claude/hooks/*` script.
2. `scan-secrets.sh` inspects new file content for known secret patterns
   (AWS, GitHub, OpenAI, Slack, connection strings, hardcoded credentials,
   PEM private key blocks) and asks the user to confirm before writing.

Both hooks are PreToolUse hooks matched on `Edit|Write`. They never run on
`Bash`, so a shell command that writes a file does not trip them. Treat
that as a known gap, not a loophole.

## Personal identifier scanning

`scan-secrets.sh` also checks for per-developer identifiers you want kept
out of commits: your local username in absolute paths, your machine
hostname, an old handle, an email address. The hook reads one regex per
line from:

```
.claude/private-identifiers.txt
```

If the file does not exist, the check is skipped silently. Blank lines and
lines starting with `#` are ignored. Each pattern is passed to `grep -E`
directly, so write it exactly as you would type a regex alternative.

A starter file ships as `.claude/private-identifiers.txt.example`. Copy it,
remove the `#` on the lines you want active, and add your own:

```
# /home/youruser/
# youruser@
# yourhost
# your-old-github-handle
```

The file itself is per-developer and should stay out of git. Add it to
`.gitignore` on projects where you plan to use it; the template keeps the
`.example` tracked and the live file untracked.

## Hook decision protocol

Both hooks emit a JSON `permissionDecision` of `allow`, `ask`, or `deny`
and exit with a code consistent with that decision. In the Claude Code
hook protocol, exit 2 is a hard block regardless of the JSON payload, so
an `ask` decision must exit 0 for the prompt to surface. Earlier versions
of these hooks exited 2 for both `ask` and `deny`, which silently promoted
every `ask` to a hard block. Fixed in v3.1.1.

## Ignored paths and worktrees

`lib/ignore.sh` holds the list of private and worktree paths that every project must ignore. `templates/claude-code/project/.gitignore` has the same lines for new projects. When you add a path, change both: the tests check them against one probe list.

| Mode | What it does with `.gitignore` |
|---|---|
| new project | Installs the template file. If the folder already had one, adds the missing lines. |
| `adopt` | Adds the missing lines. |
| `scan`, `update --safe` | Add the missing lines, also when you edited the file. Skip a protected project, a project with uncommitted changes, and one with a live session. |

The file is backed up to `backups/` first. A path that a broader line already covers is not added again. A line that matches a tracked file is reported and not added, because the Git guards would then refuse every commit of that file.

Each project also gets `.worktreeinclude`, the list of ignored files to copy into a new worktree (`.env` and `.claude/private-identifiers.txt`). Claude Code and the Codex desktop app read it. The Codex CLI does not (checked with 0.174.0: `codex exec --worktree` made the worktree in `~/.codex/worktrees` without `.env`).

## Sweeping a whole tree

Run `mkproj scan --privacy [DIR]` to check every managed project under DIR for personal identifiers. The command reads `.claude/private-identifiers.txt` in each project and greps tracked files only, so untracked and ignored files are not checked. For each hit it prints `path:line  [redacted]` and never prints the matched text. Projects with no patterns file are skipped. The exit code is 0 when clean, 2 when any hit exists, and 1 on an error such as an invalid regex.

In CI, `.github/workflows/privacy-sweep.yml` writes the `PRIVATE_IDENTIFIERS` repository secret to the patterns file, runs the sweep on every pull request, and fails the job on exit 2. Pull requests from forks get no secrets, so the sweep skips there and passes.
