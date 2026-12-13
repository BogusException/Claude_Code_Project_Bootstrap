#!/usr/bin/env bash
# Install this project's Claude Code skill.
# Copies every file in skill/ to ~/.claude/skills/<name>/. <name> is the name: line of skill/SKILL.md.
# An installed file that differs is copied to ~/.claude/backups/ first. Nothing is deleted.
# Run it again at any time: identical files are reported and left alone.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_DIR="$SCRIPT_DIR/skill"
BACKUP_DIR="$HOME/.claude/backups"

die() { echo "install: $*" >&2; exit 1; }

[ -f "$SOURCE_DIR/SKILL.md" ] || die "source not found: $SOURCE_DIR/SKILL.md"
# The name: line inside the front matter (between the first two --- lines).
SKILL_NAME="$(awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit }
                   NR > 1 && sub(/^name:[ \t]*/, "") { sub(/[ \t]+$/, ""); print; exit }' "$SOURCE_DIR/SKILL.md")"
# The name becomes a folder name: refuse anything that could leave ~/.claude/skills/.
[[ "$SKILL_NAME" =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "skill/SKILL.md needs a front-matter name: of lowercase letters, digits and hyphens (got '$SKILL_NAME')"
TARGET_DIR="$HOME/.claude/skills/$SKILL_NAME"

FILES=()
while IFS= read -r -d '' f; do FILES+=("${f#./}"); done < <(
    cd -- "$SOURCE_DIR" && find . -type f ! -path '*/__pycache__/*' ! -name '*.pyc' -print0 | sort -z)

installed=0 identical=0
for rel in "${FILES[@]}"; do
    source_file="$SOURCE_DIR/$rel"
    target="$TARGET_DIR/$rel"
    if [ -f "$target" ] && cmp -s -- "$source_file" "$target"; then
        echo "Identical: $target"
        identical=$((identical + 1))
        continue
    fi
    if [ -f "$target" ]; then
        mkdir -p -- "$BACKUP_DIR"
        # Nanoseconds in the name: two installs in the same second must not share a backup file.
        backup="$BACKUP_DIR/$SKILL_NAME-${rel//\//_}.$(date +%Y%m%d-%H%M%S-%N).bak"
        cp -p -- "$target" "$backup"
        cmp -s -- "$target" "$backup" || die "backup failed: $backup"
        echo "Backup: $backup"
    fi
    mkdir -p -- "$(dirname -- "$target")"
    cp -p -- "$source_file" "$target"
    echo "Installed: $target"
    installed=$((installed + 1))
done
echo "/$SKILL_NAME: $installed installed, $identical identical, in $TARGET_DIR"
