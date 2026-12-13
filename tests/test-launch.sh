#!/usr/bin/env bash
# Tests for the agent menu, template list, model defaults and the tmux/screen/bash launch step.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/bootstrap.sh"
set +e
TMP="$(mktemp -d)"; trap 'rm -rf -- "$TMP"' EXIT
fails=0; count=0
ok() { count=$((count+1)); if ! eval "$1"; then fails=$((fails+1)); printf 'FAIL: %s\n' "$2" >&2; fi; }

# --agent=X-desktop splits into vendor and client
parse_args --agent=claude-desktop myproj >/dev/null 2>&1
ok '[[ "$LAUNCH_AGENT" == claude && "$LAUNCH_CLIENT" == desktop ]]' "claude-desktop parse"
parse_args --agent=codex myproj >/dev/null 2>&1
ok '[[ "$LAUNCH_AGENT" == codex && "$LAUNCH_CLIENT" == cli ]]' "codex parse"

# templates
ok '[[ "$(list_templates | tr "\n" " ")" == "claude-code codex powershell python skill " ]]' "template list order"
ok '[[ "$(template_default_agent codex)" == codex && "$(template_default_agent python)" == claude && "$(template_default_agent claude-code)" == claude ]]' "template default agent"
ok '[[ ! -e "$TEMPLATES_DIR/codex/project/CLAUDE.md.x" && -f "$TEMPLATES_DIR/codex/project/AGENTS.md" && -f "$TEMPLATES_DIR/python/project/pyproject.toml" ]]' "template files"
ok 'grep -q "^name = \"{{PROJECT_NAME}}\"" "$TEMPLATES_DIR/python/project/pyproject.toml"' "python placeholder"

# agent menu: Enter = Claude Code (Codex for the codex template); 4 = Codex Desktop
_interactive() { return 0; }
TEMPLATE_NAME=claude-code; PROJECT_NAME=p
prompt_launch_agent <<< "" >/dev/null 2>&1
ok '[[ "$LAUNCH_AGENT/$LAUNCH_CLIENT" == claude/cli ]]' "agent Enter -> claude cli"
prompt_launch_agent <<< "4" >/dev/null 2>&1
ok '[[ "$LAUNCH_AGENT/$LAUNCH_CLIENT" == codex/desktop ]]' "agent 4 -> codex desktop"
prompt_launch_agent <<< "5" >/dev/null 2>&1
ok '[[ "$LAUNCH_AGENT" == none ]]' "agent 5 -> none"
TEMPLATE_NAME=codex
prompt_launch_agent <<< "" >/dev/null 2>&1
ok '[[ "$LAUNCH_AGENT/$LAUNCH_CLIENT" == codex/cli ]]' "codex template Enter -> codex"
agent_launches_t() { LAUNCH_AGENT=$1 LAUNCH_CLIENT=$2 agent_launches; }
ok 'agent_launches_t claude cli && ! agent_launches_t claude desktop && ! agent_launches_t none cli' "agent_launches"

# model defaults: opusplan / medium on Enter, with and without a terminal
LAUNCH_AGENT=claude; LAUNCH_CLIENT=cli
prompt_claude_options <<< $'\n\n\n' >/dev/null 2>&1
ok '[[ "${LAUNCH_CMD[*]}" == "claude --dangerously-skip-permissions --model opusplan --effort medium" ]]' "interactive defaults: ${LAUNCH_CMD[*]}"
ok '[[ "$LAUNCH_MODEL_LABEL" == opusplan/medium ]]' "model label"
prompt_claude_options <<< $'n\n1\n3\n' >/dev/null 2>&1
ok '[[ "${LAUNCH_CMD[*]}" == "claude --model haiku --effort high" ]]' "explicit choices: ${LAUNCH_CMD[*]}"
_interactive() { return 1; }
prompt_claude_options </dev/null >/dev/null 2>&1
ok '[[ "${LAUNCH_CMD[*]}" == "claude --dangerously-skip-permissions --model opusplan --effort medium" ]]' "non-interactive defaults"

# launch location: Enter = tmux; label names the model; flag skips the prompt
_interactive() { return 0; }
MUX=ask; LAUNCH_MODEL_LABEL=opusplan/medium; PROJECT_NAME=p
out="$(prompt_mux <<< "" 2>&1 >/dev/null)"
prompt_mux <<< "" >/dev/null 2>&1
ok '[[ "$MUX" == tmux ]]' "mux Enter -> tmux"
ok '[[ "$out" == *"launch opusplan/medium in tmux"* && "$out" == *"in screen"* && "$out" == *"in bash"* ]]' "mux labels"
MUX=ask; prompt_mux <<< "3" >/dev/null 2>&1; ok '[[ "$MUX" == bash ]]' "mux 3 -> bash"
MUX=screen; prompt_mux </dev/null >/dev/null 2>&1; ok '[[ "$MUX" == screen ]]' "--mux skips prompt"

