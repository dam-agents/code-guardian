#!/usr/bin/env bash
# verify-onboarding.sh: post-onboarding structure verification — green path
# passes, every structural break (missing section, malformed row, missing
# roster, inner .git, version drift, bad enum) FAILs with a fix instruction.
. "$(dirname "$0")/helpers.sh"

SHA1="1111111111111111111111111111111111111111"

# fake definition checkout at $FAKE_HOME + matching work/ seeds
seed_home() {
  ( cd "$FAKE_HOME" \
    && git init -q \
    && git config user.email test@example.invalid && git config user.name test \
    && printf '/*\n!/.gitignore\n!/VERSION\n' > .gitignore \
    && printf '9.9.9\n' > VERSION \
    && git add .gitignore VERSION && git commit -qm seed \
    && git checkout -qB main \
    && git remote add origin https://github.com/acme/code-guardian.git )
  date -u +%Y-%m-%dT%H:%M:%SZ > "$FAKE_HOME/.code-guardian-onboarded"
  printf '9.9.9\n' > "$WORK/VERSION"
  printf '# Agent entry point\n' > "$WORK/AGENTS.md"   # ONBOARDING Step 3c
}

seed_memory() {
  {
    printf '# Review Preferences\n\n'
    for s in 'Review Style' 'Focus Areas' 'Ignore List' 'Custom Rules' 'Observed Insights' 'Feedback Log'; do
      printf '## %s\n\n' "$s"
    done
  } > "$WORK/MEMORY.md"
}

seed_lessons() { printf '# Operational Lessons\n' > "$WORK/LESSONS.md"; }

verify_config() { # [extra CONFIG lines…]
  base_config '- definition_repo: acme/code-guardian' "$@"
}

run_verify() {
  OUT="$(WORK_DIR="$WORK" HOME="$FAKE_HOME" CLAUDECODE=0 \
         bash "$REPO_ROOT/scripts/verify-onboarding.sh" 2>&1)"
  RC=$?
}

# --live in the sandbox: the fake gh serves fixtures, preflight runs against them
run_verify_live() {
  OUT="$(WORK_DIR="$WORK" HOME="$FAKE_HOME" CLAUDECODE=0 GH_HOST="" \
         PATH="$T_DIR/bin:$PATH" \
         bash "$REPO_ROOT/scripts/verify-onboarding.sh" --live 2>&1)"
  RC=$?
}

assert_out() { # <grep -E pattern> <description>
  if printf '%s' "$OUT" | grep -Eq "$1"; then
    printf 'ok   %s: %s\n' "$CASE" "$2"
  else
    printf 'FAIL %s: %s (pattern %s)\n     out: %s\n' "$CASE" "$2" "$1" "$OUT"
    FAILED=1
  fi
}

assert_rc() { # <expected> <description>
  if [ "$RC" -eq "$1" ]; then
    printf 'ok   %s: %s\n' "$CASE" "$2"
  else
    printf 'FAIL %s: %s (rc=%s)\n     out: %s\n' "$CASE" "$2" "$RC" "$OUT"
    FAILED=1
  fi
}

assert_not_out() { # <grep -E pattern> <description>
  if printf '%s' "$OUT" | grep -Eq "$1"; then
    printf 'FAIL %s: %s (unexpected match %s)\n     out: %s\n' "$CASE" "$2" "$1" "$OUT"
    FAILED=1
  else
    printf 'ok   %s: %s\n' "$CASE" "$2"
  fi
}

new_case green_path
seed_home; seed_memory; seed_lessons
verify_config
add_row 7 "$SHA1" "2026-07-01T00:00:00Z" APPROVE done
run_verify
assert_rc 0 'clean structure passes'
assert_out '^PASS' 'prints PASS'

# the harness adapter: a part is named with the term install.sh --check prints,
# once, and a fresh install passes
new_case harness_adapter_pi
seed_home; seed_memory; seed_lessons
verify_config
mkdir -p "$FAKE_HOME/.pi/agent"
OUT="$(WORK_DIR="$WORK" HOME="$FAKE_HOME" CLAUDECODE=0 PI_CODING_AGENT=true \
       bash "$REPO_ROOT/scripts/verify-onboarding.sh" 2>&1)"
assert_out 'FAIL hooks .*pi-extension' 'on pi an unlinked extension fails the hooks line'
HOME="$FAKE_HOME" bash "$REPO_ROOT/scripts/harness/pi/install.sh" >/dev/null 2>&1
OUT="$(WORK_DIR="$WORK" HOME="$FAKE_HOME" CLAUDECODE=0 PI_CODING_AGENT=true \
       bash "$REPO_ROOT/scripts/verify-onboarding.sh" 2>&1)"
assert_out 'ok   hooks — pi extension linked' 'on pi the linked extension passes'

new_case harness_adapter_parts
seed_home; seed_memory; seed_lessons
verify_config
mkdir -p "$FAKE_HOME/.claude"
printf '{}\n' > "$FAKE_HOME/.claude/settings.json"
run_verify_cc() {
  OUT="$(WORK_DIR="$WORK" HOME="$FAKE_HOME" CLAUDECODE=1 \
         bash "$REPO_ROOT/scripts/verify-onboarding.sh" 2>&1)"
  RC=$?
}
run_verify_cc
assert_out 'FAIL hooks .*automode-rules' 'missing auto-mode rules are named as install.sh --check names them'
# case-insensitive: a second spelling of the part counts as a second name
if [ "$(printf '%s' "$OUT" | grep -o -i 'automode-rules' | wc -l | tr -d ' ')" = 1 ]; then
  printf 'ok   %s: %s\n' "$CASE" 'the part is named once, in one spelling'
else printf 'FAIL %s: %s\n     out: %s\n' "$CASE" 'the part is named more than once' "$OUT"; FAILED=1; fi
WORK_DIR="$WORK" HOME="$FAKE_HOME" CLAUDECODE=1 \
  bash "$REPO_ROOT/scripts/harness/claude-code/install.sh" >/dev/null 2>&1
run_verify_cc
assert_out 'ok   hooks' 'a fresh install passes'
# the PermissionDenied and StopFailure hooks are adapter hooks too
jq 'del(.hooks.PermissionDenied, .hooks.StopFailure)' "$FAKE_HOME/.claude/settings.json" > "$SANDBOX/settings.json" \
  && mv "$SANDBOX/settings.json" "$FAKE_HOME/.claude/settings.json"
run_verify_cc
assert_out 'FAIL hooks .*log-permission-denied\.sh' 'a missing PermissionDenied hook is named'
assert_out 'FAIL hooks .*log-api-failure\.sh' 'a missing StopFailure hook is named'

new_case missing_work_pointer
seed_home; seed_memory; seed_lessons
verify_config
rm -f "$WORK/AGENTS.md"
run_verify
assert_rc 1 'missing work/AGENTS.md fails'
assert_out 'work-pointer' 'names the harness entry pointer'
assert_out 'Step 3c' 'carries the template location'

new_case missing_memory_section
seed_home; seed_memory; seed_lessons
verify_config
sed -e 's/^## Feedback Log$//' "$WORK/MEMORY.md" > "$WORK/MEMORY.md.tmp" && mv "$WORK/MEMORY.md.tmp" "$WORK/MEMORY.md"
run_verify
assert_rc 1 'missing MEMORY.md section fails'
assert_out "FAIL memory .*Feedback Log" 'names the missing section'
assert_out 'fix:' 'carries a fix instruction'

new_case malformed_reviews_row
seed_home; seed_memory; seed_lessons
verify_config
add_row 8 "deadbeef" "2026-07-01T00:00:00Z" APPROVE done   # short sha
run_verify
assert_rc 1 'short sha fails'
assert_out 'FAIL reviews-rows' 'flags the malformed row'

new_case reviews_artifact_dir
seed_home; seed_memory; seed_lessons
verify_config
mkdir -p "$WORK/reviews/pr-artifacts"
printf '<html>\n' > "$WORK/reviews/pr-artifacts/pr-9.html"
run_verify
assert_rc 0 'the documented artifact dir passes'
assert_not_out 'reviews-naming' 'pr-artifacts/ is not reported as stray'
printf 'x\n' > "$WORK/reviews/notes.md"
run_verify
assert_out 'warn reviews-naming .*notes.md' 'a genuine stray is still flagged'

new_case slack_without_roster
seed_home; seed_memory; seed_lessons
verify_config '- slack_notifications: enabled' '- escalation_owner: alice'
run_verify
assert_rc 1 'slack enabled without roster fails'
assert_out 'FAIL roster' 'flags the missing DEVELOPERS.md'

new_case owner_not_in_roster
seed_home; seed_memory; seed_lessons
verify_config '- slack_notifications: enabled' '- escalation_owner: bob'
{
  printf '| login | slack_id | name | expertise (seed) | observed areas |\n'
  printf '| --- | --- | --- | --- | --- |\n'
  printf '| alice | U0123ABCD | Alice K. | frontend | |\n'
} > "$WORK/DEVELOPERS.md"
run_verify
assert_rc 1 'owner outside the roster fails'
assert_out 'FAIL escalation-owner' 'flags the unresolvable owner'

new_case slack_with_roster
seed_home; seed_memory; seed_lessons
verify_config '- slack_notifications: enabled' '- escalation_owner: alice'
{
  printf '# Developers roster\n\n'
  printf '| login | slack_id | name | expertise (seed) | observed areas |\n'
  printf '| --- | --- | --- | --- | --- |\n'
  printf '| alice | U0123ABCD | Alice K. | frontend | |\n'
} > "$WORK/DEVELOPERS.md"
run_verify
assert_rc 0 'roster + resolvable owner passes'
assert_out 'ok   monitor-owner' 'an unset monitor owner reads as the escalation owner'

new_case monitor_owner_not_in_roster
seed_home; seed_memory; seed_lessons
verify_config '- slack_notifications: enabled' '- escalation_owner: alice' '- monitor_owner: carol'
{
  printf '| login | slack_id | name | expertise (seed) | observed areas |\n'
  printf '| --- | --- | --- | --- | --- |\n'
  printf '| alice | U0123ABCD | Alice K. | frontend | |\n'
} > "$WORK/DEVELOPERS.md"
run_verify
assert_rc 1 'a monitor owner outside the roster fails'
assert_out 'FAIL monitor-owner' 'flags the unresolvable monitor owner'

new_case monitor_owner_in_roster
seed_home; seed_memory; seed_lessons
verify_config '- slack_notifications: enabled' '- escalation_owner: alice' '- monitor_owner: bob'
{
  printf '| login | slack_id | name | expertise (seed) | observed areas |\n'
  printf '| --- | --- | --- | --- | --- |\n'
  printf '| alice | U0123ABCD | Alice K. | frontend | |\n'
  printf '| bob | U0456EFGH | Bob L. | backend | |\n'
} > "$WORK/DEVELOPERS.md"
run_verify
assert_rc 0 'a roster monitor owner passes'
assert_out 'ok   monitor-owner' 'the monitor owner resolves'

new_case bullet_roster
seed_home; seed_memory; seed_lessons
verify_config '- slack_notifications: enabled' '- escalation_owner: bob'
{
  printf '# Developer Roster\n\n## Bob\n\n'
  printf -- '- login: `bob`\n- slack_id: `U0999ZZZZ`\n'
} > "$WORK/DEVELOPERS.md"
run_verify
assert_rc 0 'bullet-format roster passes (mirrors preflight parsing)'
assert_out 'ok   escalation-owner' 'owner resolved from bullet pairs'

new_case inner_work_git
seed_home; seed_memory; seed_lessons
verify_config
mkdir -p "$WORK/.git"
run_verify
assert_rc 1 'work/.git fails'
assert_out 'FAIL work-plain' 'flags the inner .git'

new_case version_drift
seed_home; seed_memory; seed_lessons
verify_config
printf '1.0.0\n' > "$WORK/VERSION"
run_verify
assert_rc 1 'adopted != checked-out fails'
assert_out 'FAIL work-version' 'flags the drift'

new_case invalid_enum
seed_home; seed_memory; seed_lessons
verify_config '- slack_notifications: maybe'
run_verify
assert_rc 1 'invalid enum value fails'
assert_out 'FAIL config-slack_notifications' 'names the key'

new_case invalid_shepherd_scope
seed_home; seed_memory; seed_lessons
verify_config '- shepherd_scope: needs-human'
run_verify
assert_rc 1 'a misspelled shepherd_scope fails'
assert_out 'FAIL config-shepherd_scope' 'names the key'

new_case review_model_leftover
seed_home; seed_memory; seed_lessons
verify_config '- review_model: claude/aws/claude-opus-5-5'
run_verify
assert_out "warn config-keys .*'review_model'" 'a leftover review_model is a key the runtime never reads'

new_case auto_merge_keys_valid
seed_home; seed_memory; seed_lessons
verify_config '- auto_merge: enabled' '- auto_merge_label: automerge' '- auto_merge_max_lines: 50' '- auto_merge_method: rebase'
run_verify
assert_out 'ok +config-auto_merge ' 'the switch is validated'
assert_out 'ok +config-auto_merge_label' 'the consent label is present'
assert_out 'ok +config-auto_merge_method' 'the method is validated'
assert_not_out 'FAIL config-auto_merge' 'valid auto-merge keys pass'

new_case auto_merge_invalid
seed_home; seed_memory; seed_lessons
verify_config '- auto_merge: enable' '- auto_merge_method: fast-forward' '- auto_merge_max_lines: many'
run_verify
assert_rc 1 'misspelled auto-merge values fail'
assert_out 'FAIL config-auto_merge ' 'names the switch'
assert_out 'FAIL config-auto_merge_method' 'names the method'
assert_out 'FAIL config-auto_merge_max_lines' 'names the cap'

new_case approve_after_rounds_values
seed_home; seed_memory; seed_lessons
verify_config '- approve_after_rounds: 3'
run_verify
assert_out 'ok +config-approve_after_rounds' 'a positive round limit is valid'
assert_not_out "warn config-keys .*'approve_after_rounds'" 'the round limit is a known key'

new_case review_gate_values
seed_home; seed_memory; seed_lessons
verify_config '- skip_human_reviewed: enabled' '- rereview_requires_commits: enabled'
run_verify
assert_out 'ok +config-skip_human_reviewed' 'skip_human_reviewed enabled is valid'
assert_out 'ok +config-rereview_requires_commits' 'rereview_requires_commits enabled is valid'

new_case github_verdict_values
seed_home; seed_memory; seed_lessons
verify_config '- github_verdict: disabled'
run_verify
assert_out 'ok +config-github_verdict' 'github_verdict disabled is valid'

new_case github_verdict_with_rounds
seed_home; seed_memory; seed_lessons
verify_config '- github_verdict: disabled' '- approve_after_rounds: 2'
run_verify
assert_out 'warn config-github_verdict .*approve_after_rounds has no effect' 'a round limit under a disabled GitHub verdict warns'

new_case github_verdict_with_auto_merge
seed_home; seed_memory; seed_lessons
verify_config '- github_verdict: disabled' '- auto_merge: enabled' '- auto_merge_label: cg-automerge'
run_verify
assert_out 'warn config-github_verdict .*auto_merge still merges' 'auto-merge under a disabled GitHub verdict warns'

new_case approve_after_rounds_zero
seed_home; seed_memory; seed_lessons
verify_config '- approve_after_rounds: 0'
run_verify
assert_out 'FAIL config-approve_after_rounds' 'a zero round limit fails'

new_case auto_merge_without_label
seed_home; seed_memory; seed_lessons
verify_config '- auto_merge: enabled'
run_verify
assert_rc 1 'auto_merge without its label fails'
assert_out 'FAIL config-auto_merge_label' 'names the missing label key'

new_case agent_fix_keys_valid
seed_home; seed_memory; seed_lessons
verify_config '- agent_fixes: enabled' '- agent_fix_label: cg-fix'
run_verify
assert_out 'ok +config-agent_fixes ' 'the switch is validated'
assert_out 'ok +config-agent_fix_label' 'the fix label is present'
assert_not_out 'FAIL config-agent_fix' 'valid agent-fix keys pass'

new_case agent_fixes_invalid
seed_home; seed_memory; seed_lessons
verify_config '- agent_fixes: enable'
run_verify
assert_rc 1 'a misspelled agent_fixes fails'
assert_out 'FAIL config-agent_fixes ' 'names the switch'

new_case agent_fixes_without_label
seed_home; seed_memory; seed_lessons
verify_config '- agent_fixes: enabled'
run_verify
assert_rc 1 'agent_fixes without its label fails'
assert_out 'FAIL config-agent_fix_label' 'names the missing label key'

new_case cadence_keys_valid
seed_home; seed_memory; seed_lessons
verify_config '- active_hours: 08-21' '- active_days: Mon-Fri' \
  '- review_interval_active: 5' '- review_interval_quiet: 60'
run_verify
assert_rc 0 'a well-formed cadence passes'
assert_out 'ok +config-active_hours' 'the window is reported'

new_case cadence_interval_not_divisor
seed_home; seed_memory; seed_lessons
verify_config '- review_interval_active: 7'
run_verify
assert_rc 1 'an interval that does not divide 60 fails'
assert_out 'FAIL config-review_interval_active' 'names the key'

new_case cadence_days_outside_documented_forms
seed_home; seed_memory; seed_lessons
verify_config '- active_days: Mon-Sat'
run_verify
assert_rc 1 'a day form no doc surface documents fails'
assert_out 'FAIL config-active_days' 'the comma list is the documented way to say it'

new_case cadence_window_wraps_midnight
seed_home; seed_memory; seed_lessons
verify_config '- active_hours: 21-06'
run_verify
assert_rc 1 'a window spanning midnight fails'
assert_out 'FAIL config-active_hours .*midnight' 'says why one cron cannot express it'

new_case unexpected_extras_warn_only
seed_home; seed_memory; seed_lessons
verify_config
printf 'x\n' > "$WORK/UNEXPECTED.txt"
run_verify
assert_rc 0 'unknown extras never block'
assert_out 'warn work-layout .*UNEXPECTED.txt' 'extras are listed as a warning'

new_case review_anomaly_state_known
seed_home; seed_memory; seed_lessons
verify_config '- review_anomaly_factor: 2.5'
printf '{}\n' > "$WORK/REVIEW-USAGE.jsonl"
printf '2026-10-07T10:00:00Z\n' > "$WORK/.review-anomaly-seen"
printf '1\n' > "$WORK/.review-anomaly.lock"
run_verify
assert_out 'ok   work-layout' 'the review anomaly baseline, marker and claim are part of the layout'
assert_out "ok   config-review_anomaly_factor — '2.5'" 'a decimal factor is valid'

new_case health_history_known
seed_home; seed_memory; seed_lessons
verify_config
mkdir -p "$WORK/health"
printf '{}\n' > "$WORK/health/status.json"
run_verify
assert_out 'ok   work-layout' 'the technical history work/health/ is part of the layout'

new_case mention_scan_floor_known
seed_home; seed_memory; seed_lessons
verify_config
printf '2026-10-14T10:00:00Z\n' > "$WORK/.mention-scan-since"
run_verify
assert_out 'ok   work-layout' 'the mention scan floor is part of the layout'

new_case review_anomaly_factor_below_one
seed_home; seed_memory; seed_lessons
verify_config '- review_anomaly_factor: 0.5'
run_verify
assert_rc 1 'a factor between 0 and 1 fails'
assert_out 'FAIL config-review_anomaly_factor .*1 or more' 'and names the valid range'

new_case missing_github_repo
seed_home; seed_memory; seed_lessons
{                                            # no github_repo anywhere
  printf -- '- bot_login: test-bot\n'
  printf -- '- review_marker: cg:review\n'
  printf -- '- definition_repo: acme/code-guardian\n'
} > "$WORK/CONFIG.md"
run_verify
assert_rc 1 'unresolvable target repo fails'
assert_out 'FAIL config-github_repo' 'names the key'
assert_out "fix: add '- github_repo:" 'carries the fix'

new_case bad_work_repo_shape
seed_home; seed_memory; seed_lessons
verify_config '- work_repo: not a repo ref'
run_verify
assert_rc 1 'a malformed backup reference fails'
assert_out 'FAIL config-work_repo-shape' 'names the key'

new_case host_prefixed_refs
seed_home; seed_memory; seed_lessons
base_config '- definition_repo: ghe.example.com/acme/code-guardian' \
            '- github_repo: ghe.example.com/acme/widgets' \
            '' '## Review skills' '' '| skill | source | trigger | section |' '| --- | --- | --- | --- |' \
            '| issue-fit | ghe.example.com/acme/code-guardian | always | Issue fit |'
( cd "$FAKE_HOME" && git remote set-url origin https://ghe.example.com/acme/code-guardian.git )
run_verify
assert_rc 0 'host-prefixed references pass the shape check'
assert_out 'ok   def-origin' 'origin matched against the prefixed reference'
assert_out 'ok   skills-rows' 'a host-prefixed review-skill source passes'

new_case review_skill_triggers
seed_home; seed_memory; seed_lessons
base_config '- definition_repo: acme/code-guardian' \
            '' '## Review skills' '' '| skill | source | trigger | section |' '| --- | --- | --- | --- |' \
            '| issue-fit | acme/code-guardian | issue | Issue Fit |' \
            '| typescript-engineering | harness | .ts,.tsx | TypeScript Review |'
run_verify
assert_rc 0 'the issue trigger and an extension list pass'
assert_out 'ok   skills-trigger' 'known triggers pass the shape check'

new_case review_skill_trigger_unknown
seed_home; seed_memory; seed_lessons
base_config '- definition_repo: acme/code-guardian' \
            '' '## Review skills' '' '| skill | source | trigger | section |' '| --- | --- | --- | --- |' \
            '| issue-fit | acme/code-guardian | issues | Issue Fit |'
run_verify
assert_rc 1 'an unknown trigger fails'
assert_out 'FAIL skills-trigger' 'names the unknown trigger'

new_case bare_ref_under_foreign_default_host
seed_home; seed_memory; seed_lessons
base_config '- definition_repo: github.com/acme/code-guardian' \
            '- github_repo: acme/widgets'
OUT="$(WORK_DIR="$WORK" HOME="$FAKE_HOME" CLAUDECODE=0 GH_HOST=ghe.example.com \
       bash "$REPO_ROOT/scripts/verify-onboarding.sh" 2>&1)"; RC=$?
assert_rc 1 'a bare reference under a non-github.com GH_HOST fails'
assert_out 'FAIL config-github_repo-host' 'names the key'
assert_out 'fix: write the host explicitly' 'carries the fix'

new_case backticked_values
seed_home; seed_memory; seed_lessons
base_config '- definition_repo: `acme/code-guardian`' '- github_repo: `acme/widgets`' \
            '- slack_notifications: `disabled`'
run_verify
assert_rc 0 'markdown-quoted values parse like plain ones'
assert_out 'ok   def-origin' 'quoted definition_repo resolved'

new_case unknown_config_keys
seed_home; seed_memory; seed_lessons
verify_config '- Full name: acme/widgets' '- GitHub username: alice'
run_verify
assert_rc 0 'unknown keys never block on their own'
assert_out "warn config-keys .*'Full name'.*'GitHub username'" 'names every bullet the runtime ignores'

new_case documented_keys_are_known
# docs/config.md is the key list's home: a key documented there but missing
# from KNOWN_KEYS makes verify-onboarding report a valid bullet as one the
# runtime never reads.
OUT="$(comm -23 \
  <(sed -n '/^## Keys/,/^## Reader/p' "$REPO_ROOT/docs/config.md" \
      | grep -oE '\*\*`[a-z_]+`\*\*' | tr -d '*`' | sort -u) \
  <(sed -n 's/^ *KNOWN_KEYS="\(.*\)"$/\1/p' "$REPO_ROOT/scripts/verify-onboarding.sh" \
      | tr ' ' '\n' | sort -u))"
assert_not_out '.' 'every key of docs/config.md is a KNOWN_KEYS entry'

new_case report_surfaces
seed_home; seed_memory; seed_lessons
verify_config '- audit_trend: dam' '- survey_report: off' '- survey_report_findings: enabled' '- benchmark_report: dam'
run_verify
assert_rc 0 'documented surfaces pass'
assert_out "ok   config-audit_trend" 'the trend value is validated'
assert_out "ok   config-survey_report" 'the survey value is validated'
assert_out "ok   config-survey_report_findings" 'the findings opt-in is validated'
assert_out "ok   config-benchmark_report" 'the benchmark value is validated'
assert_not_out 'warn config-keys' 'the keys are never reported unknown'

new_case benchmark_run_keys
seed_home; seed_memory; seed_lessons
verify_config '- benchmark: enabled' '- benchmark_reference_model: acme/model-r' '- benchmark_judge: acme/judge-a, other/judge-b' \
  '- benchmark_max_parallel: 4' '- benchmark_decision_rule: cost_cap:3'
run_verify
assert_rc 0 'the benchmark run keys pass'
assert_out "ok   config-benchmark_max_parallel" 'the queue limit is validated'
assert_out "ok   config-benchmark_decision_rule" 'the decision rule is validated'
assert_not_out 'warn config-keys' 'the run keys are known keys'
verify_config '- benchmark_max_parallel: 0' '- benchmark_decision_rule: fastest'
run_verify
assert_out "FAIL config-benchmark_max_parallel" 'a zero queue limit fails'
assert_out "FAIL config-benchmark_decision_rule" 'an unknown rule fails'

new_case definition_issues_key
seed_home; seed_memory; seed_lessons
verify_config '- definition_issues: enabled'
run_verify
assert_out "ok   config-definition_issues" 'the issue-filing switch is validated'
assert_not_out 'warn config-keys' 'the switch is a known key'

new_case definition_issues_invalid
seed_home; seed_memory; seed_lessons
verify_config '- definition_issues: yes'
run_verify
assert_rc 1 'an unknown switch value fails'
assert_out 'FAIL config-definition_issues' 'names the key'

new_case survey_interval_days_value
seed_home; seed_memory; seed_lessons
verify_config '- survey_interval_days: weekly'
run_verify
assert_rc 1 'a survey interval that is no integer fails'
assert_out 'FAIL config-survey_interval_days' 'names the key'
verify_config '- survey_interval_days: 14'
run_verify
assert_out 'ok   config-survey_interval_days' 'an integer of days passes'

new_case report_surface_legacy_gist
seed_home; seed_memory; seed_lessons
verify_config '- audit_trend: gist,dam'
run_verify
assert_rc 1 'a removed surface fails'
assert_out 'FAIL config-audit_trend' 'names the key'
assert_out 'public | restricted | private | off' 'carries the allowed values'

new_case page_visibility_keys
seed_home; seed_memory; seed_lessons
verify_config '- review_guide: restricted' '- review_guide_viewers: ann@x.com, desk' '- health_dashboard: private' '- agent_manifest: dam'
run_verify
assert_rc 0 'the visibility values, a viewer list and the earlier dam pass'
assert_out "ok   config-review_guide" 'the guide visibility is validated'
assert_out "ok   config-review_guide_viewers" 'the viewer list is validated'
assert_not_out 'warn config-keys' 'the viewer keys are known keys'
verify_config '- review_guide: everyone' '- audit_trend_viewers: ann, desk'
run_verify
assert_out 'FAIL config-review_guide' 'an unknown visibility fails'
assert_out 'FAIL config-audit_trend_viewers' 'a viewer that is no email fails'

new_case artifact_targets_removed
seed_home; seed_memory; seed_lessons
verify_config '- artifact_targets: dam'
run_verify
assert_out "warn config-keys" 'the removed key is reported as never read'

new_case live_green_path
seed_home; seed_memory; seed_lessons
verify_config
{
  printf '\n## Review skills\n\n'
  printf '| skill | source | trigger | section |\n| --- | --- | --- | --- |\n'
  printf '| issue-fit | acme/code-guardian | always | Issue Fit |\n'
  printf '| harness-only | harness | always | Harness |\n'
} >> "$WORK/CONFIG.md"
printf '{"login":"test-bot"}' | fx 'api --hostname github.com user'
fx "api --hostname github.com repos/$TEST_REPO --jq .full_name"                   <<< "$TEST_REPO"
fx "api --hostname github.com repos/$TEST_REPO --jq .permissions.push"            <<< 'true'
fx "api --hostname github.com repos/$TEST_REPO/labels?per_page=100 --paginate --jq .[].name" <<< 'cg-rereview'
fx 'api --hostname github.com repos/acme/code-guardian/contents/.agents/skills/issue-fit --jq if type == "array" then (.[0].name // empty) else (.name // empty) end' <<< 'SKILL.md'
fx 'api --hostname github.com repos/acme/code-guardian/branches/main --jq .name'  <<< 'main'
run_verify_live
assert_rc 0 'a reachable environment passes'
assert_out '^PASS \(structure\+live\)' 'reports the live scope'
assert_out 'ok   live-identity' 'token identity matches bot_login'
assert_out 'ok   live-skills — 1 repo-sourced' 'harness rows are not fetched'
assert_out 'ok   live-preflight' 'preflight returns a valid worklist'

new_case live_work_repo_from_config
seed_home; seed_memory; seed_lessons
verify_config '- work_repo: acme/cg-state'
printf '{"login":"test-bot"}' | fx 'api --hostname github.com user'
fx "api --hostname github.com repos/$TEST_REPO --jq .full_name"                   <<< "$TEST_REPO"
fx "api --hostname github.com repos/$TEST_REPO --jq .permissions.push"            <<< 'true'
fx "api --hostname github.com repos/$TEST_REPO/labels?per_page=100 --paginate --jq .[].name" <<< 'cg-rereview'
fx 'api --hostname github.com repos/acme/code-guardian/branches/main --jq .name'  <<< 'main'
fx 'api --hostname github.com repos/acme/cg-state --jq .full_name'                <<< 'acme/cg-state'
fx 'api --hostname github.com repos/acme/cg-state --jq .permissions.push'         <<< 'true'
run_verify_live
assert_rc 0 'a writable backup repo passes'
assert_out 'ok   live-work-repo — work backup repo writable' 'the repo comes from the config key'

new_case live_wrong_identity_and_missing_label
seed_home; seed_memory; seed_lessons
verify_config
printf '{"login":"someone-else"}' | fx 'api --hostname github.com user'
fx "api --hostname github.com repos/$TEST_REPO --jq .full_name"        <<< "$TEST_REPO"
fx "api --hostname github.com repos/$TEST_REPO --jq .permissions.push" <<< 'true'
fx 'api --hostname github.com repos/acme/code-guardian/branches/main --jq .name' <<< 'main'
run_verify_live
assert_rc 1 'a mismatched token fails'
assert_out "FAIL live-identity .*'someone-else'" 'names the authenticated login'
assert_out 'FAIL live-rereview-label .*cg-rereview' 'flags the missing re-review label'
assert_out 'gh label create' 'carries the create command'

new_case live_app_token
seed_home; seed_memory; seed_lessons
verify_config '- work_repo: acme/cg-state'
printf '{"data":{"viewer":{"login":"acme-app[bot]"}}}' | fx 'api --hostname github.com graphql -f query={viewer{login}}'
fx "api --hostname github.com repos/$TEST_REPO --jq .full_name"                   <<< "$TEST_REPO"
fx "api --hostname github.com repos/$TEST_REPO/labels?per_page=100 --paginate --jq .[].name" <<< 'cg-rereview'
fx 'api --hostname github.com repos/acme/code-guardian/branches/main --jq .name'  <<< 'main'
fx 'api --hostname github.com repos/acme/cg-state --jq .full_name'                <<< 'acme/cg-state'
run_verify_live
assert_out "ok   live-auth — authenticated on github.com as 'acme-app\[bot\]'" 'an App token reads its login through GraphQL'
assert_out "ok   live-identity — a GitHub App token posts as 'acme-app\[bot\]'; people use bot_login 'test-bot'" 'an App token beside a user bot_login'
assert_out 'ok   live-target-write — a GitHub App token' 'no push warning from a missing permissions field'
assert_out 'ok   live-work-repo — work backup repo readable' 'the backup push is left to the access check'

new_case live_identity_without_bot_login
seed_home; seed_memory; seed_lessons
{
  printf -- '- review_marker: cg:review\n'
  printf -- '- definition_repo: acme/code-guardian\n'
  printf -- '- github_repo: %s\n' "$TEST_REPO"
} > "$WORK/CONFIG.md"
printf '{"login":"someone"}' | fx 'api --hostname github.com user'
run_verify_live
assert_rc 1 'the required-key check owns the missing bot_login'
assert_out 'FAIL config-bot_login' 'names the missing key once'
assert_not_out 'ok   live-identity' 'no identity is confirmed without the key'

finish
