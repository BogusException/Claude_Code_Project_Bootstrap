# Install

## 1. Prerequisites

- Claude Code
- bash, awk, find, cmp (standard on Linux)

## 2. Setup

1. Clone the repo: `git clone <repo-url> && cd <project>`
2. Install the skill: `bash install.sh`

`install.sh` never deletes a file. An installed file that differs from `skill/` is copied to `~/.claude/backups/` before it is replaced.

## 3. Verifying the install

- Run the test suite: `bash test.sh`. All tests must pass.
- Run `bash install.sh` again. Every line must say `Identical`.
