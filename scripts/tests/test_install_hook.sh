#!/usr/bin/env bash
# Harness adapter install (scripts/harness/claude-code/install.sh): the
# [code-guardian] auto-mode rules in ~/.claude/settings.json.
# Contract: docs/logging.md → Harness adapters.
. "$(dirname "$0")/helpers.sh"

INSTALL="$REPO_ROOT/scripts/harness/claude-code/install.sh"

# run install.sh against the fake HOME; stdout lands in $OUT
run_install() {
  OUT="$(HOME="$FAKE_HOME" CLAUDECODE=1 bash "$INSTALL" 2>>"$STDERR_LOG")"
}

assert_settings() { # <jq-filter, $d = the deny list> <description>
  if jq -e --argjson d "${DENY_JSON:-[]}" "$1" "$FAKE_HOME/.claude/settings.json" >/dev/null 2>&1; then
    printf 'ok   %s: %s\n' "$CASE" "$2"
  else
    printf 'FAIL %s: %s\n     autoMode: %s\n' "$CASE" "$2" \
      "$(jq -c .autoMode "$FAKE_HOME/.claude/settings.json" 2>&1 | cut -c1-300)"
    FAILED=1
  fi
}

assert_out() { # <substring> <description>
  case "$OUT" in
    (*"$1"*) printf 'ok   %s: %s\n' "$CASE" "$2";;
    (*) printf 'FAIL %s: %s (want "%s")\n     out: %s\n' "$CASE" "$2" "$1" "$OUT"; FAILED=1;;
  esac
}

install_case() { # <case-name> [config lines…]
  new_case "$1"; shift
  mkdir -p "$FAKE_HOME/work"
  for l in "$@"; do printf -- '%s\n' "$l"; done > "$FAKE_HOME/work/CONFIG.md"
}

