#!/usr/bin/env bash
# install.sh against a throwaway HOME: first install, identical re-run, backup of a changed copy, bad name.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf -- "$TMP"' EXIT
fails=0 count=0
ok() { local rc=0; eval "$1" || rc=$?; count=$((count + 1)); if (( rc )); then echo "FAIL  $2"; fails=$((fails + 1)); fi; }

cp -a -- "$ROOT/skill" "$ROOT/install.sh" "$TMP/"
NAME="$(awk 'NR > 1 && sub(/^name:[ \t]*/, "") { print; exit }' "$TMP/skill/SKILL.md")"
DEST="$TMP/home/.claude/skills/$NAME"
run() { HOME="$TMP/home" bash "$TMP/install.sh" 2>&1; }

out="$(run)"
ok '[[ "$out" == *"Installed: $DEST/SKILL.md"* ]] && cmp -s "$TMP/skill/SKILL.md" "$DEST/SKILL.md"' "first run installs SKILL.md"
out="$(run)"
ok '[[ "$out" == *"Identical: $DEST/SKILL.md"* && "$out" == *"0 installed"* ]]' "second run reports identical"
echo "local edit" >> "$DEST/SKILL.md"
out="$(run)"
ok '[[ "$out" == *"Backup: "* ]] && grep -q "local edit" "$TMP"/home/.claude/backups/*.bak && cmp -s "$TMP/skill/SKILL.md" "$DEST/SKILL.md"' "a changed copy is backed up, then replaced"
sed -i 's/^name:.*/name: ..\/escape/' "$TMP/skill/SKILL.md"
out="$(run)"; install_rc=$?
ok '[[ $install_rc -ne 0 && "$out" == *"needs a front-matter name"* && ! -e "$TMP/home/.claude/escape" ]]' "an unsafe name is refused"

if (( fails )); then echo "$fails of $count install checks failed"; exit 1; fi
echo "PASS: $count install checks"
