#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
err() { printf '%s\n' "$*" >&2; }
warn() { printf '%s\n' "$*" >&2; }
source "$ROOT/lib/input.sh"
source "$ROOT/lib/registry.sh"
source "$ROOT/lib/defaults.sh"
source "$ROOT/lib/agent.sh"
count=0
accept() {
    if ! "$@" >/dev/null 2>&1; then
        printf 'FAIL: expected acceptance: %q\n' "$*" >&2; exit 1
    fi
    count=$((count + 1))
}
reject() {
    if "$@" >/dev/null 2>&1; then
        printf 'FAIL: expected rejection: %q\n' "$*" >&2; exit 1
    fi
    count=$((count + 1))
}
printf -v name64 'a%063d' 0
for name in a my_tool agent2024 my-tool a-b-c claude-skill-goal "$name64"; do accept validate_name "$name"; done
for name in a agent2024 my-tool a-b-c cc-connectwise claude-skill-goal "$name64"; do accept validate_new_name "$name"; done
for name in my_tool cc-connectwise_clean a_b _a A-b my--tool my-tool- import; do reject validate_new_name "$name"; done
for name in "" MyTool UPPER _bad 2bad tool- my--tool "my tool" " bad" "bad " "bad.name" "bad/name" "../escape" 'bad\name' 'a;touch marker' 'a$(touch marker)' $'a\nb' $'a\rb' $'a\tb' $'a\033b' "café" "ａｂｃ" "${name64}a"; do
    reject validate_name "$name"
done
for name in and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield; do
    reject validate_name "$name"
done
printf -v huge '%010000d' 0
reject validate_name "a$huge"
accept validate_cli_args
for arg in --help -h --usage --test my_tool; do accept validate_cli_args "$arg"; done
accept validate_cli_args connect
accept validate_cli_args connect /tmp/some-dir --agent=codex
accept validate_cli_args --mux=tmux myproj
accept validate_cli_args --mux=screen myproj
accept validate_cli_args --mux=bash myproj
reject validate_cli_args --mux=none myproj
for a in claude codex none claude-desktop codex-desktop; do accept validate_cli_args --agent=$a myproj; done
reject validate_cli_args --agent=chatgpt-desktop myproj
reject validate_cli_args --mux=zellij myproj
reject validate_cli_args --mux=tmux --mux=screen myproj
accept validate_cli_args --test --template powershell
accept validate_cli_args --template powershell --test
reject validate_cli_args --help --template powershell
reject validate_cli_args --version --template powershell
reject validate_cli_args --test --template
reject validate_cli_args --test extra --template powershell
accept validate_cli_args migrate
accept validate_cli_args migrate /tmp/somedir
accept validate_cli_args migrate /tmp/somedir --apply
accept validate_cli_args migrate /tmp/somedir --porcelain
accept validate_cli_args migrate /tmp/somedir --apply --porcelain
accept validate_cli_args reap
accept validate_cli_args reap /tmp/somedir
accept validate_cli_args reap /tmp/somedir --apply
accept validate_cli_args reap /tmp/somedir --min-age-days 0
accept validate_cli_args reap /tmp/somedir --apply --min-age-days 90
accept validate_cli_args --reap /tmp/somedir --min-age-days 7
reject validate_cli_args reap --min-age-days
reject validate_cli_args reap --min-age-days abc
reject validate_cli_args reap --min-age-days -5
reject validate_cli_args reap --min-age-days 1.5
reject validate_cli_args reap --min-age-days ""
reject validate_cli_args reap --min-age-days 123456
reject validate_cli_args status --min-age-days 5
reject validate_cli_args reap --exclude foo
accept validate_cli_args rename-prefix
accept validate_cli_args rename-prefix /tmp/somedir
accept validate_cli_args rename-prefix /tmp/somedir --apply
accept validate_cli_args rename-prefix /tmp/somedir --exclude keepme
accept validate_cli_args rename-prefix /tmp/somedir --exclude a --exclude b.c_d-e --apply
accept validate_cli_args --rename-prefix --exclude keepme
reject validate_cli_args rename-prefix --exclude
reject validate_cli_args rename-prefix --exclude ""
reject validate_cli_args rename-prefix --exclude "a/b"
reject validate_cli_args rename-prefix --exclude ..
reject validate_cli_args rename-prefix --exclude 'a b'
reject validate_cli_args rename-prefix --min-age-days 5
reject validate_cli_args scan --exclude foo
reject validate_cli_args --reap --rename-prefix
reject validate_cli_args reap /tmp/a /tmp/b
reject validate_cli_args status --porcelain
accept validate_cli_args scan --privacy
accept validate_cli_args scan --privacy /tmp/somedir
accept validate_cli_args --scan --privacy /tmp/somedir --quiet
reject validate_cli_args status --privacy
reject validate_cli_args migrate --privacy
reject validate_cli_args my_tool --privacy
reject validate_cli_args --privacy
# dedupe-md (TODO-B): command word and legacy form, optional DIR, optional --apply
accept validate_cli_args dedupe-md
accept validate_cli_args dedupe-md /tmp/somedir
accept validate_cli_args dedupe-md /tmp/somedir --apply
accept validate_cli_args --dedupe-md /tmp/somedir --agent=claude
reject validate_cli_args dedupe-md one two
reject validate_cli_args dedupe-md --porcelain
reject validate_cli_args dedupe-md --force-file x
reject validate_cli_args dedupe-md --agent=unknown
reject validate_cli_args dedupe-md --update
reject validate_cli_args scan --apply
reject validate_cli_args status /tmp/somedir --apply
reject validate_cli_args update --apply
accept validate_cli_args reap /tmp/somedir --apply
accept validate_cli_args rename-prefix /tmp/somedir --apply
reject validate_cli_args diagnose --apply
reject validate_cli_args scan --porcelain
reject validate_cli_args ""
reject validate_cli_args --unknown
reject validate_cli_args one two
reject validate_cli_args --help extra
reject validate_cli_args --test extra