# stubs for tmux and screen: record arguments
BIN="$TMP/bin"; mkdir -p "$BIN"
printf '#!/bin/sh\necho "$@" >> "%s/tmux.log"\n[ "$1" = has-session ] && exit 1\nexit 0\n' "$TMP" > "$BIN/tmux"
printf '#!/bin/sh\necho "$@" >> "%s/screen.log"\nexit 0\n' "$TMP" > "$BIN/screen"
chmod +x "$BIN/tmux" "$BIN/screen"
mkdir -p "$TMP/empty"
ok '[[ "$(PATH="$TMP/empty" default_mux)" == bash ]]' "default_mux without tools"
ok '[[ "$(PATH="$BIN:$PATH" default_mux)" == tmux ]]' "default_mux prefers tmux"
ok '[[ "$(PATH="$BIN:$PATH" unique_session_name proj)" == proj ]]' "session name free"
printf '#!/bin/sh\n[ "$1" = has-session ] && [ "$3" = "=proj" ] && exit 0\n[ "$1" = has-session ] && exit 1\nexit 0\n' > "$BIN/tmux"
ok '[[ "$(PATH="$BIN:$PATH" unique_session_name proj)" == proj-2 ]]' "session name taken -> proj-2"

# run_in_mux in tmux: title = project name, start folder = project dir (exec is replaced by a shell function)
printf '#!/bin/sh\necho "$@" >> "%s/tmux.log"\nexit 1\n' "$TMP" > "$BIN/tmux"
printf '#!/bin/sh\nexit 0\n' > "$BIN/claude"; chmod +x "$BIN/claude"
exec() { command "$@"; }
PROJECT_NAME=proj; PROJECT_DIR="$TMP/proj"; mkdir -p "$PROJECT_DIR"; MUX=tmux
unset TMUX
( PATH="$BIN:$PATH"; _in_tty() { :; }; run_in_mux claude --model opusplan ) >/dev/null 2>&1 </dev/null
ok '! grep -q "new-session" "$TMP/tmux.log" 2>/dev/null' "no tty -> falls back, no tmux call"
unset -f exec

# global setup detection
ok '! global_is_configured "$TMP/home"' "global not configured"
mkdir -p "$TMP/home/.claude/hooks"; touch "$TMP/home/.claude/hooks/auto-import-skill.sh"
printf '# auto-venv cd override\nexport CLAUDE_PROTECTED_BRANCHES=""\n' > "$TMP/home/.bashrc"
ok 'global_is_configured "$TMP/home"' "global configured"

# launch summary
PROJECT_DIR=/x/p; MUX=tmux; LAUNCH_MODEL_LABEL=opusplan/medium
LAUNCH_AGENT=claude; LAUNCH_CLIENT=cli;     ok '[[ "$(launch_summary)" == "opusplan/medium in tmux (session title: proj)" ]]' "summary cli"
LAUNCH_AGENT=codex;  LAUNCH_CLIENT=desktop; ok '[[ "$(launch_summary)" == *"Open /x/p in Codex Desktop"* ]]' "summary desktop"
LAUNCH_AGENT=none;   LAUNCH_CLIENT=cli;     ok '[[ "$(launch_summary)" == nothing* ]]' "summary none"

# desktop handoff prints the folder and starts nothing
out="$(LAUNCH_AGENT=claude PROJECT_DIR=/x/p SSH_CONNECTION= print_desktop_handoff 2>&1)"
ok '[[ "$out" == *"/x/p"* && "$out" == *"Claude Desktop"* ]]' "desktop handoff"
out="$(LAUNCH_AGENT=claude PROJECT_DIR=/x/p SSH_CONNECTION="1 2 3 4" print_desktop_handoff 2>&1)"
ok '[[ "$out" == *"SSH"* ]]' "desktop handoff warns over ssh"