# --- fresh settings: built-in rules kept, both slugs from CONFIG.md -------------
install_case fresh '- github_repo: acme/widgets' '- definition_repo: `acme/guardian` # def'
run_install
assert_settings '.autoMode.environment[0] == "$defaults" and .autoMode.allow[0] == "$defaults"' 'new lists start with $defaults'
assert_settings '.autoMode.environment | any(startswith("[code-guardian]") and contains("acme/widgets") and contains("acme/guardian"))' 'environment names target and definition repo'
assert_settings '.autoMode.allow | any(startswith("[code-guardian]") and contains("definition-issue.sh file") and contains("acme/guardian"))' 'tracking-issue rule names the definition repo'
assert_settings '.autoMode.allow | any(startswith("[code-guardian]") and contains("curl -X PUT"))' 'artifact upload rule present'
assert_settings '.autoMode.allow | any(startswith("[code-guardian]") and contains("curl -X PUT") and contains("/work/audit/") and contains("/work/benchmark/") and contains("/work/reviews/pr-artifacts/") and contains("/work/survey/"))' 'upload rule names every published report directory'
# a doc that publishes an html file from another work/ directory needs it in the rule too
for d in $(grep -ohE '(\$HOME/|@)work/[a-z/-]+/[a-z<>-]+\.html' "$REPO_ROOT"/docs/*.md | sed -e 's|^[^w]*||' -e 's|/[^/]*$|/|' | sort -u); do
  assert_settings ".autoMode.allow | any(startswith(\"[code-guardian]\") and contains(\"curl -X PUT\") and contains(\"/$d\"))" "upload rule names $d, a publish directory in docs/"
done
assert_settings '.autoMode.allow | any(startswith("[code-guardian]") and contains("schedule_once") and contains("scripts/dispatch.sh plan"))' 'review dispatch rule present'
assert_settings '[.hooks.Stop[]?.hooks[]?.command] | any(endswith("enforce-review-completion.sh"))' 'hooks still registered'
assert_settings '[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[]?.command] | any(endswith("guard-definition-issue.sh"))' 'definition-issue guard registered on PreToolUse Bash'
assert_settings '[.hooks.PermissionDenied[]?.hooks[]?.command] | any(endswith("log-permission-denied.sh"))' 'classifier-block hook registered on PermissionDenied'
assert_settings '[.hooks.StopFailure[]?.hooks[]?.command] | any(endswith("log-api-failure.sh"))' 'API-failure hook registered on StopFailure'
assert_settings '.autoMode.allow | any(startswith("[code-guardian]") and contains("scripts/review-pr.sh") and contains("acme/widgets"))' 'review executor rule names the target repo'
assert_settings '.autoMode.allow | any(startswith("[code-guardian]") and contains("review-skill"))' 'skill subagent rule present'
assert_settings '.autoMode.allow | any(startswith("[code-guardian]") and contains("work-backup.sh persist"))' 'backup rule present'
assert_settings '.autoMode.allow | any(startswith("[code-guardian]") and contains("work/survey/"))' 'survey upload covered'
run_install
assert_out "already installed" 'second run is a no-op'

# --- operator entries stay, own entries are replaced -----------------------------
install_case operator_kept '- github_repo: acme/widgets' '- definition_repo: acme/guardian'
mkdir -p "$FAKE_HOME/.claude"
echo '{"theme":"dark","autoMode":{"allow":["operator rule"]}}' > "$FAKE_HOME/.claude/settings.json"
run_install
assert_settings '.autoMode.allow[0] == "operator rule" and (.autoMode.allow | index("$defaults") | not)' 'operator list kept as written, no $defaults added'
assert_settings '.theme == "dark"' 'other keys stay'
printf -- '- github_repo: acme/widgets\n- definition_repo: acme/guardian2\n' > "$FAKE_HOME/work/CONFIG.md"
run_install
assert_settings '[.autoMode.allow[] | select(startswith("[code-guardian]"))] | length == 8 and (map(select(contains("definition-issue.sh") or contains("definition-pr.sh"))) | length == 2 and all(contains("acme/guardian2")))' 'changed definition_repo replaces own rules'
assert_settings '[.autoMode.environment[] | select(startswith("[code-guardian]"))] | length == 2' 'environment rules not duplicated'

# --- --check names rules an older definition wrote -------------------------------
install_case check_stale_rules '- github_repo: acme/widgets' '- definition_repo: acme/guardian'
run_install
jq '.autoMode.allow |= map(if type == "string" and startswith("[code-guardian]") and contains("review-pr.sh") then "[code-guardian] an older rule" else . end)' \
  "$FAKE_HOME/.claude/settings.json" > "$FAKE_HOME/s.json" && mv "$FAKE_HOME/s.json" "$FAKE_HOME/.claude/settings.json"
OUT="$(HOME="$FAKE_HOME" CLAUDECODE=1 bash "$REPO_ROOT/scripts/harness/claude-code/install.sh" --check 2>&1)"
assert_out "automode-rules" '--check names stale [code-guardian] rules'
jq '.hooks.StopFailure = []' "$FAKE_HOME/.claude/settings.json" > "$FAKE_HOME/s.json" && mv "$FAKE_HOME/s.json" "$FAKE_HOME/.claude/settings.json"
OUT="$(HOME="$FAKE_HOME" CLAUDECODE=1 bash "$REPO_ROOT/scripts/harness/claude-code/install.sh" --check 2>&1)"
assert_out "hooks" '--check names a missing hook'
run_install
OUT="$(HOME="$FAKE_HOME" CLAUDECODE=1 bash "$REPO_ROOT/scripts/harness/claude-code/install.sh" --check 2>&1)"
if [ -z "$OUT" ]; then printf 'ok   %s: %s\n' "$CASE" '--check silent after a re-install'
else printf 'FAIL %s: --check not silent after a re-install: %s\n' "$CASE" "$OUT"; FAILED=1; fi

# --- no CONFIG.md yet: definition repo from $HOME's origin ------------------------
install_case origin_fallback
rm -f "$FAKE_HOME/work/CONFIG.md"
git -C "$FAKE_HOME" init -q && git -C "$FAKE_HOME" remote add origin "https://x-access-token:secret@github.com/acme/guardian.git"
run_install
assert_settings '.autoMode.allow | any(startswith("[code-guardian]") and contains("on acme/guardian with"))' 'definition repo from origin, host stripped'
assert_settings '[.autoMode[][]] | all(contains("secret") | not)' 'no credential from the origin URL'

# --- definition repo unresolved: tracking-issue rule left out ---------------------
install_case unresolved
run_install
assert_out "definition repo unresolved" 'unresolved definition repo is reported'
assert_settings '.autoMode.allow | all((contains("definition-issue.sh") or contains("definition-pr.sh")) | not)' 'no tracking-issue or draft-PR rule without a slug'

# --- tool deny list and the review-skill agent --------------------------------------
ADAPTER="$REPO_ROOT/scripts/harness/claude-code"
DENY_JSON="$(sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e 's/^[[:space:]]*//' "$ADAPTER/denied-tools.txt" \
  | jq -Rsc 'split("\n") | map(select(length > 0))')"
agent() { printf "%s" "$FAKE_HOME/.claude/agents/review-skill.md"; }
run_check() { OUT="$(HOME="$FAKE_HOME" CLAUDECODE=1 bash "$INSTALL" --check 2>>"$STDERR_LOG")"; }

install_case trim_fresh '- github_repo: acme/widgets'
mkdir -p "$FAKE_HOME/.claude"
echo '{"permissions":{"defaultMode":"auto","deny":["Bash(rm -rf *)"]}}' > "$FAKE_HOME/.claude/settings.json"
run_check
assert_out "tool-deny skill-agent" '--check names both parts before the install'
run_install
assert_settings '.permissions.deny == ["Bash(rm -rf *)"] + $d' 'deny list appended after the operator entry'
assert_settings '.permissions.defaultMode == "auto"' 'other permission keys stay'
if cmp -s "$ADAPTER/agents/review-skill.md" "$(agent)"; then printf 'ok   %s: review-skill agent installed\n' "$CASE"
else printf 'FAIL %s: review-skill agent missing or different\n' "$CASE"; FAILED=1; fi
run_check
if [ -z "$OUT" ]; then printf 'ok   %s: --check prints nothing once installed\n' "$CASE"
else printf 'FAIL %s: --check after install printed "%s"\n' "$CASE" "$OUT"; FAILED=1; fi
run_install
assert_out "already installed" 'second run is a no-op'
assert_settings '[.permissions.deny[] | select(. as $x | $d | index([$x]))] | length == ($d | length)' 'no duplicate deny entries'

# a name dropped from denied-tools.txt leaves settings.json; a stale agent is replaced
echo '["mcp__platform-outbound__gone_tool"]' > "$FAKE_HOME/.claude/.code-guardian-denied-tools.json"
jq '.permissions.deny += ["mcp__platform-outbound__gone_tool"]' "$FAKE_HOME/.claude/settings.json" > "$SANDBOX/s.json" \
  && mv "$SANDBOX/s.json" "$FAKE_HOME/.claude/settings.json"
echo "stale" >> "$(agent)"
run_install
assert_settings '.permissions.deny | index("mcp__platform-outbound__gone_tool") | not' 'a dropped name is removed'
assert_settings '.permissions.deny[0] == "Bash(rm -rf *)"' 'the operator entry stays'
if cmp -s "$ADAPTER/agents/review-skill.md" "$(agent)"; then printf 'ok   %s: stale agent replaced\n' "$CASE"
else printf 'FAIL %s: stale agent not replaced\n' "$CASE"; FAILED=1; fi

# another harness: nothing written, --check silent
install_case trim_other_harness
OUT="$(HOME="$FAKE_HOME" CLAUDECODE=0 bash "$INSTALL" 2>>"$STDERR_LOG")"
assert_out "not the Claude Code harness" 'other harness prints the notice'
if [ ! -e "$FAKE_HOME/.claude/settings.json" ] && [ ! -e "$(agent)" ]; then
  printf 'ok   %s: nothing written on another harness\n' "$CASE"
else printf 'FAIL %s: files written on another harness\n' "$CASE"; FAILED=1; fi
OUT="$(HOME="$FAKE_HOME" CLAUDECODE=0 bash "$INSTALL" --check 2>>"$STDERR_LOG")"
if [ -z "$OUT" ]; then printf 'ok   %s: --check silent on another harness\n' "$CASE"
else printf 'FAIL %s: --check printed "%s" on another harness\n' "$CASE" "$OUT"; FAILED=1; fi

# --- fail closed: an empty deny list or no jq never passes ---------------------------
# a copy of scripts/ so the test can break denied-tools.txt
copy_adapter() {
  cp -R "$REPO_ROOT/scripts" "$SANDBOX/scripts"
  CINSTALL="$SANDBOX/scripts/harness/claude-code/install.sh"
  CDENY="$SANDBOX/scripts/harness/claude-code/denied-tools.txt"
}
crun() { RC=0; OUT="$(HOME="$FAKE_HOME" CLAUDECODE=1 bash "$CINSTALL" "$@" 2>>"$STDERR_LOG")" || RC=$?; }

for broken in empty comments-only missing unreadable; do
  install_case "deny_refused_$broken" '- github_repo: acme/widgets'
  copy_adapter
  crun
  assert_rc 0 'the first install passes'
  crun --check
  assert_rc 0 '--check exits 0 when every part is current'
  check_eq "$OUT" "" '--check prints nothing when every part is current'
  cp "$FAKE_HOME/.claude/settings.json" "$SANDBOX/settings.before"
  cp "$FAKE_HOME/.claude/.code-guardian-denied-tools.json" "$SANDBOX/owned.before"
  case "$broken" in
    (empty) : > "$CDENY";;
    (comments-only) printf '# no tools\n\n   \n' > "$CDENY";;
    (missing) rm -f "$CDENY";;
    (unreadable) rm -f "$CDENY"; mkdir "$CDENY";;   # a directory: unreadable as a file, as root too
  esac
  : > "$STDERR_LOG"
  crun
  assert_rc 1 "a $broken denied-tools.txt makes the install exit 1"
  if cmp -s "$FAKE_HOME/.claude/settings.json" "$SANDBOX/settings.before" \
     && cmp -s "$FAKE_HOME/.claude/.code-guardian-denied-tools.json" "$SANDBOX/owned.before"; then
    printf 'ok   %s: settings.json and the deny record stay byte-unchanged\n' "$CASE"
  else printf 'FAIL %s: the refused install changed settings.json or the deny record\n' "$CASE"; FAILED=1; fi
  if grep -q 'names no tool' "$STDERR_LOG"; then printf 'ok   %s: the refusal names the deny list on stderr\n' "$CASE"
  else printf 'FAIL %s: no refusal line on stderr\n' "$CASE"; FAILED=1; fi
  crun --check
  assert_rc 1 '--check exits 1 on a broken deny list'
  check_eq "$OUT" "deny-list-unreadable" '--check names deny-list-unreadable'
done

# --check exits 1 for every part it names: tool-deny drift
install_case check_rc_tool_deny '- github_repo: acme/widgets'
copy_adapter
crun
jq '.permissions.deny |= .[1:]' "$FAKE_HOME/.claude/settings.json" > "$SANDBOX/s.json" \
  && mv "$SANDBOX/s.json" "$FAKE_HOME/.claude/settings.json"
crun --check
assert_rc 1 '--check exits 1 on tool-deny drift'
check_eq "$OUT" "tool-deny" '--check names tool-deny'

# no jq on PATH: --check names jq-missing, the install writes nothing; both exit 1
install_case no_jq '- github_repo: acme/widgets'
mkdir -p "$SANDBOX/nojq"
for t in bash dirname; do ln -s "$(command -v "$t")" "$SANDBOX/nojq/$t"; done
RC=0; OUT="$(HOME="$FAKE_HOME" CLAUDECODE=1 PATH="$SANDBOX/nojq" "$SANDBOX/nojq/bash" "$INSTALL" --check 2>>"$STDERR_LOG")" || RC=$?
assert_rc 1 '--check without jq exits 1'
check_eq "$OUT" "jq-missing" '--check without jq names jq-missing'
: > "$STDERR_LOG"
RC=0; OUT="$(HOME="$FAKE_HOME" CLAUDECODE=1 PATH="$SANDBOX/nojq" "$SANDBOX/nojq/bash" "$INSTALL" 2>>"$STDERR_LOG")" || RC=$?
assert_rc 1 'the install without jq exits 1'
if [ ! -e "$FAKE_HOME/.claude/settings.json" ] && grep -q 'jq missing' "$STDERR_LOG"; then
  printf 'ok   %s: nothing written without jq, the cause on stderr\n' "$CASE"
else printf 'FAIL %s: the install without jq wrote settings or said nothing\n' "$CASE"; FAILED=1; fi

# a jq that is on PATH but fails: never read as a broken deny list
REAL_JQ="$(command -v jq)"
for shim in always deny-read; do
  install_case "jq_fails_$shim" '- github_repo: acme/widgets'
  copy_adapter
  crun
  cp "$FAKE_HOME/.claude/settings.json" "$SANDBOX/settings.before"
  cp "$FAKE_HOME/.claude/.code-guardian-denied-tools.json" "$SANDBOX/owned.before"
  mkdir -p "$SANDBOX/shim"
  if [ "$shim" = always ]; then printf '#!/bin/sh\nexit 3\n' > "$SANDBOX/shim/jq"
  else printf '#!/bin/sh\ncase " $* " in (*" -Rsc "*) exit 3;; esac\nexec "%s" "$@"\n' "$REAL_JQ" > "$SANDBOX/shim/jq"; fi
  chmod +x "$SANDBOX/shim/jq"
  RC=0; OUT="$(HOME="$FAKE_HOME" CLAUDECODE=1 PATH="$SANDBOX/shim:$PATH" bash "$CINSTALL" --check 2>>"$STDERR_LOG")" || RC=$?
  assert_rc 1 "--check exits 1 when jq fails ($shim)"
  check_eq "$OUT" "jq-missing" "--check names jq-missing, not the deny list ($shim)"
  : > "$STDERR_LOG"
  RC=0; OUT="$(HOME="$FAKE_HOME" CLAUDECODE=1 PATH="$SANDBOX/shim:$PATH" bash "$CINSTALL" 2>>"$STDERR_LOG")" || RC=$?
  assert_rc 1 "the install exits 1 when jq fails ($shim)"
  if cmp -s "$FAKE_HOME/.claude/settings.json" "$SANDBOX/settings.before" \
     && cmp -s "$FAKE_HOME/.claude/.code-guardian-denied-tools.json" "$SANDBOX/owned.before"; then
    printf 'ok   %s: settings.json and the deny record stay byte-unchanged\n' "$CASE"
  else printf 'FAIL %s: the install with a failing jq changed settings.json or the deny record\n' "$CASE"; FAILED=1; fi
  if grep -q 'jq' "$STDERR_LOG" && ! grep -q 'names no tool' "$STDERR_LOG"; then
    printf 'ok   %s: stderr names jq, not the deny list\n' "$CASE"
  else printf 'FAIL %s: stderr does not name the jq fault: %s\n' "$CASE" "$(cat "$STDERR_LOG")"; FAILED=1; fi
done

# --- the settings lock (DAM runtime-delivery.md → Writing a file) ------------------
# another writer holds $SETTINGS.lock: the install waits for it, reads the file
# only then, and keeps the key that writer landed inside its section
install_case lock_wait '- github_repo: acme/widgets'
S="$FAKE_HOME/.claude/settings.json"
mkdir -p "$FAKE_HOME/.claude"
echo '{"theme":"dark"}' > "$S"
# it reads the file as it takes the lock and renames its copy over it a second
# later: an install that wrote in between would lose its hooks to that copy
( set -o noclobber; printf '%s:sync' "$BASHPID" > "$S.lock"
  jq '.env.OTEL_EXPORTER = "otlp"' "$S" > "$S.w"
  sleep 1
  mv "$S.w" "$S"
  rm -f "$S.lock" ) &
writer=$!
sleep 0.3
run_install
wait "$writer"
assert_settings '.env.OTEL_EXPORTER == "otlp" and .theme == "dark"' "the other writer's keys survive"
assert_settings '[.hooks.Stop[]?.hooks[]?.command] | any(endswith("enforce-review-completion.sh"))' 'the install still lands once the lock is free'
if [ ! -e "$S.lock" ] && [ -z "$(find "$FAKE_HOME/.claude" -maxdepth 1 -name 'settings.json.??????')" ]; then
  printf 'ok   %s: no lock and no staged copy left behind\n' "$CASE"
else printf 'FAIL %s: lock or staged copy left in .claude\n' "$CASE"; FAILED=1; fi

# a lock held for the whole wait: the file is not written without it
install_case lock_held '- github_repo: acme/widgets'
S="$FAKE_HOME/.claude/settings.json"
mkdir -p "$FAKE_HOME/.claude"
echo '{"theme":"dark"}' > "$S"
printf '%s:sync' "$$" > "$S.lock"
run_install
assert_settings '. == {"theme":"dark"}' 'a held lock leaves the file as it is'
if grep -q 'locked by another writer' "$STDERR_LOG" && [ "$(cat "$S.lock")" = "$$:sync" ]; then
  printf 'ok   %s: says why on stderr and keeps the other lock\n' "$CASE"
else printf 'FAIL %s: no stderr line, or the other lock was removed\n' "$CASE"; FAILED=1; fi

# a lock older than 30 s whose holder is gone is broken
install_case lock_stale '- github_repo: acme/widgets'
S="$FAKE_HOME/.claude/settings.json"
mkdir -p "$FAKE_HOME/.claude"
echo '{}' > "$S"
bash -c 'exit 0' & dead=$!; wait "$dead"
printf '%s:sync' "$dead" > "$S.lock"
touch -d '@'"$(( $(date +%s) - 60 ))" "$S.lock"
run_install
assert_settings '[.hooks.Stop[]?.hooks[]?.command] | any(endswith("enforce-review-completion.sh"))' 'a stale lock of a dead writer is broken'
if [ ! -e "$S.lock" ]; then printf 'ok   %s: own lock released\n' "$CASE"
else printf 'FAIL %s: lock left behind\n' "$CASE"; FAILED=1; fi

# a settings file that does not parse is kept byte for byte
install_case broken_json '- github_repo: acme/widgets'
S="$FAKE_HOME/.claude/settings.json"
mkdir -p "$FAKE_HOME/.claude"
printf '{"theme": "dark",\n' > "$S"
cp "$S" "$SANDBOX/before"
run_install
if cmp -s "$S" "$SANDBOX/before" && grep -q 'left unchanged' "$STDERR_LOG" && [ ! -e "$S.lock" ]; then
  printf 'ok   %s: broken JSON left byte-identical, said on stderr\n' "$CASE"
else printf 'FAIL %s: broken settings.json changed, or no stderr line\n' "$CASE"; FAILED=1; fi

# --- no procedure names a denied tool --------------------------------------------------
# the deny list removes a tool from every session: a doc that calls one would
# fail on a deployed instance
new_case trim_unused_only
DOCS=("$REPO_ROOT/CLAUDE.md" "$REPO_ROOT/AGENTS.md" "$REPO_ROOT/ONBOARDING.md" "$REPO_ROOT/README.md"
      "$REPO_ROOT"/docs/*.md "$REPO_ROOT"/scripts/templates/* "$REPO_ROOT"/.agents/skills/*/SKILL.md)
names_tool() { # <tool> — true when a doc names it
  local pat
  case "$1" in
    mcp__*) pat="(^|[^A-Za-z0-9_]|__)${1##*__}([^A-Za-z0-9_]|\$)" ;;
    *) pat="\`${1}\`|${1} tool|${1}\\(" ;;
  esac
  grep -lE "$pat" "${DOCS[@]}" >/dev/null 2>&1
}
if names_tool mcp__platform-outbound__create_artifact_upload_url && names_tool Skill; then
  printf 'ok   %s: the scan finds tools the procedures do name\n' "$CASE"