choose() {
    local actual
    read_choice actual "" "$1" "$2" || return
    [[ "$actual" == "$3" ]]
}
for answer in y Y n N; do accept choose y yYnN "${answer,,}" <<< "$answer"; done
accept choose y yYnN y <<< ""
for answer in 1 2 3 4 5 6 7 8; do accept choose 2 12345678 "$answer" <<< "$answer"; done
for answer in 1 2 3 4; do accept choose 2 1234 "$answer" <<< "$answer"; done
accept choose 2 12345678 2 <<< ""
for bad in x yes no yy nn " y" "y " " " 0 9 -1 12 $'y\r' $'y\t' $'\033'; do
    accept choose y yYnN n <<< "$bad"$'\nn'
    reject choose y yYnN y <<< "$bad"
done
for bad in 0 9 12 01 2.0 -1 A $'2\t' $'2\r' " 2"; do
    accept choose 2 12345678 1 <<< "$bad"$'\n1'
    reject choose 2 12345678 2 <<< "$bad"
done
for bad in 0 5 8 44 02 a; do
    accept choose 2 1234 3 <<< "$bad"$'\n3'
    reject choose 2 1234 2 <<< "$bad"
done
accept choose y yYnN n <<< "$huge"$'\nn'
reject choose y yYnN y < /dev/null
reject choose 2 12345678 2 < /dev/null
reject choose 2 1234 2 < /dev/null
reject choose y yYnN y < <(printf y)

scratch="$(mktemp -d /tmp/mkproj-input-test.XXXXXXXX)"
trap 'rm -rf -- "$scratch"' EXIT
printf -v path2048 '/%02047d' 0
accept validate_project_path "$path2048"
reject validate_project_path "${path2048}a"
reject validate_project_path "$scratch/"$'bad\nparent'
reject validate_project_path "$scratch/"$'bad\033parent'
touch "$scratch/existing_file"
ln -s "$scratch/absent" "$scratch/broken_link"
reject validate_project_path "$scratch/existing_file"
reject validate_project_path "$scratch/broken_link"
mkdir -p "$scratch/bin" "$scratch/parent's space" "$scratch/work"
accept validate_project_path "$scratch/parent's space/project"
for command in screen git python3 jq claude; do
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s" >> "$MKPROJ_TEST_CALLS"\nexit 93\n' "$command" > "$scratch/bin/$command"
    chmod +x "$scratch/bin/$command"
