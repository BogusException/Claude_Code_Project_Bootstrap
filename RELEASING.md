# Release checklist

Run through this before calling `release.sh`.

## Pre-flight

- [ ] All tasks in `tasks/todo.md` for this version are checked off
- [ ] `MKPROJ_VERSION` in `bootstrap.sh` matches the intended release version
- [ ] `CHANGELOG.md` has a `## [VERSION] - DATE` section with accurate notes
- [ ] `bash scripts/record-default-crcs.sh` was run after the template files were final, and `templates/.default-crcs.json` is committed (it records this release's template CRCs so later versions can overwrite them silently)
- [ ] No uncommitted changes (`git status` is clean except untracked private files)
- [ ] The tag does not already exist (`git tag | grep vVERSION`)

## Tests

- [ ] `bash scripts/build-templates.sh --check` passes (built templates match claude-code plus their overlay, and every template's AGENTS.md matches its CLAUDE.md)
- [ ] `mkproj --test --template NAME` passes for every template in `mkproj --list-templates`
- [ ] Bash syntax check: `bash -n bootstrap.sh && bash -n lib/*.sh`
- [ ] Full test count matches or exceeds the baseline in `tasks/todo.md`

## Release

Run: `bash release.sh`

The script will:
1. Read `MKPROJ_VERSION` from `bootstrap.sh`
2. Confirm the tag does not exist
3. Check built templates (`scripts/build-templates.sh --check`), then run `mkproj --test --template NAME` for every template
4. Compute CRC32 of `bootstrap.sh` and stamp it into `CHANGELOG.md`
5. Commit all pending changes: `Release vVERSION`
6. Push to all remotes
7. Create the GitHub release via `gh release create`