else printf 'FAIL %s: the scan misses named tools — the guard below proves nothing\n' "$CASE"; FAILED=1; fi
named=""
for t in $(printf '%s' "$DENY_JSON" | jq -r '.[]'); do names_tool "$t" && named="$named $t"; done
if [ -z "$named" ]; then printf 'ok   %s: no doc names a denied tool\n' "$CASE"
else printf 'FAIL %s: denied tools named by a procedure:%s\n' "$CASE" "$named"; FAILED=1; fi

# --- the platform's prompts keep their tools ---------------------------------------
# a Kit Update prompt (DAM kit-update-prompt.ts) calls these, and a benchmark
# sub-agent's invocation prompt report_result; no doc names them, so the scan
# above cannot protect them
new_case trim_platform_tools
PLATFORM_TOOLS=(list_schedules create_schedule report_kit_updated cancel_kit_update report_result)
grep -qE '^skills:' "$REPO_ROOT/kit.yaml" && PLATFORM_TOOLS+=(install_skill)
denied=""
for t in "${PLATFORM_TOOLS[@]}"; do
  printf '%s' "$DENY_JSON" | jq -e --arg t "mcp__platform-outbound__$t" 'index($t)' >/dev/null && denied="$denied $t"
done
if [ -z "$denied" ]; then printf 'ok   %s: the Kit Update and invocation tools stay available\n' "$CASE"
else printf 'FAIL %s: denied tools a platform prompt calls:%s\n' "$CASE" "$denied"; FAILED=1; fi

exit "$FAILED"