done
export MKPROJ_TEST_CALLS="$scratch/calls"
for arg in "" MyTool "../escape" 'a;touch marker' "${name64}a" --unknown; do
    if (cd "$scratch/work" && PATH="$scratch/bin:$PATH" bash "$ROOT/bootstrap.sh" "$arg") >/dev/null 2>&1; then
        err "FAIL: invalid CLI accepted"; exit 1
    fi
    [[ ! -e "$scratch/calls" ]] || { err "FAIL: invalid CLI reached external commands"; exit 1; }
    [[ -z "$(ls -A "$scratch/work")" ]] || { err "FAIL: invalid CLI changed filesystem"; exit 1; }
    count=$((count + 1))
done
for invocation in extra_args help_extra test_extra; do
    case "$invocation" in
        extra_args) args=(valid_name extra) ;;
        help_extra) args=(--help extra) ;;
        test_extra) args=(--test extra) ;;
    esac
    if (cd "$scratch/work" && PATH="$scratch/bin:$PATH" bash "$ROOT/bootstrap.sh" "${args[@]}") >/dev/null 2>&1; then
        err "FAIL: extra CLI arguments accepted"; exit 1
    fi
    [[ ! -e "$scratch/calls" && -z "$(ls -A "$scratch/work")" ]] || exit 1
    count=$((count + 1))
done
for input in n N garbage; do
    if (cd "$scratch/work" && STY=isolated PATH="$scratch/bin:$PATH" bash "$ROOT/bootstrap.sh" valid_name <<< "$input") >/dev/null 2>&1; then
        err "FAIL: cancellation/EOF continued"; exit 1
    fi
    [[ ! -e "$scratch/calls" && ! -e "$scratch/work/valid_name" ]] || exit 1
    count=$((count + 1))
done
if (cd "$scratch/work" && STY=isolated PATH="$scratch/bin:$PATH" bash "$ROOT/bootstrap.sh" valid_name < /dev/null) >/dev/null 2>&1; then
    err "FAIL: EOF continued"; exit 1
fi
[[ ! -e "$scratch/calls" && ! -e "$scratch/work/valid_name" ]] || exit 1
count=$((count + 1))
# Valid CLI names must actually reach the first confirmation, not fail validation.
for valid in a cc-connectwise my-tool "$name64"; do
    output="$(cd "$scratch/work" && STY=isolated PATH="$scratch/bin:$PATH" bash "$ROOT/bootstrap.sh" "$valid" <<< n 2>&1)" && exit 1
    [[ "$output" == *"Aborted."* ]] || { err "FAIL: valid CLI name rejected before confirmation"; exit 1; }
    [[ ! -e "$scratch/calls" && ! -e "$scratch/work/$valid" ]] || exit 1
    count=$((count + 1))
done
# An underscore name is refused at the first step, with the hyphen spelling suggested.
output="$(cd "$scratch/work" && STY=isolated PATH="$scratch/bin:$PATH" bash "$ROOT/bootstrap.sh" my_tool <<< y 2>&1)" && exit 1
[[ "$output" == *"Try: my-tool"* && "$output" != *"Aborted."* && ! -e "$scratch/work/my_tool" ]] || { err "FAIL: underscore name was not refused"; exit 1; }
count=$((count + 1))
# Every help spelling exits cleanly with no setup side effects.
for option in --help -h --usage; do
    (cd "$scratch/work" && PATH="$scratch/bin:$PATH" bash "$ROOT/bootstrap.sh" "$option") >/dev/null
    [[ ! -e "$scratch/calls" ]] || exit 1
    count=$((count + 1))
