#!/usr/bin/env bash
# Publish the public file set (public-files.txt) from the current commit to a public remote.
# Usage: scripts/publish-public.sh [--dry-run] [--tag vX.Y.Z] [REMOTE_URL]
# The public repo gets one snapshot commit per run. The dev history never goes to it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

DRY=false TAG="" URL=""
while (( $# )); do
    case "$1" in
        --dry-run) DRY=true ;;
        --tag) TAG="${2:?--tag needs a value}"; shift ;;
        -*) echo "ERROR: unknown option $1" >&2; exit 1 ;;
        *) URL="$1" ;;
    esac
    shift
done
if [[ -z "$URL" ]]; then URL="$(git remote get-url public 2>/dev/null || true)"; fi
if [[ -z "$URL" && "$DRY" == false ]]; then
    echo "ERROR: no public remote. Pass a URL or run: git remote add public <url>" >&2
    exit 1
fi

mapfile -t SPECS < <(grep -v '^[[:space:]]*#' public-files.txt | grep -v '^[[:space:]]*$' || true)
if (( ${#SPECS[@]} == 0 )); then echo "ERROR: public-files.txt lists no files" >&2; exit 1; fi

WORK="$(mktemp -d)"
trap 'find "$WORK" -depth -delete' EXIT
EXPORT="$WORK/export"; mkdir -p "$EXPORT"
git archive HEAD -- "${SPECS[@]}" | tar -x -C "$EXPORT"

echo "Public file set ($(find "$EXPORT" -type f | wc -l) files):"
( cd "$EXPORT" && find . -type f | sort | sed 's|^\./|  |' )

if [[ "$DRY" == true ]]; then echo "Dry run: nothing pushed."; exit 0; fi

git clone -q "$URL" "$WORK/pub"
# Replace the tree with the export. Keep only .git.
find "$WORK/pub" -mindepth 1 -maxdepth 1 ! -name .git -exec find {} -depth -delete \;
cp -a "$EXPORT"/. "$WORK/pub"/
git -C "$WORK/pub" add -A
if git -C "$WORK/pub" diff --cached --quiet; then
    echo "Public repo already matches. No commit."
else
    git -C "$WORK/pub" commit -q -m "${TAG:-Update} (public snapshot of $(git rev-parse --short=7 HEAD))"
fi
if [[ -n "$TAG" ]] && ! git -C "$WORK/pub" rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    git -C "$WORK/pub" tag -a "$TAG" -m "Release $TAG"
fi
git -C "$WORK/pub" push -q --follow-tags origin HEAD
echo "Published to $URL"
