#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Read version from source
VERSION="$(grep '^MKPROJ_VERSION=' bootstrap.sh | cut -d'"' -f2)"
if [[ -z "$VERSION" ]]; then
    echo "ERROR: could not read MKPROJ_VERSION from bootstrap.sh" >&2
    exit 1
fi
TAG="v${VERSION}"
echo "Releasing $TAG"

# Verify tag does not already exist
if git tag | grep -qx "$TAG"; then
    echo "ERROR: tag $TAG already exists. Bump MKPROJ_VERSION before releasing." >&2
    exit 1
fi

# Verify CHANGELOG has a section for this version
if ! grep -q "## \[$VERSION\]" CHANGELOG.md; then
    echo "ERROR: CHANGELOG.md has no section for [$VERSION]." >&2
    exit 1
fi

# Derive OWNER/NAME from the first github.com push URL. The fetch URL may be a
# local bare path, so only the push URLs are checked.
REPO_SLUG=""
while IFS= read -r remote_url; do
    if [[ "$remote_url" =~ github\.com[:/]([^/]+)/([^/]+)$ ]]; then
        REPO_SLUG="${BASH_REMATCH[1]}/${BASH_REMATCH[2]%.git}"
        break
    fi
done < <({ git remote get-url public 2>/dev/null || true; git remote get-url --all --push origin; })
if [[ -z "$REPO_SLUG" ]]; then
    echo "ERROR: no github.com URL on the public remote or origin push URLs. Cannot create GitHub release." >&2
    exit 1
fi

# Derived templates (templates/powershell) must match claude-code plus their overlay.
bash scripts/build-templates.sh --check

# Launch, menu and delete tests (the input suite runs inside each template self-test)
for t in tests/test-launch.sh tests/test-delete.sh; do bash "$t"; done

# Run the self-test on every template
echo "Running test suite..."
while IFS= read -r tname; do
    echo "Self-test: template $tname"
    bash bootstrap.sh --test --template "$tname"
done < <(bash bootstrap.sh --list-templates)
echo "Tests passed."

# Syntax check
bash -n bootstrap.sh
for f in lib/*.sh; do bash -n "$f"; done
echo "Syntax check passed."

# Compute CRC32 of bootstrap.sh
if command -v crc32 &>/dev/null; then
    CRC="$(crc32 bootstrap.sh)"
elif command -v python3 &>/dev/null; then
    CRC="$(python3 -c "import binascii,sys; data=open('bootstrap.sh','rb').read(); print(format(binascii.crc32(data)&0xffffffff,'08x'))")"
else
    echo "WARNING: no crc32 or python3 found, skipping CRC stamp" >&2
    CRC="(unavailable)"
fi

# Stamp CRC into CHANGELOG under this version's header
sed -i "s|## \[$VERSION\] - \(.*\)$|## [$VERSION] - \1 -- CRC32(bootstrap.sh) \`$CRC\`|" CHANGELOG.md
echo "CRC stamped: $CRC"

# Commit
git add CHANGELOG.md tasks/todo.md bootstrap.sh lib/ templates/ overlays/ docs/ tests/ README.md CLAUDE.md RELEASING.md release.sh public-files.txt scripts/ 2>/dev/null || true
git diff --cached --quiet && { echo "Nothing staged to commit."; } || \
    git commit -m "Release $TAG"

# Tag the new HEAD so --follow-tags pushes it with the commit
if [[ -z "$(git tag --list "$TAG")" ]]; then
    git tag -a "$TAG" -m "Release $TAG"
fi

# Push
git push --follow-tags

# With a `public` remote, GitHub gets only the files in public-files.txt, never the dev history.
if git remote get-url public >/dev/null 2>&1; then
    bash scripts/publish-public.sh --tag "$TAG"
fi

# Create GitHub release
# Range patterns test the end regex on the start line too, so a range opened on
# a "## [" header closes at once. Track state instead.
NOTES="$(awk -v tag="## [$VERSION]" '
    index($0, tag) == 1 { on = 1; next }
    /^## \[/ { exit }
    on && NF { print }
' CHANGELOG.md)"
gh release create "$TAG" \
    --repo "$REPO_SLUG" \
    --title "$TAG" \
    --notes "$NOTES" || {
    rc=$?
    echo "ERROR: gh release create failed with exit $rc" >&2
    exit "$rc"
}

echo ""
echo "Released $TAG successfully."