done
mkdir "$scratch/BadName"
if (cd "$scratch/BadName" && PATH="$scratch/bin:$PATH" bash "$ROOT/bootstrap.sh") >/dev/null 2>&1; then exit 1; fi
[[ ! -e "$scratch/calls" ]] || exit 1
count=$((count + 1))
# migrate mode: dry-run does not modify .mkproj; --apply stamps tiers and bumps version
migrate_tmp="$(mktemp -d)"
mkdir -p "$migrate_tmp/backups"
cat > "$migrate_tmp/.mkproj" <<'EOF'
{"format":1,"mkproj_version":"2.1.0","installed_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z","components":["adopted"],"files":{"CLAUDE.md":{"template_hash":"aaa","installed_hash":"bbb","status":"installed"},"requirements.txt":{"template_hash":"ccc","installed_hash":"ccc","status":"installed"}}}
EOF
orig_mtime="$(stat -c %Y "$migrate_tmp/.mkproj")"
# dry-run: .mkproj must not change
bash "$ROOT/bootstrap.sh" migrate "$migrate_tmp" > /dev/null 2>&1 || true
new_mtime="$(stat -c %Y "$migrate_tmp/.mkproj")"
[[ "$orig_mtime" == "$new_mtime" ]] || { err "FAIL: migrate dry-run modified .mkproj"; exit 1; }
count=$((count + 1))
# --apply: mkproj_version bumped, tier fields added
bash "$ROOT/bootstrap.sh" migrate "$migrate_tmp" --apply > /dev/null 2>&1 || true
migrated_ver="$(jq -r '.mkproj_version' "$migrate_tmp/.mkproj")"
[[ "${migrated_ver%%.*}" -ge 3 ]] 2>/dev/null || { err "FAIL: migrate --apply did not bump mkproj_version (got $migrated_ver)"; exit 1; }
count=$((count + 1))
tier_claude="$(jq -r '.files["CLAUDE.md"].tier' "$migrate_tmp/.mkproj")"
[[ "$tier_claude" == "directive" ]] || { err "FAIL: migrate --apply did not set directive tier on CLAUDE.md (got $tier_claude)"; exit 1; }
count=$((count + 1))
tier_req="$(jq -r '.files["requirements.txt"].tier' "$migrate_tmp/.mkproj")"
[[ "$tier_req" == "optional" ]] || { err "FAIL: migrate --apply did not set optional tier on requirements.txt (got $tier_req)"; exit 1; }
count=$((count + 1))
# Already v3: migrate --apply should be a no-op
bash "$ROOT/bootstrap.sh" migrate "$migrate_tmp" --apply > /dev/null 2>&1 || true
ver_after="$(jq -r '.mkproj_version' "$migrate_tmp/.mkproj")"
[[ "$ver_after" == "$migrated_ver" ]] || { err "FAIL: migrate re-ran on already-v3 manifest"; exit 1; }
count=$((count + 1))
rm -rf "$migrate_tmp"

# diagnose --hooks argument handling
accept validate_cli_args diagnose --hooks
accept validate_cli_args diagnose --hooks /tmp/settings.json
accept validate_cli_args --doctor --hooks
reject validate_cli_args --hooks
reject validate_cli_args scan --hooks
reject validate_cli_args diagnose --hooks one two
reject validate_cli_args diagnose --hooks --agent=none

# config parser: accept good values, fall back on bad ones without sourcing
source "$ROOT/lib/config.sh"
cfg_tmp="$(mktemp -d)"
cfg_is() {
    local actual
    actual="$(cfg_get "$1" 2>/dev/null)" || return 1
    [[ "$actual" == "$2" ]]
}
cfg_with() {
    # $1 = file body; $2 = key; $3 = expected value
    printf '%b' "$1" > "$cfg_tmp/config"
    local MKPROJ_CONFIG="$cfg_tmp/config"
    mkproj_config_load 2>/dev/null
    cfg_is "$2" "$3"
}
MKPROJ_CONFIG="$cfg_tmp/absent" mkproj_config_load
for pair in HOOK_TIMEOUT_GUARD=10 HOOK_TIMEOUT_AUTO_TEST=30 HOOK_TIMEOUT_FORMAT=10 HOOK_TIMEOUT_SESSION_START=10 \
            HOOK_TIMEOUT_NOTIFY=10 HOOK_TIMEOUT_SAVE_RESPONSE=30 HOOK_TIMEOUT_AUTO_COMMIT=30 \
            HOOK_TIMEOUT_GLOBAL_SKILL_IMPORT=15 DIAGNOSE_HOOK_TIMEOUT=5; do
    accept cfg_is "${pair%%=*}" "${pair#*=}"
