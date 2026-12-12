#!/usr/bin/env bash
# Tests for mkproj delete, run against a throwaway HOME. Nothing outside the temp folder is touched.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf -- "$TMP"' EXIT
export HOME="$TMP/home"; export MKPROJ_REPOSITORIES_DIR="$HOME/Repositories"
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@x.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@x.invalid
mkdir -p "$HOME/Projects" "$HOME/Repositories" "$HOME/.claude/projects"
fails=0; count=0
ok() { count=$((count+1)); if ! eval "$1"; then fails=$((fails+1)); printf 'FAIL: %s\n' "$2" >&2; fi; }
mk() {  # mk NAME: a project, its bare origin, chat history and a ~/.claude.json entry
    local n="$1" d="$HOME/Projects/$1"
    mkdir -p "$d/responses"; echo '{"template_name":"claude-code"}' > "$d/.mkproj"; echo x > "$d/responses/a.txt"
    git -C "$d" init -q -b main; git -C "$d" add -A; git -C "$d" commit -qm init
    git init -q --bare "$HOME/Repositories/$n.git"; git -C "$d" remote add origin "$HOME/Repositories/$n.git"
    git -C "$d" push -q origin main
    mkdir -p "$HOME/.claude/projects/$(printf '%s' "$d" | sed 's/[^a-zA-Z0-9]/-/g')"
    printf '{"projects":{"%s":{"x":1},"/other":{"y":2}}}' "$d" > "$HOME/.claude.json"
}
run() { ( cd "$HOME/Projects" && bash "$ROOT/bootstrap.sh" "$@" ) ; }

mk t1
# 1. no confirmation and no terminal: plan only
out="$(run delete t1 </dev/null 2>&1)"; rc=$?
ok '[[ $rc -eq 0 && -d "$HOME/Projects/t1" && "$out" == *"Nothing deleted"* && "$out" == *"DELETE bare repo"* ]]' "plan only without confirm: $out"
# 2. wrong confirm
run delete t1 --confirm=other </dev/null >/dev/null 2>&1; rc=$?; ok '[[ $rc -ne 0 && -d "$HOME/Projects/t1" ]]' "wrong confirm keeps folder"
# 3. typed name on a terminal: wrong text cancels, right text deletes
printf 'nope\n' | script -qc "cd $HOME/Projects && bash $ROOT/bootstrap.sh delete t1" /dev/null >/dev/null 2>&1
ok '[[ -d "$HOME/Projects/t1" ]]' "typing the wrong text cancels"
printf '\n' | script -qc "cd $HOME/Projects && bash $ROOT/bootstrap.sh delete t1" /dev/null >/dev/null 2>&1
ok '[[ -d "$HOME/Projects/t1" ]]' "Enter alone cancels"
printf 't1\n' | script -qc "cd $HOME/Projects && bash $ROOT/bootstrap.sh delete t1" /dev/null >/dev/null 2>&1
ok '[[ ! -e "$HOME/Projects/t1" && ! -e "$HOME/Repositories/t1.git" ]]' "typed name deletes folder and bare repo"
ok '[[ -z "$(ls "$HOME/.claude/projects")" ]]' "chat history removed"
ok '[[ "$(jq -r ".projects | keys | join(\",\")" "$HOME/.claude.json")" == /other ]]' "only this project removed from .claude.json"
ok '[[ -n "$(ls "$HOME"/backups/.claude.json.* 2>/dev/null)" ]]' ".claude.json backed up"

# 4. --confirm deletes without a terminal
mk t2; run delete t2 --confirm=t2 </dev/null >/dev/null 2>&1
ok '[[ ! -e "$HOME/Projects/t2" && ! -e "$HOME/Repositories/t2.git" ]]' "--confirm deletes"

# 5. refusals
mkdir -p "$HOME/Projects/plain"; run delete plain --confirm=plain </dev/null >/dev/null 2>&1; rc=$?
ok '[[ $rc -ne 0 && -d "$HOME/Projects/plain" ]]' "refuses a folder with no .mkproj"
mk t3; echo '{"protected":true}' > "$HOME/Projects/t3/.mkproj"; run delete t3 --confirm=t3 </dev/null >/dev/null 2>&1; rc=$?
ok '[[ $rc -ne 0 && -d "$HOME/Projects/t3" ]]' "refuses a protected project"
run delete t3/.. --confirm=t3 </dev/null >/dev/null 2>&1; ok '[[ -d "$HOME/Projects/t3" ]]' "refuses a parent path"
ok '! run delete "$HOME" --confirm=home </dev/null >/dev/null 2>&1' "refuses HOME"
( cd "$HOME/Projects/t3" && echo '{}' > .mkproj && bash "$ROOT/bootstrap.sh" delete "$HOME/Projects/t3" --confirm=t3 </dev/null >/dev/null 2>&1 ); ok '[[ -d "$HOME/Projects/t3" ]]' "refuses when the shell is inside"
ok '! run delete </dev/null >/dev/null 2>&1' "delete needs a name"
ok '! run --confirm=x t3 </dev/null >/dev/null 2>&1' "--confirm only valid with delete"

# 6. GitHub-style remote is kept and listed
mk t4; git -C "$HOME/Projects/t4" remote add github https://github.com/example/t4.git
out="$(run delete t4 --confirm=t4 </dev/null 2>&1)"
ok '[[ "$out" == *"KEEP remote"*github.com* && ! -e "$HOME/Projects/t4" ]]' "other remote kept and listed"
# 7. warns about uncommitted work
mk t5; echo new > "$HOME/Projects/t5/new.txt"; out="$(run delete t5 </dev/null 2>&1)"
ok '[[ "$out" == *"uncommitted"* && "$out" == *"responses/ holds"* ]]' "warns about dirty tree and responses/"

# 8. refuses while an agent process works inside the folder (a sleep started as claude)
mk t6; ( cd "$HOME/Projects/t6" && exec -a claude sleep 30 ) & pid=$!
sleep 0.5
out="$(run delete t6 --confirm=t6 </dev/null 2>&1)"; rc=$?
kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
ok '[[ $rc -ne 0 && -d "$HOME/Projects/t6" && "$out" == *"live agent session"* ]]' "refuses with a live agent session: $out"

if (( fails )); then printf '%d of %d delete checks failed\n' "$fails" "$count" >&2; exit 1; fi
printf 'PASS: %d delete checks\n' "$count"