# --- end to end, throwaway HOME, stub agents. stdin answers: confirm path, no bare repo, proceed.
e2e() {  # e2e NAME ARGS... ; leaves the project in $E2E/work/NAME
    local name="$1"; shift
    mkdir -p "$E2E/work"
    ( cd "$E2E/work" && printf 'y\nn\ny\n' | env -u TMUX -u STY HOME="$E2E/home" PATH="$E2E/bin:$PATH" MKPROJ_REPOSITORIES_DIR="$E2E/repos" \
        GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@x.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@x.invalid \
        bash "$ROOT/bootstrap.sh" --no-global "$name" "$@" ) > "$E2E/out.$name" 2>&1
}
E2E="$TMP/e2e"; mkdir -p "$E2E/bin" "$E2E/home"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" > "%s/agent.log"\n' "$E2E" > "$E2E/bin/codex"; cp "$E2E/bin/codex" "$E2E/bin/claude"; chmod +x "$E2E/bin/"*
e2e cx-one --template codex --agent=codex --mux=bash
W="$E2E/work/cx-one"
ok '[[ -f "$W/AGENTS.md" && ! -e "$W/CLAUDE.md" && ! -e "$W/.claude/settings.json" ]]' "codex template and agent: AGENTS.md only"
ok '[[ -f "$E2E/agent.log" && "$(cat "$E2E/agent.log")" == "" ]]' "codex ran with no arguments"
ok 'grep -q "no CLAUDE.md" "$E2E/out.cx-one" && ! grep -q "settings.json +" "$E2E/out.cx-one"' "review screen follows the codex agent"
rm -f "$E2E/agent.log"
e2e cl-desk --agent=claude-desktop
W="$E2E/work/cl-desk"
ok '[[ -f "$W/CLAUDE.md" && ! -e "$W/AGENTS.md" && ! -e "$W/connect.sh" && ! -e "$E2E/agent.log" ]]' "claude desktop: CLAUDE.md only, no connect scripts, nothing launched"
ok 'grep -q "Open this folder as the working folder in Claude Desktop" "$E2E/out.cl-desk"' "desktop prints the folder"
e2e py-one --template python --agent=none
ok '[[ -f "$E2E/work/py-one/pyproject.toml" ]] && grep -q "name = \"py-one\"" "$E2E/work/py-one/pyproject.toml"' "python template renders pyproject.toml"
ok '( cd "$E2E/work/py-one" && bash test.sh ) >"$E2E/pytest.out" 2>&1' "a new project's test.sh passes before any test exists (see $E2E/pytest.out)"
ok '[[ ! -e "$E2E/work/py-one/tasks/skills-manifest.md" ]]' "no skills-manifest.md stub (the import hook creates it)"
e2e cc-foo --template skill --agent=none
W="$E2E/work/cc-foo"
ok '[[ -x "$W/install.sh" && -x "$W/test.sh" && "$(sed -n 2p "$W/skill/SKILL.md")" == "name: foo" ]]' "skill template: skill/SKILL.md named foo, install.sh"
ok '[[ ! -e "$W/run.sh" && ! -e "$W/src" && ! -e "$W/config" && ! -e "$W/docs/api-keys.md" && ! -e "$W/docs/adding-agents.md" && ! -e "$W/docs/customizing.md" ]]' "skill template: no run.sh, src/, config/ or unused docs"
ok 'grep -qxF "/t[A-Z]*" "$W/.gitignore" && ! grep -rq "{{" "$W/README.md" "$W/CLAUDE.md" "$W/skill" "$W/docs"' "skill template: drop-file ignore line, no leftover placeholders"
ok '( cd "$W" && bash test.sh ) >"$E2E/skilltest.out" 2>&1' "skill project test.sh passes (see $E2E/skilltest.out)"
ok 'grep -q "skill/  tests/" "$E2E/out.cc-foo" && grep -q "install.sh  test.sh" "$E2E/out.cc-foo" && ! grep -q "run.sh" "$E2E/out.cc-foo"' "review screen follows the skill template"
# A clone has only tracked files. Its self-test must pass too (3.8.0 built templates had no responses/).
CLEAN="$TMP/clean"; mkdir -p "$CLEAN"
( cd "$ROOT" && git ls-files -z | xargs -0 cp --parents -t "$CLEAN" )
( cd "$TMP" && TMPDIR="$TMP" bash "$CLEAN/bootstrap.sh" --test --template skill </dev/null ) >"$TMP/clean.out" 2>&1
ok '! grep -q "FAIL" "$TMP/clean.out"' "self-test of the skill template from tracked files only (see $TMP/clean.out)"
e2e cl-one --agent=claude --mux=bash
ok '[[ "$(cat "$E2E/agent.log")" == "--dangerously-skip-permissions --model opusplan --effort medium" ]]' "claude defaults: $(cat "$E2E/agent.log" 2>/dev/null)"

# --- no name: help, not an error
HELPDIR="$TMP/helpdir"; mkdir -p "$HELPDIR/Mixed Case"; 
out="$(cd "$HELPDIR" && bash "$ROOT/bootstrap.sh" </dev/null 2>&1)"; rc=$?
ok '[[ $rc -eq 2 && "$out" == *"mkproj NAME"* && "$out" != *"failed in phase"* ]]' "no name prints help"
mkdir -p "$TMP/work-dir" && echo x > "$TMP/work-dir/file"
out="$(cd "$TMP/work-dir" && bash "$ROOT/bootstrap.sh" </dev/null 2>&1)"; rc=$?
ok '[[ $rc -eq 2 && "$out" == *"mkproj NAME"* ]]' "no name in a non-empty folder without .git prints help"
mkdir -p "$TMP/resume-dir" && git -C "$TMP/resume-dir" init -q && echo x > "$TMP/resume-dir/file"
out="$(cd "$TMP/resume-dir" && bash "$ROOT/bootstrap.sh" </dev/null 2>&1)"
ok '[[ "$out" != *"mkproj NAME"* ]]' "no name in a folder with .git resumes in place"

if (( fails )); then printf '%d of %d launch checks failed\n' "$fails" "$count" >&2; exit 1; fi
printf 'PASS: %d launch, menu and template checks\n' "$count"