done
accept cfg_with 'HOOK_TIMEOUT_GUARD=20\n' HOOK_TIMEOUT_GUARD 20
accept cfg_with '# c\n\n  HOOK_TIMEOUT_GUARD = 600  \n' HOOK_TIMEOUT_GUARD 600
accept cfg_with 'HOOK_TIMEOUT_GUARD=1\r\n' HOOK_TIMEOUT_GUARD 1
accept cfg_with 'HOOK_TIMEOUT_GUARD=007\n' HOOK_TIMEOUT_GUARD 7
for bad in 0 601 -5 abc 1.5 '$(touch\\ cfg_marker)' '10;touch cfg_marker' ''; do
    accept cfg_with "HOOK_TIMEOUT_GUARD=$bad\n" HOOK_TIMEOUT_GUARD 10
    reject cfg_with "HOOK_TIMEOUT_GUARD=$bad\n" HOOK_TIMEOUT_GUARD 99
done
accept cfg_with 'NOT_A_KEY=5\n' HOOK_TIMEOUT_GUARD 10
accept cfg_with 'hook_timeout_guard=5\n' HOOK_TIMEOUT_GUARD 10
accept cfg_with 'garbage line\n' HOOK_TIMEOUT_GUARD 10
reject cfg_get NOT_A_KEY
[[ ! -e cfg_marker && ! -e "$cfg_tmp/cfg_marker" ]] || { err "FAIL: config parser executed a value"; exit 1; }
count=$((count + 1))
rm -rf "$cfg_tmp"
MKPROJ_CFG_LOADED=false
# agent gating (TODO-D): which paths each agent installs
for rel in CLAUDE.md .claude/hooks/notify.sh .claude/rules/security.md .claude/settings.json README.md; do
    accept agent_allows "$rel" claude
    accept agent_allows "$rel" none
done
for rel in AGENTS.md README.md .githooks/pre-commit docs/install.md; do accept agent_allows "$rel" codex; done
for rel in CLAUDE.md .claude/hooks/notify.sh .claude/rules/security.md .claude/skills/audit.md .claude/settings.json .claude/protected-branches; do
    reject agent_allows "$rel" codex
done
reject agent_allows AGENTS.md claude
accept agent_allows AGENTS.md none
accept agent_allows CLAUDE.md none
accept agent_allows CLAUDE.md ""
# crc32 matches zlib: crc32("123456789") = cbf43926
[[ "$(printf '123456789' | crc32_stdin)" == cbf43926 ]] || { err "FAIL: crc32_stdin"; exit 1; }
count=$((count + 1))
# resolve_agent: persisted value wins; unset without a terminal fails and never reads input
agent_tmp="$(mktemp -d)"
registry_create "$agent_tmp" 3.2.3 '[]' codex
YES_MODE=false; LAUNCH_AGENT=ask
accept resolve_agent "$agent_tmp"
[[ "$PROJECT_AGENT" == codex ]] || { err "FAIL: persisted agent not used"; exit 1; }
count=$((count + 1))
LAUNCH_AGENT=claude
accept resolve_agent "$agent_tmp"
[[ "$PROJECT_AGENT" == claude && "$(registry_agent "$agent_tmp")" == claude ]] || { err "FAIL: --agent did not override and persist"; exit 1; }
count=$((count + 1))
registry_create "$agent_tmp" 3.2.3 '[]'
LAUNCH_AGENT=ask
_stdin_is_interactive() { return 1; }
reject resolve_agent "$agent_tmp"
YES_MODE=true
_stdin_is_interactive() { return 0; }
reject resolve_agent "$agent_tmp"
YES_MODE=false
accept resolve_agent "$agent_tmp" <<< "2"
[[ "$PROJECT_AGENT" == codex && "$(registry_agent "$agent_tmp")" == codex ]] || { err "FAIL: prompt answer not persisted"; exit 1; }
count=$((count + 1))
registry_create "$agent_tmp" 3.2.3 '[]'
reject resolve_agent "$agent_tmp" < /dev/null
rm -rf "$agent_tmp"

printf 'PASS: %s input, boundary, EOF, and no-side-effect checks\n' "$count"
