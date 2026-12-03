#!/usr/bin/env bash
# Audit stats: findings-effectiveness counters (this week's re-review Fixed vs
# Still-present bullets) + shepherd gating without Slack.
. "$(dirname "$0")/helpers.sh"

# --- findings acceptance counters ---------------------------------------------
new_case audit_findings
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
cat > "$WORK/reviews/pr-1.md" <<EOF
# PR #1: open PR

## Review at aaaaaaa — $(iso_ago 432000) — COMMENT

### Summary
first pass

## Review at bbbbbbb — $(iso_ago 172800) — COMMENT

### Changes since last review
- ✅ **Fixed:** null check added (\`src/a.ts:10\`)
- ✅ **Fixed:** race closed (\`src/b.ts:20\`)
- 🔁 **Still present:** unbounded retry (\`src/c.ts:30\`)
EOF
cat > "$WORK/reviews/pr-2.md" <<EOF
# PR #2: ancient PR

## Review at ccccccc — $(iso_ago 1814400) — COMMENT

### Changes since last review
- ✅ **Fixed:** out of the 7-day window (\`src/d.ts:1\`)
EOF
run_preflight audit
assert_jq '.mode == "audit" and .nothing_to_do == false' 'audit emits work'
assert_jq '.stats.findings.fixed == 2 and .stats.findings.still_present == 1' 'only in-window bullets counted'
assert_jq '.stats.reviews.total == 2 and .stats.reviews.re_review == 1' 'review counts sane'

# --- findings acceptance split by severity ------------------------------------
# the same fixed/still counts, keyed by the severity the findings-json line
# carries; a review section without that line stays outside the split
new_case audit_findings_severity
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
cat > "$WORK/reviews/pr-1.md" <<EOF
# PR #1: open PR

## Review at aaaaaaa — $(iso_ago 172800) — COMMENT

### Changes since last review
- ✅ **Fixed:** null check added (\`src/a.ts:10\`)
- 🔁 **Still present:** unbounded retry (\`src/c.ts:30\`)

<!-- findings-json: [{"status":"fixed","severity":"critical","file":"src/a.ts","line":10},{"status":"still","severity":"warning","file":"src/c.ts","line":30}] -->

## Review at bbbbbbb — $(iso_ago 1814400) — COMMENT

<!-- findings-json: [{"status":"still","severity":"critical","file":"src/z.ts","line":1}] -->
EOF
run_preflight audit
assert_jq '.stats.findings.json_reviews == 1' 'only in-window findings-json sections counted'
assert_jq '.stats.findings.by_severity == {critical: {fixed: 1, still: 0}, warning: {fixed: 0, still: 1}}' \
  'fixed/still split per severity'
assert_jq '.stats.findings.fixed == 1 and .stats.findings.still_present == 1' 'bullet counters unchanged'

new_case audit_findings_no_json
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
cat > "$WORK/reviews/pr-1.md" <<EOF
# PR #1: open PR

## Review at aaaaaaa — $(iso_ago 172800) — COMMENT

### Changes since last review
- ✅ **Fixed:** legacy history, no findings-json (\`src/a.ts:10\`)
EOF
run_preflight audit
assert_jq '.stats.findings.json_reviews == 0 and .stats.findings.by_severity == {}' \
  'history without findings-json reports an empty split, not an error'

new_case audit_findings_json_malformed
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
cat > "$WORK/reviews/pr-1.md" <<EOF
# PR #1: open PR

## Review at aaaaaaa — $(iso_ago 172800) — COMMENT

<!-- findings-json: [{"status":"fixed","severity":"critical"} -->

## Review at bbbbbbb — $(iso_ago 86400) — COMMENT

<!-- findings-json: [{"status":"fixed","severity":"warning"}] -->
EOF
run_preflight audit
assert_jq '.stats.findings.by_severity == {warning: {fixed: 1, still: 0}}' \
  'a truncated findings-json line is skipped, the week is still measured'

# --- the ledger carries the week past a prune ---------------------------------
# The bug this replaced: the week was counted from work/reviews/pr-*.md, and
# pruning deletes that file when the PR merges — so a busy week reported only
# the reviews of the PRs that were still open on audit day.
new_case audit_ledger_after_prune
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
ldg() { # <pr> <ts> <kind> <verdict> <findings-json> [<fixed> <still>]
  jq -nc --argjson pr "$1" --arg ts "$2" --arg k "$3" --arg v "$4" --argjson f "$5" \
    --argjson fx "${6:-0}" --argjson sp "${7:-0}" \
    '{src:"ledger", pr:$pr, ts:$ts, sha:"abc1234", kind:$k, verdict:$v,
      bullets:{fixed:$fx, still:$sp}, findings:$f}' >> "$WORK/REVIEW-LEDGER.jsonl"
}
# PR 7 merged and was pruned: no history file left, only its ledger rows
ldg 7 "$(iso_ago 172800)" first    REQUEST_CHANGES '[{"status":"new","severity":"critical"}]'
ldg 7 "$(iso_ago 86400)"  re-review APPROVE '[{"status":"fixed","severity":"critical"}]' 1 0
# PR 8 merged the same week, one review
ldg 8 "$(iso_ago 90000)"  first    COMMENT '[{"status":"new","severity":"warning"}]'
# outside the 7-day window
ldg 9 "$(iso_ago 1814400)" first   APPROVE '[]'
run_preflight audit
assert_jq '.stats.reviews.total == 3 and .stats.reviews.prs == 2' 'pruned PRs keep their reviews in the count'
assert_jq '.stats.reviews.first == 2 and .stats.reviews.re_review == 1' 'the ledger carries the reviewed kind'
assert_jq '.stats.reviews | .approve == 1 and .comment == 1 and .request_changes == 1' 'verdict split from the ledger'
assert_jq '.stats.findings.new == 2 and .stats.findings.new_by_severity == {critical: 1, warning: 1}' 'raised findings from the ledger'
assert_jq '.stats.findings.fixed == 1 and .stats.findings.by_severity == {critical: {fixed: 1, still: 0}}' 'acceptance from the ledger'

# --- a review in both places is counted once ----------------------------------
new_case audit_ledger_dedup
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
TS_DUP="$(iso_ago 86400)"
cat > "$WORK/reviews/pr-1.md" <<EOF
# PR #1: open PR

## Review at aaaaaaa — $TS_DUP — COMMENT

<!-- findings-json: [{"status":"new","severity":"warning"}] -->
EOF
jq -nc --arg ts "$TS_DUP" '{src:"ledger", pr:1, ts:$ts, sha:"aaaaaaa", kind:"re-review",
  verdict:"COMMENT", bullets:{fixed:0, still:0},
  findings:[{status:"new", severity:"warning"}]}' > "$WORK/REVIEW-LEDGER.jsonl"
run_preflight audit
assert_jq '.stats.reviews.total == 1 and .stats.findings.new == 1' 'the same review in both sources counts once'
assert_jq '.stats.reviews.re_review == 1' 'the ledger row wins over the file position'

# --- the two sources of the same week must stay comparable --------------------
new_case audit_ledger_gap
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
evg() { # <run> <pr> <msg> <secs-ago>
  jq -nc --arg r "$1" --arg m "PR #$2 abc1234 $3" --arg t "$(iso_ago "$4")" \
    '{ts:$t, run:$r, job:"review", level:"info", event:"review_step", msg:$m}' \
    >> "$WORK/logs/events-$(date -u +%Y-%m-%d).jsonl"
}
i=1
while [ "$i" -le 12 ]; do
  evg "r$i" "$((100+i))" locked 7800
  evg "r$i" "$((100+i))" done   7200
  i=$((i+1))
done
run_preflight audit
assert_jq '.stats.reviews.total == 0 and .stats.reviews.duration.n == 12' 'the log measured 12 runs the ledger has no row for'
assert_jq '[.checks[] | select(.id == "review_ledger")] | length == 1 and .[0].status == "warn"' 'the gap between the two sources warns'

# --- review wall-clock (locked -> done) ---------------------------------------
# time-to-first-review = queue wait + this; the median separates the two
new_case audit_review_duration
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
evd() { # <run> <msg> <secs-ago>
  jq -nc --arg r "$1" --arg m "$2" --arg t "$(iso_ago "$3")" \
    '{ts:$t, run:$r, job:"review", level:"info", event:"review_step", msg:$m}' \
    >> "$WORK/logs/events-$(date -u +%Y-%m-%d).jsonl"
}
evd r1 "PR #10 abc1234 locked" 7800     # 10 min to done
evd r1 "PR #10 abc1234 done"   7200
evd r2 "PR #11 def5678 locked" 7800     # 20 min to done
evd r2 "PR #11 def5678 done"   6600
evd r3 "PR #12 aaa1111 locked" 7800     # never terminal — no duration
evd r4 "sweeping stale clones" 7800     # outside the documented msg shape
run_preflight audit
assert_jq '.stats.reviews.duration.n == 2' 'only locked-and-done pairs measured'
assert_jq '.stats.reviews.duration.median_min == 15' 'median of 10 and 20 minutes'

new_case audit_review_duration_empty
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
run_preflight audit
assert_jq '.stats.reviews.duration == {n: 0, median_min: null}' 'no reviews → unmeasured, not zero'
assert_jq '.stats.reviews.phases | to_entries | all(.value == {n: 0, median_min: null})' 'no reviews → every phase unmeasured too'

# --- millisecond timestamps still parse ----------------------------------------
# log.sh writes `%3N` where date supports it (the pod), so a stat that hands
# `.ts` to fromdateiso8601 raw throws and returns nothing at all.
new_case audit_duration_millis
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
evm() { # <run> <msg> <secs-ago> — a millisecond-precision ts
  jq -nc --arg r "$1" --arg m "$2" --arg t "$(iso_ago "$3" | sed 's/Z$/.123Z/')" \
    '{ts:$t, run:$r, job:"review", level:"info", event:"review_step", msg:$m}' \
    >> "$WORK/logs/events-$(date -u +%Y-%m-%d).jsonl"
}
evm r1 "PR #10 abc1234 locked" 7800
evm r1 "PR #10 abc1234 done"   7200
run_preflight audit
assert_jq '.stats.reviews.duration == {n: 1, median_min: 10}' 'a millisecond timestamp is measured, not dropped'

# --- review time per phase (stats.reviews.phases) ------------------------------
new_case audit_review_phases
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
evp() { # <run> <msg> <secs-ago>
  jq -nc --arg r "$1" --arg m "$2" --arg t "$(iso_ago "$3")" \
    '{ts:$t, run:$r, job:"review", level:"info", event:"review_step", msg:$m}' \
    >> "$WORK/logs/events-$(date -u +%Y-%m-%d).jsonl"
}
# a re-review: prepare 1, diff 3, skills 20, delta 15, compose 10, post 2
evp r1 "PR #10 abc1234 locked"                          7800
evp r1 "PR #10 abc1234 cloned"                          7740
evp r1 "PR #10 abc1234 fanned out (n=2)"                7560
evp r1 "PR #10 abc1234 locked (refresh, fanned out (n=2))" 7560
evp r1 "PR #10 abc1234 verified"                        6360
evp r1 "PR #10 abc1234 delta settled (still=2, new=1, fixed=0, ambiguous=1)" 5460
evp r1 "PR #10 abc1234 composed"                        4860
evp r1 "PR #10 abc1234 posted COMMENT"                  4740
evp r1 "PR #10 abc1234 done"                            4740
# a first review: no delta, compose measured from `verified`
evp r2 "PR #11 def5678 locked"           3600
evp r2 "PR #11 def5678 cloned"           3540
evp r2 "PR #11 def5678 fanned out (n=2)" 3480
evp r2 "PR #11 def5678 verified"         2880
evp r2 "PR #11 def5678 composed"         2760
evp r2 "PR #11 def5678 posted APPROVE"   2700
evp r2 "PR #11 def5678 done"             2700
run_preflight audit
assert_jq '.stats.reviews.phases.skills == {n: 2, median_min: 15}' 'the skill phase is bounded by fanned out → verified'
assert_jq '.stats.reviews.phases.delta == {n: 1, median_min: 15}' 'only the re-review has a delta round'
assert_jq '.stats.reviews.phases.compose == {n: 2, median_min: 6}' 'compose falls back to verified where no delta ran'
assert_jq '.stats.reviews.phases.post == {n: 2, median_min: 1}' 'the post is bounded by composed → posted'
assert_jq '.stats.reviews.phases.prepare.n == 2 and .stats.reviews.phases.diff_review.n == 2' 'prepare and the diff review are measured per run'
assert_jq '.stats.reviews.duration == {n: 2, median_min: 33}' 'the total is still locked → done, median of 51 and 15'

# --- shepherd activity: PRs nudged, from the ledger ---------------------------
# SHEPHERD.log's "N nudges due" lines re-count a PR every sweep it stays due;
# the ledger's last_nudge_at is one row per PR actually nudged
new_case audit_nudges_from_ledger
base_config '- slack_notifications: enabled'
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
{
  printf '| PR | eligible_since | reviewers | review_state | nudges | last_nudge_at | level | status |\n'
  printf '|----|----|----|----|----|----|----|----|\n'
  printf '| 22 | %s | bob | awaiting_review | 1 | %s | 2 | watching |\n' "$(iso_ago 500000)" "$(iso_ago 90000)"
  printf '| 23 | %s | bob | awaiting_review | 3 | %s | 4 | held |\n'     "$(iso_ago 900000)" "$(iso_ago 1814400)"
  printf '| 24 | %s | bob | awaiting_review | 0 | - | 1 | watching |\n'  "$(iso_ago 100000)"
} > "$WORK/SHEPHERD.md"
for i in 1 2 3; do
  printf '%s shepherd sweep: 4 open PRs, 3 nudges due\n' "$(iso_ago $((i * 3600)))" >> "$WORK/SHEPHERD.log"
done
run_preflight audit
assert_jq '.stats.nudges == {prs_nudged: 1, prs: ["22"]}' \
  'one PR nudged in the window, not the 9 the sweep log claims'
assert_jq '.stats | has("nudges_claimed") == false' 'the overcounting field is gone'

# --- nudges from the PR facts: a pruned PR still counts ------------------------
new_case audit_nudges_from_facts
base_config '- slack_notifications: enabled'
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
{
  printf '| PR | eligible_since | reviewers | review_state | nudges | last_nudge_at | level | status |\n'
  printf '|----|----|----|----|----|----|----|----|\n'
  printf '| 22 | %s | bob | awaiting_review | 1 | %s | 2 | watching |\n' "$(iso_ago 500000)" "$(iso_ago 90000)"
} > "$WORK/SHEPHERD.md"
{
  jq -nc --arg t "$(iso_ago 90000)" '{pr:22, kind:"nudged", ts:$t, level:2}'
  jq -nc --arg t "$(iso_ago 200000)" '{pr:31, kind:"nudged", ts:$t, level:1}'
  jq -nc --arg t "$(iso_ago 100000)" '{pr:31, kind:"nudged", ts:$t, level:2}'
  jq -nc --arg t "$(iso_ago 1814400)" '{pr:40, kind:"nudged", ts:$t, level:1}'
  printf 'not json\n'
} > "$WORK/PR-EVENTS.jsonl"
run_preflight audit
assert_jq '.stats.nudges == {prs_nudged: 2, prs: ["22", "31"]}' \
  'facts and ledger rows union per PR; a pruned PR counts, an old fact does not'

# --- memory budget names the biggest sections ---------------------------------
new_case audit_memory_sections
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
{
  printf '# Memory\n\n## Custom Rules\n'
  for i in $(seq 1 200); do printf -- '- rule %s\n' "$i"; done
  printf '\n## Observed Insights\n'
  for i in $(seq 1 5); do printf -- '- insight %s\n' "$i"; done
} > "$WORK/MEMORY.md"
run_preflight audit
assert_jq '.checks[] | select(.id == "memory_budget") | .status == "fail" and (.detail | test("biggest sections: Custom Rules 20[0-9]"))' \
  'the over-budget check names where the lines are'

# a rule whose wording never moved to its topic file keeps the budget over,
# whatever the line count (docs/preferences.md → Entry form)
new_case audit_memory_long_line
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
# 120 chars is the bound itself and stays allowed; 121 is past it
{
  printf '# Memory\n\n## Custom Rules\n'
  printf -- '- [2026-07-24 from user] Skip JSDoc findings → memory/style.md\n'
  printf -- '- %s\n' "$(printf 'x%.0s' $(seq 1 118))"
  printf -- '- %s\n' "$(printf 'y%.0s' $(seq 1 119))"
} > "$WORK/MEMORY.md"
run_preflight audit
assert_jq '.checks[] | select(.id == "memory_budget") | .status == "warn" and (.detail | contains("1 past 120 chars"))' \
  'an undistilled line puts the budget over on its own, the 120-char line does not'

new_case audit_memory_within_bounds
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
printf '# Memory\n\n## Custom Rules\n- one rule\n' > "$WORK/MEMORY.md"
run_preflight audit
assert_jq '.checks[] | select(.id == "memory_budget") | .status == "ok" and (.detail | contains("0 past 120 chars"))' \
  'short lines keep the budget green'
assert_jq '.checks[] | select(.id == "memory_budget") | .detail | contains("biggest sections") | not' \
  'a file within bounds is not scanned per section'

# escaped defect classes have their own bound (docs/escapes.md → Bounds)
new_case audit_memory_escape_classes
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
{
  printf '# Memory\n\n## Escaped Defect Classes\n'
  for i in $(seq 1 21); do printf -- '- [escape 2026-11-06, PR #%s, seen 1×] class %s\n' "$i" "$i"; done
  printf '\n## Feedback Log\n- one\n'
} > "$WORK/MEMORY.md"
run_preflight audit
assert_jq '.checks[] | select(.id == "memory_budget") | .status == "warn" and (.detail | contains("escape classes 21/20"))' \
  'a 21st escape class puts the budget over'
run_preflight memory
assert_jq '.escapes == 21 and .escapes_limit == 20' 'the memory mode measures the section'

# the distilled layer is bounded file by file; the archive is never measured
# (docs/preferences.md → Two layers)
new_case audit_memory_two_layers
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
printf '# Memory\n\n## Custom Rules\n- one rule\n' > "$WORK/MEMORY.md"
mkdir -p "$WORK/memory/archive"
{ printf -- '---\nscope:\n  - src/a/**\n---\n'; for i in $(seq 1 40); do printf -- '- rule %s\n' "$i"; done; } > "$WORK/memory/short.md"
for i in $(seq 1 5000); do printf 'archived detail line %s\n' "$i"; done > "$WORK/memory/archive/short.md"
run_preflight audit
assert_jq '.checks[] | select(.id == "memory_budget") | .status == "ok"' \
  'a 40-line area file is inside the bound, and a 5000-line archive is never counted'
{ printf -- '---\nscope:\n  - src/b/**\n---\n'; for i in $(seq 1 41); do printf -- '- rule %s\n' "$i"; done; } > "$WORK/memory/long.md"
printf '# a reference file\n- no scope\n' > "$WORK/memory/notes.md"
printf -- '---\npaths: [src/c/**]\n---\n- one rule\n' > "$WORK/memory/aliased.md"
run_preflight audit
assert_jq '.checks[] | select(.id == "memory_budget") | .status == "warn" and (.detail | contains("1 over 40 lines or 120 chars (long)") and contains("1 without scope, archive them (notes)"))' \
  'an area file past 40 lines and a file without scope put the budget over'
assert_jq '.checks[] | select(.id == "memory_budget") | .detail | contains("aliased") | not' \
  'a file scoped by `paths:` is loaded by reviews, so it is no unscoped file'
# the pod has no awk: the budget is measured with sed/grep alone
mkdir -p "$SANDBOX/noawk"; printf '#!/bin/sh\nexit 127\n' > "$SANDBOX/noawk/awk"; chmod +x "$SANDBOX/noawk/awk"
OUT="$(GH_HOST="" WORK_DIR="$WORK" HOME="$FAKE_HOME" PATH="$SANDBOX/noawk:$T_DIR/bin:$PATH" \
       bash "$REPO_ROOT/scripts/preflight.sh" memory)"
assert_jq '.area_over == ["long"] and .area_unscoped == ["notes"] and .area_max_lines == 41 and .over_budget' \
  'memory mode prints the budget alone, measured without awk'
for i in $(seq 1 70); do printf -- '- rule %s\n' "$i"; done >> "$WORK/memory/long.md"
run_preflight audit
assert_jq '.checks[] | select(.id == "memory_budget") | .status == "fail"' 'an area file at 1.5x the bound is a fail'
rm -f "$WORK/memory/long.md" "$WORK/memory/notes.md" "$WORK/memory/aliased.md"
{ printf '# Operational Lessons\n\n## 1. Traps\n'; for i in $(seq 1 120); do printf -- '- lesson %s\n' "$i"; done; } > "$WORK/LESSONS.md"
run_preflight audit
assert_jq '.checks[] | select(.id == "memory_budget") | .status == "warn" and (.detail | contains("LESSONS.md 1/10 sections, 123/100 lines"))' \
  'LESSONS.md is bounded by lines, not only by sections'

# --- definition-repo open-issue backlog check ----------------------------------
new_case audit_issue_backlog
base_config '- definition_repo: acme/guardian'
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
fx 'api --hostname github.com repos/acme/guardian/issues?state=open&per_page=100' <<'EOF'
[
 {"number": 31, "title": "[channel request] Heads-up on CRD bumps"},
 {"number": 90, "title": "a PR, not an issue", "pull_request": {"url": "x"}}
]
EOF
run_preflight audit
assert_jq '[.checks[] | select(.id == "definition_issues")] | length == 1' 'backlog check present'
assert_jq '.checks[] | select(.id == "definition_issues") | .status == "warn" and (.detail | contains("1 open issue") and contains("#31"))' 'counts issues only (PRs filtered), lists them'

# --- harness_adapter on pi: the extension link -------------------------------
new_case audit_pi_adapter
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$FAKE_HOME/.pi/agent"
CLAUDECODE="" PI_CODING_AGENT=true run_preflight audit
assert_jq '.checks[] | select(.id == "harness_adapter") | .status == "warn" and (.detail | contains("pi-extension"))' 'on pi an unlinked extension warns'
HOME="$FAKE_HOME" bash "$REPO_ROOT/scripts/harness/pi/install.sh" >/dev/null 2>&1
CLAUDECODE="" PI_CODING_AGENT=true run_preflight audit
assert_jq '.checks[] | select(.id == "harness_adapter") | .status == "ok" and (.detail | startswith("pi extension linked"))' 'on pi the linked extension is ok'

# --- harness_adapter: every hook must be registered ---------------------------
# settings.json listing only some adapter hooks is a warn naming the missing
# ones (an upgraded instance that never re-ran install.sh).
write_settings() { mkdir -p "$FAKE_HOME/.claude"; cat > "$FAKE_HOME/.claude/settings.json"; }

new_case audit_hooks_partial
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
write_settings <<'EOF'
{"hooks":{"PostToolUseFailure":[{"hooks":[{"command":"/home/agent/scripts/harness/claude-code/log-tool-event.sh"}]}],
          "SessionEnd":[{"hooks":[{"command":"/home/agent/scripts/harness/claude-code/log-session-tokens.sh"}]}]}}
EOF
CLAUDECODE=1 run_preflight audit
assert_jq '.checks[] | select(.id == "harness_adapter") | .status == "warn" and (.detail | contains("enforce-review-completion.sh"))' 'missing Stop hook warns by name'

new_case audit_hooks_complete
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
write_settings <<'EOF'
{"hooks":{"PostToolUseFailure":[{"hooks":[{"command":"/home/agent/scripts/harness/claude-code/log-tool-event.sh"}]}],
          "PostToolUse":[{"hooks":[{"command":"/home/agent/scripts/harness/claude-code/log-review-step.sh"}]}],
          "SessionEnd":[{"hooks":[{"command":"/home/agent/scripts/harness/claude-code/log-session-tokens.sh"}]}],
          "Stop":[{"hooks":[{"command":"/home/agent/scripts/harness/claude-code/enforce-review-completion.sh"}]}],
          "PreToolUse":[{"matcher":"Bash","hooks":[{"command":"/home/agent/scripts/harness/claude-code/guard-definition-issue.sh"}]}]},
 "autoMode":{"environment":["$defaults","[code-guardian] This is an unattended code review agent."]}}
EOF
CLAUDECODE=1 run_preflight audit
assert_jq '.checks[] | select(.id == "harness_adapter") | .status == "warn" and (.detail | contains("tool-deny") and contains("skill-agent"))' 'hooks without the deny list and the review-skill agent warn by part'
# install.sh writes every part: the hooks, the current auto-mode rules, the
# deny list and the review-skill agent
ADAPTER="$REPO_ROOT/scripts/harness/claude-code"
install_adapter() { HOME="$FAKE_HOME" WORK_DIR="$WORK" CLAUDECODE=1 bash "$ADAPTER/install.sh" >/dev/null 2>&1; }
install_adapter
CLAUDECODE=1 run_preflight audit
assert_jq '.checks[] | select(.id == "harness_adapter") | .status == "ok"' 'all hooks, auto-mode rules, deny list and agent installed → ok'
echo "stale" >> "$FAKE_HOME/.claude/agents/review-skill.md"
CLAUDECODE=1 run_preflight audit
assert_jq '.checks[] | select(.id == "harness_adapter") | .status == "warn" and (.detail | contains("skill-agent")) and (.detail | contains("tool-deny") | not)' 'a stale agent file warns alone'
cp "$ADAPTER/agents/review-skill.md" "$FAKE_HOME/.claude/agents/"

# the hooks alone, without the [code-guardian] auto-mode rules: install.sh not re-run
HOOKS_ONLY="$(jq 'del(.autoMode)' "$FAKE_HOME/.claude/settings.json")"
printf '%s\n' "$HOOKS_ONLY" | write_settings
CLAUDECODE=1 run_preflight audit
assert_jq '.checks[] | select(.id == "harness_adapter") | .status == "warn" and (.detail | contains("automode-rules"))' 'missing auto-mode rules warn'

# rules written before definition_repo was configured lack the tracking-issue rule
new_case audit_hooks_stale_automode
base_config '- definition_repo: acme/guardian'
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$FAKE_HOME/.claude/agents" && cp "$ADAPTER/agents/review-skill.md" "$FAKE_HOME/.claude/agents/"
printf '%s\n' "$HOOKS_ONLY" | jq '.autoMode.allow = ["$defaults", "[code-guardian] Uploading a file under work/audit/."]' | write_settings
CLAUDECODE=1 run_preflight audit
assert_jq '.checks[] | select(.id == "harness_adapter") | .status == "warn" and (.detail | contains("automode-rules"))' 'rules without the definition repo warn'
install_adapter
CLAUDECODE=1 run_preflight audit
assert_jq '.checks[] | select(.id == "harness_adapter") | .status == "ok"' 'rules naming the definition repo → ok'

new_case audit_hooks_missing_step_logger
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
write_settings <<'EOF'
{"hooks":{"PostToolUseFailure":[{"hooks":[{"command":"/home/agent/scripts/harness/claude-code/log-tool-event.sh"}]}],
          "SessionEnd":[{"hooks":[{"command":"/home/agent/scripts/harness/claude-code/log-session-tokens.sh"}]}],
          "Stop":[{"hooks":[{"command":"/home/agent/scripts/harness/claude-code/enforce-review-completion.sh"}]}]}}
EOF
CLAUDECODE=1 run_preflight audit
assert_jq '.checks[] | select(.id == "harness_adapter") | .status == "warn" and (.detail | contains("log-review-step.sh"))' 'missing step-logger hook warns by name'


# --- wasted-review metric (stats.stalls) --------------------------------------
# a run that locked a PR and never reached a terminal step threw its work away;
# classified by cause, and runs still in flight must NOT be counted.
ev() { # <run> <event> <msg> [ts]
  jq -nc --arg r "$1" --arg e "$2" --arg m "$3" --arg t "${4:-$(iso_ago 7200)}" \
    '{ts:$t, run:$r, job:"review", level:"info", event:$e, msg:$m}' \
    >> "$WORK/logs/events-$(date -u +%Y-%m-%d).jsonl"
}

new_case audit_stalls_metric
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
# r1: locked, then done -> completed, not wasted
ev r1 review_step "PR #10 abc1234 locked"
ev r1 review_step "PR #10 abc1234 done"
ev r1 tokens "input=1 output=1000 cache_read=1 cache_creation=1 msgs=5"
# r2: locked, SessionEnd fired, never terminal -> terminated
ev r2 review_step "PR #11 def5678 locked"
ev r2 review_step "PR #11 def5678 skill:doc-drift done"
ev r2 tokens "input=1 output=5000 cache_read=1 cache_creation=1 msgs=9"
# r3: locked, no tokens event at all -> hard_kill
ev r3 review_step "PR #12 aaa1111 locked"
# r4: explicit abort -> terminal, counts as a clean abort not a stall
ev r4 review_step "PR #13 bbb2222 locked"
ev r4 review_step "PR #13 bbb2222 aborted HEAD-moved"
ev r4 tokens "input=1 output=2000 cache_read=1 cache_creation=1 msgs=6"
# r5: locked seconds ago and still working -> excluded (live, not a stall)
ev r5 review_step "PR #14 ccc3333 locked" "$(iso_ago 60)"
run_preflight audit
assert_jq '.stats.stalls.total == 4' 'live run excluded from the locked-run total'
assert_jq '.stats.stalls.stalled == 2' 'only the two dead unfinished runs count'
assert_jq '.stats.stalls.by_cause.terminated == 1 and .stats.stalls.by_cause.hard_kill == 1' \
  'causes split by whether SessionEnd fired'
assert_jq '.stats.stalls.aborted_clean == 1' 'an explicit abort is a clean outcome, not a stall'
assert_jq '.stats.stalls.wasted_output_tokens == 5000' 'wasted tokens sum only the stalled runs'
assert_jq '.stats.stalls.redone_prs == ["11","12"]' 'redone PRs are the stalled ones only'
assert_jq '.stats.stalls.per_day | length >= 1' 'per-day trend present'

# --- all-green audit: no stalls at all ----------------------------------------
new_case audit_stalls_none
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
ev r1 review_step "PR #10 abc1234 locked"
ev r1 review_step "PR #10 abc1234 done"
ev r1 tokens "input=1 output=1000 cache_read=1 cache_creation=1 msgs=5"
run_preflight audit
assert_jq '.stats.stalls.stalled == 0' 'a clean week reports zero stalls'
assert_jq '.stats.stalls.wasted_output_tokens == 0' 'nothing wasted'

# --- a session under its gate's run id: the gate's own pod_boot is no restart --
# the gate pass logs the restart before the session starts, and on a harness
# without a session id the session logs under the gate's id (CG_RUN_ID)
new_case audit_stalls_own_boot
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
ev review-20261014T100000Z-41 pod_boot "pod restarted since last run" "$(iso_ago 7300)"
ev review-20261014T100000Z-41 review_step "PR #15 abc1234 locked"
ev g2 review_step "PR #16 def5678 locked" "$(iso_ago 4000)"
ev other pod_boot "pod restarted since last run" "$(iso_ago 3800)"
ev g2 review_step "PR #16 def5678 skill:doc-drift done" "$(iso_ago 3600)"
CLAUDECODE="" run_preflight audit
assert_jq '.stats.stalls.by_cause == {unclassified: 1, pod_restart: 1}' \
  'a restart its own gate logged is no restart of the run; one another run logged inside the window is'

# --- weekly token totals: one count per run (stats.tokens) -------------------
# the tokens event carries cumulative totals and a resumed session ends twice:
# a run counts its last event alone, an event with no run id counts on its own;
# the events count on any harness, an adapter or not
new_case audit_tokens_per_run
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
ev t1 review_step "PR #10 abc1234 locked" "$(iso_ago 7300)"
ev t1 tokens "input=1 output=100 cache_read=1000 cache_creation=10 msgs=5 model=claude-opus-5-5" "$(iso_ago 7200)"
ev t1 tokens "input=2 output=300 cache_read=3000 cache_creation=30 msgs=9 model=claude-opus-5-5" "$(iso_ago 3600)"
ev t2 tokens "input=4 output=50 cache_read=500 cache_creation=5 msgs=2 model=claude-sonnet-5-5"
jq -nc --arg t "$(iso_ago 600)" '{ts:$t, level:"info", event:"tokens", msg:"input=8 output=7 cache_read=6 cache_creation=5 msgs=1"}' \
  >> "$WORK/logs/events-$(date -u +%Y-%m-%d).jsonl"
CLAUDECODE="" run_preflight audit
assert_jq '.stats.tokens | .runs == 3 and .input == 14 and .output == 357 and .cache_read == 3506 and .cache_creation == 40' \
  'a run counts its last cumulative event once; an event without a run counts on its own'
assert_jq '.stats.tokens.by_model["claude-opus-5-5"] | .runs == 1 and .output == 300' 'by_model counts the same set'
assert_jq '.stats.tokens.by_model.unknown.runs == 1 and .stats.tokens.by_model["claude-sonnet-5-5"].output == 50' \
  'every model row comes from the deduped set'
assert_jq '.stats.stalls.wasted_output_tokens == 300' 'a stalled run wastes its last cumulative output, not the sum'

# --- a harness with no tokens adapter measures no tokens ----------------------
# only an adapter writes the `tokens` event (docs/logging.md → Harness
# adapters): there a week without one is unmeasured, never a zero
new_case audit_tokens_not_measured
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
ev review-20261014T100000Z-41 review_step "PR #20 abc1234 locked"
ev review-20261014T100000Z-41 review_step "PR #20 abc1234 posted APPROVE"
ev review-20261014T100000Z-41 review_step "PR #20 abc1234 done"
ev review-20261014T110000Z-42 review_step "PR #21 def5678 locked"
CLAUDECODE="" run_preflight audit
assert_jq '.stats.tokens == null and .stats.sessions == null' 'tokens and sessions are unmeasured, not zero'
assert_jq '.checks[] | select(.id == "session_models") | .status == "ok" and (.detail | startswith("not measured: no harness adapter"))' \
  'the model check says that it measured nothing'
assert_jq '.stats.stalls | .stalled == 1 and .by_cause == {unclassified: 1} and .wasted_output_tokens == null
  and (.per_day | all(.wasted_output_tokens == null))' 'a stall without a session-end signal has no cause and no wasted output'

# the same week on the harness with the adapter: no tokens event is a measured zero
new_case audit_tokens_measured_zero
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
ev c1 review_step "PR #21 def5678 locked"
CLAUDECODE=1 run_preflight audit
assert_jq '.stats.tokens.runs == 0 and .stats.sessions == []' 'with the adapter, a week without a tokens event counts zero'
assert_jq '.stats.stalls | .by_cause == {hard_kill: 1} and .wasted_output_tokens == 0' 'no tokens event there means the SessionEnd hook never ran'

# --- classifier refusals and API failures: the week's account ----------------
# docs/audit.md task 38: what the classifier refused, and the
# outages (failures under 60 min apart; agent-side classes left out)
new_case audit_guard_week
base_config '- model_alert_threshold: off'
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
gev() { # <secs-ago> <level> <event> <msg> <run>
  jq -nc --arg t "$(iso_ago "$1")" --arg l "$2" --arg e "$3" --arg m "$4" --arg r "$5" \
    '{ts:$t, run:$r, job:"session", level:$l, event:$e, msg:$m}' >> "$WORK/logs/events-$(date -u +%Y-%m-%d).jsonl"
}
gev 9000 warn classifier_block "Bash [rm -f reviews/pr-12.md] — Blocked by fast classifier" b1
gev 8000 warn classifier_block "Bash [rm -f reviews/pr-34.md] — Blocked by fast classifier" b2
gev 7000 warn classifier_block "Agent [review-skill: doc-drift on PR 34] — Blocked" b2
gev 864000 warn classifier_block "Bash [ls] — outside the week" b0
gev 90000 error api_failure "server_error: 503 no healthy upstream" f1
gev 89000 error api_failure "overloaded: busy" f2
gev 3600 error api_failure "rate_limit: 429" f3
gev 3000 error api_failure "invalid_request: prompt too long" f4
run_preflight audit
assert_jq '.stats.classifier | .blocks == 3 and .runs == 2 and .by_tool == {Bash: 2, Agent: 1}
  and .by_reason["Blocked by fast classifier"] == 2 and .top[0] == {pattern: "Bash rm -f reviews/pr-N.md", count: 2}' \
  'the week'"'"'s refusals by tool, reason and pattern'
assert_jq '.stats.api_failures | .failures == 3 and .runs == 3 and .by_class == {server_error: 1, overloaded: 1, rate_limit: 1}
  and (.outages | length) == 2 and .outages[0].failures == 2 and .outages[1].failures == 1' \
  'availability failures grouped into outages, agent-side classes left out'
assert_jq '.checks[] | select(.id == "classifier_blocks") | .status == "warn" and (.detail | startswith("3 classifier refusal(s) in 2 run(s)"))' 'refusals warn'
assert_jq '.checks[] | select(.id == "model_availability") | .status == "warn" and (.detail | contains("in 2 outage(s)"))' 'failures warn with the outage count'
run_preflight review
assert_jq '.config.model_alert_threshold == 0 and .config.classifier_alert_threshold == 20' 'the worklist config carries the monitor'"'"'s keys'
rm -f "$WORK"/logs/events-*.jsonl
run_preflight audit
assert_jq '.stats.classifier.blocks == 0 and .stats.api_failures.failures == 0' 'a quiet week counts zero'
assert_jq '[.checks[] | select(.id == "classifier_blocks" or .id == "model_availability") | .status] == ["ok", "ok"]' 'and both checks are ok'

# --- log_errors: a zero count is a success line --------------------------------
new_case audit_log_errors_zero_count
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
printf '%s shepherd run: 3 nudges sent, 0 failed\n%s shepherd run: errors=0\n' "$(iso_ago 3600)" "$(iso_ago 3000)" >> "$WORK/SHEPHERD.log"
run_preflight audit
assert_jq '.checks[] | select(.id == "log_errors") | .status == "ok"' 'zero-count lines are not error lines'
printf '%s shepherd run: 1 nudge sent, 10 failed\n' "$(iso_ago 1800)" >> "$WORK/SHEPHERD.log"
run_preflight audit
assert_jq '.checks[] | select(.id == "log_errors") | .status == "warn" and (.detail | test("^1 error-ish log lines.*10 failed$"))' \
  'a non-zero failure count still matches'
printf '%s PR #57 9c1e2a0 failed to post: 422\n%s review post failed: 0f3e2a1 is stale\n' "$(iso_ago 1200)" "$(iso_ago 600)" >> "$WORK/SHEPHERD.log"
run_preflight audit
assert_jq '.checks[] | select(.id == "log_errors") | .status == "warn" and (.detail | test("^3 error-ish log lines.*0f3e2a1 is stale$"))' \
  'a hex token next to a failure word is not a zero count'
# the target PR's failed CI is a work item, not an agent error
printf '%s review nothing_to_do=false PR #6333: CI failed at 0477e1a (verify, e2e) — triage due\n' "$(iso_ago 300)" >> "$WORK/HEARTBEAT.log"
run_preflight audit
assert_jq '.checks[] | select(.id == "log_errors") | .status == "warn" and (.detail | test("^3 error-ish log lines.*0f3e2a1 is stale$"))' \
  'a CI-failed triage line is not counted'
# the pod has no awk: the lines are matched without it
mkdir -p "$SANDBOX/noawk"; printf '#!/bin/sh\nexit 127\n' > "$SANDBOX/noawk/awk"; chmod +x "$SANDBOX/noawk/awk"
PATH="$SANDBOX/noawk:$PATH" run_preflight audit
assert_jq '.checks[] | select(.id == "log_errors") | .status == "warn" and (.detail | test("^3 error-ish log lines"))' \
  'the error lines are matched without awk'

# --- the review worklist echoes the monitor's anomaly factor, read without awk ---
new_case review_config_anomaly_factor
base_config '- review_anomaly_factor: 2.5'
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$SANDBOX/noawk"; printf '#!/bin/sh\nexit 127\n' > "$SANDBOX/noawk/awk"; chmod +x "$SANDBOX/noawk/awk"
PATH="$SANDBOX/noawk:$PATH" run_preflight review
assert_jq '.config.review_anomaly_factor == 2.5' 'a configured factor is echoed without awk'
assert_jq '.logs | any(contains("review_anomaly_factor")) | not' 'and read as a valid value'

# --- wake-ups: the preflight and monitor passes that found work, by kind -----
new_case audit_wakeups
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
ev g1 heartbeat "mode=review nothing_to_do=true reviews=0 nudges=0 mentions=0 cleanups=0 alerts=0 ci=0 stall=0 housekeeping=0"
ev g2 heartbeat "mode=review nothing_to_do=false reviews=2 nudges=0 mentions=1 cleanups=0 alerts=0 ci=0 stall=0 housekeeping=0"
ev g3 heartbeat "mode=review nothing_to_do=false reviews=0 nudges=0 mentions=0 cleanups=0 alerts=0 ci=1 stall=0 housekeeping=0"
ev g4 heartbeat "mode=review nothing_to_do=false reviews=0 nudges=0 mentions=0 cleanups=0 alerts=0 ci=0 stall=0 housekeeping=1"
ev g5 heartbeat "mode=shepherd nothing_to_do=false reviews=0 nudges=3 mentions=0 cleanups=0 alerts=0 ci=0 stall=0 housekeeping=0"
# written before the kind keys existed: counted, but names no kind
ev g6 heartbeat "mode=review nothing_to_do=false reviews=0 nudges=0 mentions=0"
# outside the 7-day window
ev g7 heartbeat "mode=review nothing_to_do=false reviews=5 nudges=0 mentions=0" "$(iso_ago 700000)"
run_preflight audit
assert_jq '.stats.wakeups.runs == 5' 'woken runs in the window only, idle ticks excluded'
assert_jq '.stats.wakeups.by_mode == {review: 4, shepherd: 1}' 'wake-ups split by mode'
assert_jq '.stats.wakeups.by_work.reviews == {runs: 1, items: 2}' 'review runs and items'
assert_jq '.stats.wakeups.by_work.mentions.runs == 1 and .stats.wakeups.by_work.ci.runs == 1' \
  'a mention reply and a CI triage each count as a run'
assert_jq '.stats.wakeups.by_work.nudges.items == 3 and .stats.wakeups.by_work.housekeeping.runs == 1' \
  'nudges and bookkeeping-only runs counted'
assert_jq '.stats.wakeups.unlabelled == 1' 'a legacy event is counted but unlabelled'

# the heartbeats preflight and monitor.sh write, read back by the audit: every
# kind the audit counts is a key some writer emits, and no current writer is
# unlabelled
new_case audit_wakeups_roundtrip
base_config '- survey: enabled' '- benchmark: enabled'
mkdir -p "$WORK/survey"
jq -n '{modules:[{path:"src/api",name:"api"}], noise:[], history:{dirs:[]}}' > "$WORK/PROFILE.json"
run_preflight survey
run_preflight benchmark
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
run_preflight review
run_monitor
run_preflight audit
assert_jq '.stats.wakeups.by_mode == {survey: 1, benchmark: 1, review: 1}' 'each pass with work is a wake-up'
assert_jq '.stats.wakeups.by_work.reviews == {runs: 1, items: 1}
  and .stats.wakeups.by_work.survey.runs == 1 and .stats.wakeups.by_work.benchmark.runs == 1' \
  'each pass counts under its own kind'
assert_jq '.stats.wakeups.unlabelled == 0' 'no current writer is unlabelled'
missing="$(jq -rs --argjson k "$(printf '%s' "$OUT" | jq -c '.stats.wakeups.by_work | keys')" '
  [ .[] | select(.event == "heartbeat") | .msg ] as $m
  | [ $k[] as $x | select(any($m[]; test("(^| )" + $x + "=[0-9]+( |$)")) | not) | $x ] | join(", ")' \
  "$WORK"/logs/events-*.jsonl 2>/dev/null)" || missing="(the query failed)"
[ -z "$missing" ] && printf 'ok   %s: every kind the audit reads is a key a heartbeat writes\n' "$CASE" \
  || { printf 'FAIL %s: kinds no heartbeat writes: %s\n' "$CASE" "$missing"; FAILED=1; }
unread="$(jq -rs --argjson k "$(printf '%s' "$OUT" | jq -c '.stats.wakeups.by_work | keys')" '
  [ .[] | select(.event == "heartbeat") | .msg | scan("([a-z_]+)=") | .[0] ] | unique
  | map(select(. != "mode" and . != "nothing_to_do" and (. as $x | $k | index($x) | not))) | join(", ")' \
  "$WORK"/logs/events-*.jsonl 2>/dev/null)" || unread="(the query failed)"
[ -z "$unread" ] && printf 'ok   %s: every kind a heartbeat writes is a kind the audit reads\n' "$CASE" \
  || { printf 'FAIL %s: heartbeat kinds the audit ignores: %s\n' "$CASE" "$unread"; FAILED=1; }

# --- a week whose sessions pass the argv limit still yields the audit -----------
# one argv entry is capped at MAX_ARG_STRLEN (128 KiB): with the sessions passed
# by --argjson, jq died and the audit printed no JSON at all
new_case audit_sessions_past_argv_limit
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
jq -nc --arg t "$(iso_ago 3600)" 'range(1500) | {ts:$t, run:("s" + tostring), job:"review", level:"info", event:"tokens",
     msg:"input=10 output=2000 cache_read=500 cache_creation=30 msgs=20 model=claude-opus-5 subagents=0 secs=420"}' \
  >> "$WORK/logs/events-$(date -u +%Y-%m-%d).jsonl"
run_preflight audit
assert_jq '.mode == "audit" and (.stats.sessions | length == 1500)' 'the audit JSON carries every session'
assert_jq '(.stats | tostring | length) > 131072' 'the stats pass the single-argument limit'
assert_jq '.checks[] | select(.id == "session_models") | .status == "ok"' 'the model check reads the sessions too'

# --- reaction feedback: 👍/👎 on the bot's comments ----------------------------
new_case audit_reactions
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
fx 'api repos/acme/widgets/pulls/comments?per_page=100&sort=created&direction=desc' <<'EOF'
[
 {"user":{"login":"test-bot"},"html_url":"https://example.test/rc/1","reactions":{"+1":2,"-1":1}},
 {"user":{"login":"alice"},"html_url":"https://example.test/rc/2","reactions":{"+1":9,"-1":9}}
]
EOF
fx 'api repos/acme/widgets/issues/comments?per_page=100&sort=created&direction=desc' <<'EOF'
[
 {"user":{"login":"test-bot"},"html_url":"https://example.test/c/3","reactions":{"+1":1}}
]
EOF
run_preflight audit
assert_jq '.stats.reactions == {up: 3, down: 1, down_urls: ["https://example.test/rc/1"], scanned: 2}' \
  'reactions summed over bot comments only, 👎 URLs listed'

# --- an alias's comments count only as part of a marked review ---------------
# a shared GitHub App also posts for other agents: its inline comment of an
# unmarked review and its unmarked issue comment are not the bot's
new_case audit_reactions_alias
base_config
seed_identity 'acme-app[bot]'
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
fx 'api repos/acme/widgets/pulls/comments?per_page=100&sort=created&direction=desc' <<'EOF'
[
 {"user":{"login":"acme-app[bot]"},"pull_request_review_id":700,"pull_request_url":"https://api.github.com/repos/acme/widgets/pulls/9","html_url":"https://example.test/rc/1","reactions":{"+1":2,"-1":1}},
 {"user":{"login":"acme-app[bot]"},"pull_request_review_id":701,"pull_request_url":"https://api.github.com/repos/acme/widgets/pulls/9","html_url":"https://example.test/rc/2","reactions":{"+1":5,"-1":5}}
]
EOF
fx 'api repos/acme/widgets/issues/comments?per_page=100&sort=created&direction=desc' <<'EOF'
[
 {"user":{"login":"acme-app[bot]"},"html_url":"https://example.test/c/3","reactions":{"+1":7}}
]
EOF
printf '{"id":700,"body":"review\\n<!-- cg:review headRefOid=aaa -->"}' | fx 'api repos/acme/widgets/pulls/9/reviews/700'
printf '{"id":701,"body":"another agent"}' | fx 'api repos/acme/widgets/pulls/9/reviews/701'
run_preflight audit
assert_jq '.stats.reactions == {up: 2, down: 1, down_urls: ["https://example.test/rc/1"], scanned: 1}' \
  'only the alias comment of a marked review counts'

# --- an unreadable bot review makes the reaction scan unmeasured ---------------
new_case audit_reactions_review_unreadable
base_config
seed_identity 'acme-app[bot]'
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
printf '[{"user":{"login":"acme-app[bot]"},"pull_request_review_id":700,"pull_request_url":"https://api.github.com/repos/acme/widgets/pulls/9","html_url":"https://example.test/rc/1","reactions":{"+1":2}}]' \
  | fx 'api repos/acme/widgets/pulls/comments?per_page=100&sort=created&direction=desc'
fx_fail 'api repos/acme/widgets/pulls/9/reviews/700' 1
run_preflight audit
assert_jq '.stats.reactions.scanned == null' 'an unread review is unmeasured, not zero'

# --- a GitHub App token: authenticated, no scope check ------------------------
new_case audit_app_token
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
printf '{"data":{"viewer":{"login":"acme-app[bot]"}}}' | fx 'api --hostname github.com graphql -f query={viewer{login}}'
run_preflight audit
assert_jq '.checks[] | select(.id == "github_auth") | .status == "ok" and (.detail | test("GitHub App"))' 'an App login authenticates whatever bot_login names'
assert_jq '.checks[] | select(.id == "token_scopes") | .status == "ok" and (.detail | test("GitHub App"))' \
  'an App token skips the scope check'

new_case audit_unknown_login
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
printf '{"data":{"viewer":{"login":"mallory"}}}' | fx 'api --hostname github.com graphql -f query={viewer{login}}'
run_preflight audit
assert_jq '.checks[] | select(.id == "github_auth") | .status == "warn" and (.detail | test("expected test-bot"))' \
  'a user token of another account warns'

# --- a connection change is recorded and asks for the access check -----------
new_case audit_identity_changed
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
seed_identity test-bot
printf '{"data":{"viewer":{"login":"acme-app[bot]"}}}' | fx 'api graphql -f query={viewer{login}}'
run_preflight audit
assert_jq '.checks[] | select(.id == "github_identity") | .status == "warn" and (.detail | test("github-access.sh"))' \
  'the audit names the changed connection'
jq -e '.login == "acme-app[bot]" and .kind == "app" and .previous.login == "test-bot" and (.changed_at | length > 0)' "$WORK/GITHUB.json" >/dev/null \
  && printf 'ok   %s: the cache records the previous login\n' "$CASE" \
  || { printf 'FAIL %s: GITHUB.json %s\n' "$CASE" "$(cat "$WORK/GITHUB.json")"; FAILED=1; }

# --- a realistic comment payload still gets scanned ---------------------------
# two pages of real comments are ~768 KB; passed as jq arguments they exceed
# MAX_ARG_STRLEN (128 KiB per single argument on Linux, independent of the much
# larger ARG_MAX) and execve fails, so the scan silently reported zeros on every
# busy week. Sized here to break the argv form on macOS too, so the guard holds
# wherever the suite runs.
new_case audit_reactions_large_payload
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
jq -nc '[range(150) | {user:{login:"test-bot"},
                       html_url:("https://example.test/rc/" + (.|tostring)),
                       body:("x" * 4000),
                       reactions:{"+1":1,"-1":0}}]' \
  | fx 'api repos/acme/widgets/pulls/comments?per_page=100&sort=created&direction=desc'
jq -nc '[range(150) | {user:{login:"alice"},
                       html_url:("https://example.test/c/" + (.|tostring)),
                       body:("y" * 4000),
                       reactions:{"+1":1,"-1":1}}]' \
  | fx 'api repos/acme/widgets/issues/comments?per_page=100&sort=created&direction=desc'
run_preflight audit
assert_jq '.stats.reactions.scanned == 150 and .stats.reactions.up == 150' \
  'a ~1.2 MB payload is scanned, not silently dropped'
assert_jq '[.checks[] | select(.id == "reaction_scan")] | length == 0' \
  'a working scan raises no warn'

# --- an unreadable comment list is unmeasured, not zero ------------------------
new_case audit_reactions_unreadable
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
printf '{"message":"Not Found"}' \
  | fx 'api repos/acme/widgets/pulls/comments?per_page=100&sort=created&direction=desc'
run_preflight audit
assert_jq '.stats.reactions.scanned == null' 'a faulted read reports null, not 0'
assert_jq '.checks[] | select(.id == "reaction_scan") | .status == "warn"' \
  'the dead check warns instead of reporting a clean zero'

# --- heartbeat gap tolerance follows the quiet cadence ------------------------
# A quiet-hour tick legitimately leaves a gap the length of review_interval_quiet;
# the check must scale to it instead of warning on every configured night.
hb() { printf '%s review nothing_to_do=true\n' "$(iso_ago "$1")" >> "$WORK/HEARTBEAT.log"; }

new_case audit_gap_within_quiet_cadence
base_config '- review_interval_quiet: 60'
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
hb 9000; hb 4500; hb 3600   # 75-min gap, then 15 min
run_preflight audit
assert_jq '.checks[] | select(.id == "heartbeats") | .status == "ok"' \
  'a 75-min gap is fine under a 60-min quiet cadence'

new_case audit_gap_beyond_quiet_cadence
base_config '- review_interval_quiet: 60'
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
hb 9600; hb 3600            # 100-min gap — past 1.5x the quiet interval
run_preflight audit
assert_jq '.checks[] | select(.id == "heartbeats") | .status == "warn" and (.detail | contains("100 min"))' \
  'a gap past 1.5x the quiet interval still warns'

# --- each mode's newest pass, idle or not (audit task 5, Firing) -------------
new_case audit_last_pass
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
hb 7200
MON_LAST="$(iso_ago 600)"
printf '%s monitor nothing_to_do=true\n%s monitor nothing_to_do=true\n' "$(iso_ago 1800)" "$MON_LAST" >> "$WORK/HEARTBEAT.log"
hb -1200                    # a heartbeat newer than the audit's start clock
run_preflight audit
assert_jq ".stats.last_pass.monitor == \"$MON_LAST\" and (.stats.last_pass.review | type) == \"string\"" \
  'last_pass holds the newest line per mode, idle passes included'
assert_jq '.checks[] | select(.id == "heartbeats") | .detail | test("last 0m ago$")' \
  'a heartbeat newer than the clock reads as 0 minutes, never negative'

# --- raised findings, the awaiting_label backlog and the worklist dump --------
# The trend artifact reads these three (docs/trends.md): findings the week
# raised, the trigger backlog, and preflight's own worklist on disk.
new_case audit_trend_inputs
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
add_row 7 abc1234 "$(iso_ago 900000)" COMMENT awaiting_label
add_row 8 abc5678 "$(iso_ago 200000)" COMMENT awaiting_label
add_row 9 abc9012 "$(iso_ago 100000)" COMMENT done
cat > "$WORK/reviews/pr-1.md" <<EOF
# PR #1: open PR

## Review at aaaaaaa — $(iso_ago 200000) — COMMENT
<!-- findings-json: [{"status":"new","severity":"critical","file":"a.ts","line":1,"summary":"x","fix":"y"},{"status":"new","severity":"suggestion","file":"a.ts","line":9,"summary":"x","fix":null}] -->

## Review at bbbbbbb — $(iso_ago 100000) — COMMENT

### Changes since last review
- ✅ **Fixed:** null check added (\`a.ts:1\`)
<!-- findings-json: [{"status":"fixed","severity":"critical","file":"a.ts","line":1,"summary":"x","fix":null},{"status":"new","severity":"warning","file":"b.ts","line":4,"late":true,"summary":"x","fix":"y"}] -->
EOF
run_preflight audit
assert_jq '.stats.findings.new == 3' 'every status:new finding of the window counted'
assert_jq '.stats.findings.late == 1' 'a new finding an earlier round missed is counted late'
assert_jq '.stats.findings.late_items == [{pr: 1, sha: "bbbbbbb", ts: .stats.findings.late_items[0].ts, severity: "warning", file: "b.ts", line: 4, summary: "x"}]' \
  'the missed finding is listed with its PR, review SHA and anchor for the audit to trace'
assert_jq '.stats.findings.new_by_severity.critical == 1 and .stats.findings.new_by_severity.warning == 1
           and .stats.findings.new_by_severity.suggestion == 1' 'raised findings split by severity'
assert_jq '.stats.findings.fixed == 1' 'the acceptance counters stay as they were'
assert_jq '.stats.awaiting_label.n == 2 and .stats.awaiting_label.oldest_days == 10'   'the awaiting_label backlog carries its count and the oldest row age'
assert_file_contains "$WORK/audit/last-worklist.json" '"nothing_to_do": false'   'audit mode leaves its worklist on disk for the trend step'
if [ "$(jq -r '.stats.findings.new' "$WORK/audit/last-worklist.json" 2>/dev/null)" = "3" ]; then
  printf 'ok   %s: the dumped worklist is the printed one\n' "$CASE"
else printf 'FAIL %s: dumped worklist does not match the output\n' "$CASE"; FAILED=1; fi

# the trend-currency check: a history that stopped growing is a warn
new_case audit_trend_stalled
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/audit/weeks"
printf '{"week":"2026-W01","source":"audit","stats":{}}\n' > "$WORK/audit/weeks/old.json"
touch -t 202601010000 "$WORK/audit/weeks/old.json" 2>/dev/null || true
run_preflight audit
assert_jq '.checks[] | select(.id == "audit_trend") | .status == "warn"' \
  'a trend history with no recent append warns'

new_case audit_trend_inputs_empty
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
run_preflight audit
assert_jq '.stats.findings.new == 0 and (.stats.findings.new_by_severity | length) == 0'   'a week with no findings-json reports zero raised findings'
assert_jq '.stats.awaiting_label == {n:0, oldest_days:null}' 'an empty backlog has no age'
assert_jq '.checks[] | select(.id == "audit_trend") | .status == "ok"' \
  'a never-appended trend history is not a fault'

# --- shepherd without Slack → nothing_to_do -----------------------------------
new_case shepherd_gated
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
run_preflight shepherd
assert_jq '.nothing_to_do == true' 'shepherd skipped without Slack'
assert_jq '.logs | any(contains("shepherd skipped"))' 'gate logged'

# --- refuted findings: the audit note, counted per source ----------------------
# The note in `### Summary` is the only record of a finding the review settled
# instead of posting (docs/review.md → **PR context**), so the week's noise
# signal is read off it (docs/audit.md → **Refuted findings**).
new_case audit_suppressed_counts
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
cat > "$WORK/reviews/pr-1.md" <<SUPEOF
# PR #1: open PR

## Review at aaaaaaa — $(iso_ago 86400) — COMMENT

### Summary
One pass over the diff. _(Suppressed 2 finding(s) per PR-local overrides: F1,F2. Suppressed 1 finding(s) per PR context: F3. Suppressed 3 finding(s) per in-tree decisions: F4,F5,F6 — docs/architecture/artifact-library.md.)_

## Review at bbbbbbb — $(iso_ago 1814400) — COMMENT

### Summary
Outside the window. _(Suppressed 9 finding(s) per in-tree decisions: F9 — docs/architecture/artifact-library.md.)_
SUPEOF
run_preflight audit
assert_jq '.stats.suppressed.overrides == 2 and .stats.suppressed.context == 1' 'the note is split per source'
assert_jq '.stats.suppressed.decisions == 3 and .stats.suppressed.total == 6' 'only in-window notes counted'
assert_jq '.stats.suppressed.reviews == 1' 'a review without the note is not a measured zero'
# the decisions part names its document; the counts read the same with it
assert_jq '.stats.suppressed.total == 6' 'the document name does not disturb the counts'

# --- review style: the sentence bar on the week's posted reviews ---------------
new_case audit_review_style
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
stel() { # <pr> <ts> <sentences> <over-20> <avg>
  jq -nc --argjson pr "$1" --arg ts "$2" --argjson n "$3" --argjson o "$4" --argjson a "$5" \
    '{src:"ledger", pr:$pr, ts:$ts, sha:"abc1234", kind:"first", verdict:"COMMENT",
      bullets:{fixed:0, still:0}, findings:[],
      ste:{sentences:$n, avg_sentence_words:$a, sentences_over_20:$o}}' >> "$WORK/REVIEW-LEDGER.jsonl"
}
stel 7 "$(iso_ago 86400)" 20 6 18.5
stel 8 "$(iso_ago 90000)" 20 0 12.0
run_preflight audit
assert_jq '.stats.ste.reviews == 2 and .stats.ste.sentences == 40' 'both reviews measured'
assert_jq '.stats.ste.sentences_over_20 == 6 and .stats.ste.over_20_share == 0.15' 'the share is over the whole week'
assert_jq '.stats.ste.avg_sentence_words == 15.3' 'the average is weighted by sentences'
assert_jq '[.checks[] | select(.id == "review_style")] | length == 1 and .[0].status == "ok"' 'at the bar the check passes'

# over the bar, the same week warns
new_case audit_review_style_warn
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
jq -nc --arg ts "$(iso_ago 86400)" \
  '{src:"ledger", pr:7, ts:$ts, sha:"abc1234", kind:"first", verdict:"COMMENT",
    bullets:{fixed:0, still:0}, findings:[],
    ste:{sentences:20, avg_sentence_words:28.0, sentences_over_20:9}}' > "$WORK/REVIEW-LEDGER.jsonl"
run_preflight audit
assert_jq '[.checks[] | select(.id == "review_style")] | .[0].status == "warn"' 'past the bar the check warns'
# the pod has no awk: the share is compared without it
mkdir -p "$SANDBOX/noawk"; printf '#!/bin/sh\nexit 127\n' > "$SANDBOX/noawk/awk"; chmod +x "$SANDBOX/noawk/awk"
PATH="$SANDBOX/noawk:$PATH" run_preflight audit
assert_jq '.stats.ste.over_20_share > 0.15 and ([.checks[] | select(.id == "review_style")] | .[0].status == "warn")' \
  'past the bar the check warns without awk'

# a week whose rows predate the measurement is unmeasured, never a pass
new_case audit_review_style_unmeasured
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
jq -nc --arg ts "$(iso_ago 86400)" \
  '{src:"ledger", pr:7, ts:$ts, sha:"abc1234", kind:"first", verdict:"COMMENT",
    bullets:{fixed:0, still:0}, findings:[]}' > "$WORK/REVIEW-LEDGER.jsonl"
run_preflight audit
assert_jq '.stats.ste.reviews == 0 and .stats.ste.avg_sentence_words == null' 'an old row carries no style measurement'
assert_jq '[.checks[] | select(.id == "review_style")] | .[0].detail | test("no posted review")' 'the check says unmeasured'

# --- review guides (stats.guides) ---------------------------------------------
# the `guide` events of docs/artifact.md → Review guide, per PR, in the window
new_case audit_guides
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
eva() { # <event> <level> <msg> <secs-ago>
  jq -nc --arg e "$1" --arg l "$2" --arg m "$3" --arg t "$(iso_ago "$4")" \
    '{ts:$t, run:"r1", job:"review", level:$l, event:$e, msg:$m}' \
    >> "$WORK/logs/events-$(date -u +%Y-%m-%d).jsonl"
}
eva guide info "PR #20: review-guide published → DAM g1, 0 redacted" 172800
eva guide info "PR #20: review-guide published → DAM g1, 0 redacted" 86400   # a re-review updates the same PR
eva guide info "PR #21: review-guide published → DAM g2, 1 redacted" 86400
eva guide warn "PR #22: review-guide skipped (dam-unavailable)"      86400
eva guide info "PR #23: review-guide published → DAM g3, 0 redacted" 1814400 # outside the window
run_preflight audit
assert_jq '.stats.guides == {published: 2, skipped: 1}' 'guides counted once per PR, in-window only'
assert_jq '.stats | has("artifacts") | not' 'the stats carry no PR artifact count'

# --- disk: every volume a run writes to (docs/audit.md task 4) -----------------
# work/ and the review clones share one filesystem here, so they report once;
# the backup's tmpfs is too small to re-clone work/ and warns on its own.
TMP_FOR_TEST="${TMPDIR:-/tmp}"
disk_fx() { # <path> <used%> <avail KiB> <mount> [inode%]
  printf 'Pk\t%s\t/dev/x 1000000 1 %s %s%% %s\n' "$1" "$3" "$2" "$4" >> "$CG_TEST_DF"
  [ -n "${5:-}" ] && printf 'Pi\t%s\t/dev/x 1000 1 1 %s%% %s\n' "$1" "$5" "$4" >> "$CG_TEST_DF"
  return 0
}
new_case audit_disk_volumes
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
export CG_TEST_DF="$SANDBOX/df.tsv" WORK_BACKUP_LOCAL="$SANDBOX/shm/cg-work-backup"
mkdir -p "$SANDBOX/shm"; : > "$CG_TEST_DF"
disk_fx "$WORK" 62 4000000 /workspace 3
disk_fx "$TMP_FOR_TEST" 62 4000000 /workspace 3
disk_fx "$SANDBOX/shm" 1 1 /dev/shm
run_preflight audit
assert_jq '.stats.disk.volumes | map(.role) == ["work","backup"]' 'one line per filesystem: the clones share the work volume'
assert_jq '.stats.disk.volumes[0] | .used_pct == 62 and .inode_pct == 3 and .avail_kb == 4000000' 'space, free and inode use recorded'
assert_jq '.stats.disk.work_kb > 0' 'the size of work/ is recorded'
assert_jq '.checks[] | select(.id == "disk") | .status == "warn" and (.detail | test("backup clone may not fit"))' 'a tmpfs under twice work/ warns'

new_case audit_disk_full
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
export CG_TEST_DF="$SANDBOX/df.tsv" WORK_BACKUP_LOCAL="$SANDBOX/shm/cg-work-backup"
mkdir -p "$SANDBOX/shm"; : > "$CG_TEST_DF"
disk_fx "$WORK" 96 40000 /workspace
disk_fx "$TMP_FOR_TEST" 70 4000000 /tmpvol 90
run_preflight audit
assert_jq '.checks[] | select(.id == "disk") | .status == "fail" and (.detail | test("work /workspace 96% used")) and (.detail | test("tmp /tmpvol 70% used, 3.8G free, inodes 90%"))' \
  'a volume past 95 % fails, inode use is judged too, and the unread backup volume is named'
assert_jq '.checks[] | select(.id == "disk") | .detail | test("backup unmeasured")' 'a volume df cannot read is unmeasured'

new_case audit_disk_unreported
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
export CG_TEST_DF="$SANDBOX/df.tsv"; : > "$CG_TEST_DF"
run_preflight audit
assert_jq '.checks[] | select(.id == "disk") | .status == "ok" and (.detail | test("not reported on this platform"))' 'no readable volume is unmeasured, never a fault'
assert_jq '.stats.disk.volumes == []' 'an unmeasured disk records no volume'

new_case audit_disk_backup_shared
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
export CG_TEST_DF="$SANDBOX/df.tsv" WORK_BACKUP_LOCAL="$SANDBOX/shm/cg-work-backup"
mkdir -p "$SANDBOX/shm"; : > "$CG_TEST_DF"
disk_fx "$WORK" 62 4000000 /workspace 3
disk_fx "$SANDBOX/shm" 62 1 /workspace 3
run_preflight audit
assert_jq '.stats.disk.volumes | map(.role) == ["work"]' 'a backup on the work volume adds no second volume'
assert_jq '.checks[] | select(.id == "disk") | .status == "warn" and (.detail | test("backup shares /workspace — under twice work/"))' \
  'the backup fit is judged on a shared volume too'
unset CG_TEST_DF WORK_BACKUP_LOCAL

# --- verdict shift against the recorded weeks (docs/audit.md task 24) ----------
# The baseline is read from work/audit/weeks/, never recounted; the week is the
# ledger. Labels from 2020 sort before any current ISO week.
base_weeks() { # <approve of 15, per week> [<first_approve of 10>]
  mkdir -p "$WORK/audit/weeks"
  for w in 01 02 03 04; do
    jq -n --arg w "2020-W$w" --argjson a "$1" --argjson fa "${2:-null}" \
      '{ts:"2020-01-01T00:00:00Z", week:$w, source:"audit", definition_version:"9.1.0",
        stats:{reviews:({total:15, first:10, re_review:5, approve:$a, comment:(15 - $a), request_changes:0, defs:["9.1.0"]}
                        + (if $fa == null then {} else {first_approve:$fa, first_request_changes:0} end))},
        checks:{ok:1, warn:0, fail:0}, extras:{}}' > "$WORK/audit/weeks/2020W$w.json"
  done
}
week_ledger() { # <approve> <comment> — first reviews, written by 9.9.0
  local i=0
  while [ "$i" -lt "$(( $1 + $2 ))" ]; do
    v=APPROVE; [ "$i" -ge "$1" ] && v=COMMENT
    jq -nc --argjson pr "$((100 + i))" --arg ts "$(iso_ago $((3600 + i * 60)))" --arg v "$v" \
      '{src:"ledger", pr:$pr, ts:$ts, sha:"abc1234", kind:"first", verdict:$v, def:"9.9.0",
        bullets:{fixed:0, still:0}, findings:[]}' >> "$WORK/REVIEW-LEDGER.jsonl"
    i=$((i + 1))
  done
}

new_case audit_verdict_shift
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
base_weeks 6 3
week_ledger 11 1
run_preflight audit
assert_jq '.stats.reviews | .first_approve == 11 and .first_request_changes == 0 and .defs == ["9.9.0"]' 'the week counts first-review verdicts and the definitions behind them'
assert_jq '.checks[] | select(.id == "verdict_shift") | .status == "warn"' 'APPROVE 92 % against 40 % warns'
assert_jq '.checks[] | select(.id == "verdict_shift") | .detail | test("all reviews: APPROVE 92% of 12 this week vs 40% of 60 in 2020-W01…2020-W04")' 'the detail names both shares and the baseline weeks'
assert_jq '.checks[] | select(.id == "verdict_shift") | .detail | test("first reviews: APPROVE 92% of 12 this week vs 30% of 40")' 'first reviews are compared on their own'
assert_jq '.checks[] | select(.id == "verdict_shift") | .detail | test("definition this week: 9.9.0, before: 9.1.0")' 'the detail names the definitions on both sides'

new_case audit_verdict_steady
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
base_weeks 6
week_ledger 5 7
run_preflight audit
assert_jq '.checks[] | select(.id == "verdict_shift") | .status == "ok" and (.detail | test("no significant shift"))' 'a share inside the noise passes'
assert_jq '.checks[] | select(.id == "verdict_shift") | .detail | test("first reviews") | not' 'weeks without first-review counts are no first-review baseline'

new_case audit_verdict_few
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
base_weeks 6
week_ledger 3 0
run_preflight audit
assert_jq '.checks[] | select(.id == "verdict_shift") | .status == "ok" and (.detail | test("too few reviews"))' 'a quiet week is not compared'

new_case audit_verdict_no_history
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
week_ledger 11 1
run_preflight audit
assert_jq '.checks[] | select(.id == "verdict_shift") | .status == "ok" and (.detail | test("no earlier week on record"))' 'without trend history the check waits for it'

# the trend index grows by one row per recorded week: with the rows passed by
# --argjson, jq died past MAX_ARG_STRLEN (128 KiB) and every shift check warned
# "trend history unreadable"
new_case audit_shift_long_history
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/audit/weeks"
for y in 2019 2020; do
  for w in $(seq -w 1 26); do
    jq -n --arg w "$y-W$w" \
      '{ts:"2020-01-01T00:00:00Z", week:$w, source:"audit", definition_version:"9.1.0",
        stats:{reviews:{total:15, first:10, re_review:5, approve:6, comment:9, request_changes:0, defs:["9.1.0"]},
               sessions:[range(7) as $d | {day:"2020-01-0\($d + 1)", job:"review", min:5, model:"claude-opus-5",
                         input:10, output:2000, cache_read:500, cache_creation:30, reviews:1}]},
        checks:{ok:1, warn:0, fail:0}, extras:{}}' > "$WORK/audit/weeks/${y}W$w.json"
  done
done
week_ledger 11 1
run_preflight audit
rows_bytes="$(TREND_CONFIG="$WORK/CONFIG.md" bash "$REPO_ROOT/scripts/audit-trend.sh" index "$WORK/audit" 2>/dev/null | wc -c | tr -d ' ')"
[ "${rows_bytes:-0}" -gt 131072 ] && printf 'ok   %s: the trend rows pass the single-argument limit (%s bytes)\n' "$CASE" "$rows_bytes" \
  || { printf 'FAIL %s: the trend rows stay under 128 KiB (%s bytes) — the case tests nothing\n' "$CASE" "$rows_bytes"; FAILED=1; }
assert_jq '.checks[] | select(.id == "verdict_shift") | .status == "warn" and (.detail | test("vs 40% of 60 in 2020-W23…2020-W26"))' \
  'the verdict check reads a history past the argument limit'
assert_jq '[.checks[] | select(.id | IN("verdict_shift", "findings_shift", "late_shift")) | .detail | select(test("unreadable"))] | length == 0' \
  'no shift check reports the history unreadable'

# --- session records for the trend's run figures (docs/trends.md → Runs) -------
new_case audit_sessions
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
mkdir -p "$WORK/logs"
sev() { # <run> <job> <event> <msg> <ago>
  jq -nc --arg r "$1" --arg j "$2" --arg e "$3" --arg m "$4" --arg t "$(iso_ago "$5")" \
    '{ts:$t, run:$r, job:$j, level:"info", event:$e, msg:$m}' \
    >> "$WORK/logs/events-$(date -u +%Y-%m-%d).jsonl"
}
sev s1 review review_step "PR #4 abc1234 locked" 7200
sev s1 review review_step "PR #4 abc1234 posted APPROVE" 7000
sev s1 session tokens "input=10 output=2000 cache_read=500 cache_creation=30 msgs=20 model=claude-opus-5 subagents=0 secs=420" 6900
sev s2 shepherd preflight "sweep" 3600
sev s2 shepherd tokens "input=1 output=100 cache_read=5 cache_creation=7 msgs=2 model=claude-opus-5 subagents=0" 3420
sev s3 review review_step "PR #5 locked" 600
sev s4 review tokens "usage unavailable" 300
run_preflight audit
assert_jq '.stats.sessions | length == 2' 'only finished sessions (a tokens event) are recorded'
assert_file_contains "$WORK/logs/events-$(date -u +%Y-%m-%d).jsonl" '"event":"sessions_unparsed".*left out of stats.sessions: s4' \
  'a tokens event the audit cannot read names its run in a warn'
assert_jq '.stats.sessions[] | select(.job == "review") | .min == 7 and .reviews == 1 and .output == 2000 and .model == "claude-opus-5"' 'the transcript wall time wins; posted PRs and tokens are kept'
assert_jq '.stats.sessions[] | select(.job == "shepherd") | .min == 3' 'without secs the run spans its own events'

# --- session models, report only (docs/audit.md task 5) -----------------------
sm_runs() { # review on opus, shepherd on sonnet, a direct session on haiku
  mkdir -p "$WORK/logs"
  sev m1 review tokens "input=1 output=1 cache_read=1 cache_creation=1 msgs=1 model=claude-opus-5-5 subagents=0 secs=60" 3000
  sev m2 shepherd tokens "input=1 output=1 cache_read=1 cache_creation=1 msgs=1 model=claude-sonnet-5-5 subagents=0 secs=60" 2000
  sev m3 session tokens "input=1 output=1 cache_read=1 cache_creation=1 msgs=1 model=claude-haiku-4-5 subagents=0 secs=60" 1000
}
new_case audit_session_models_report
base_config '- review_model: claude/aws/claude-opus-5-5'
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
sm_runs
run_preflight audit
assert_jq '.checks[] | select(.id == "session_models") | .status == "ok" and .detail == "2 scheduled run(s) on: review claude-opus-5-5 ×1, shepherd claude-sonnet-5-5 ×1"' \
  'the week names what each job ran on, never a warn; a direct session and a leftover review_model key are left out'

new_case audit_session_models_none
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
CLAUDECODE=1 run_preflight audit
assert_jq '.checks[] | select(.id == "session_models") | .status == "ok" and .detail == "no scheduled run recorded a model this week"' \
  'a week without recorded runs has nothing to compare'

# --- findings density and missed-earlier share (docs/audit.md task 28) ---------
base_weeks_findings() { # <findings per week> <late per week> — 15 sized first reviews, 1500 lines
  mkdir -p "$WORK/audit/weeks"
  for w in 01 02 03 04; do
    jq -n --arg w "2020-W$w" --argjson f "$1" --argjson l "$2" \
      '{ts:"2020-01-01T00:00:00Z", week:$w, source:"audit", definition_version:"9.1.0",
        stats:{reviews:{total:15, first:15, re_review:0, approve:5, comment:10, request_changes:0, defs:["9.1.0"]},
               findings:{new:$f, late:$l, density:{reviews:15, findings:$f, lines:1500}}},
        checks:{ok:1, warn:0, fail:0}, extras:{}}' > "$WORK/audit/weeks/2020W$w.json"
  done
}
sized_ledger() { # <reviews> <new findings each> <late findings each> — 100 lines per PR
  local i=0
  while [ "$i" -lt "$1" ]; do
    jq -nc --argjson pr "$((200 + i))" --arg ts "$(iso_ago $((3600 + i * 60)))" \
      --argjson nf "$2" --argjson nl "$3" \
      '{src:"ledger", pr:$pr, ts:$ts, sha:"abc1234", kind:"first", verdict:"COMMENT", def:"9.9.0",
        size:{files:2, additions:90, deletions:10}, bullets:{fixed:0, still:0},
        findings:([range($nf) | {status:"new", severity:"warning"}] + [range($nl) | {status:"new", severity:"warning", late:true}])}' \
      >> "$WORK/REVIEW-LEDGER.jsonl"
    i=$((i + 1))
  done
}

new_case audit_findings_density_drop
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
base_weeks_findings 45 2
sized_ledger 10 0 0
jq -nc --arg ts "$(iso_ago 3000)" '{src:"ledger", pr:299, ts:$ts, sha:"abc1234", kind:"first", verdict:"APPROVE",
  size:{files:1, additions:5000, deletions:0}, bullets:{fixed:0, still:0}, findings:[{status:"new", severity:"warning"}]}' \
  >> "$WORK/REVIEW-LEDGER.jsonl"
run_preflight audit
assert_jq '.stats.findings.density == {reviews: 11, findings: 1, lines: 2000}' 'sized first reviews counted, one PR capped at 1000 lines'
assert_jq '.checks[] | select(.id == "findings_shift") | .status == "warn" and (.detail | test("0.05 findings per 100 changed lines this week \\(11 first reviews, 2000 lines\\) vs 3 in 2020-W01…2020-W04"))' \
  'findings per changed line far under the baseline warn'

new_case audit_findings_density_steady
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
base_weeks_findings 45 2
sized_ledger 10 3 0
run_preflight audit
assert_jq '.checks[] | select(.id == "findings_shift") | .status == "ok" and (.detail | test("no significant shift"))' 'the same density passes'
assert_jq '.checks[] | select(.id == "late_shift") | .status == "ok" and (.detail | test("missed earlier: 0 of 30 raised findings"))' 'no missed finding is no rise'

new_case audit_late_rise
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
base_weeks_findings 45 2
sized_ledger 10 2 1
run_preflight audit
assert_jq '.stats.findings.late == 10 and .stats.findings.new == 30' 'late findings counted among the raised ones'
assert_jq '.checks[] | select(.id == "late_shift") | .status == "warn" and (.detail | test("missed earlier: 10 of 30 raised findings \\(33%\\) this week vs 8 of 180 \\(4%\\)"))' \
  'a missed-earlier share far over the baseline warns'

# --- an APPROVE a person overruled (docs/audit.md task 24) ---------------------
new_case audit_approve_overruled
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
jq -nc --arg ts "$(iso_ago 86400)" '{src:"ledger", pr:7, ts:$ts, sha:"abc1234", kind:"first", verdict:"APPROVE", bullets:{fixed:0, still:0}, findings:[]}' >> "$WORK/REVIEW-LEDGER.jsonl"
jq -nc --arg ts "$(iso_ago 80000)" '{src:"ledger", pr:8, ts:$ts, sha:"def5678", kind:"first", verdict:"APPROVE", bullets:{fixed:0, still:0}, findings:[]}' >> "$WORK/REVIEW-LEDGER.jsonl"
jq -nc --arg ts "$(iso_ago 70000)" '{src:"ledger", pr:9, ts:$ts, sha:"9999999", kind:"first", verdict:"APPROVE", bullets:{fixed:0, still:0}, findings:[]}' >> "$WORK/REVIEW-LEDGER.jsonl"
jq -n --arg at "$(iso_ago 3600)" --arg early "$(iso_ago 90000)" '[
  {state:"CHANGES_REQUESTED", user:{login:"carol", type:"User"}, commit_id:"0000000aaaa", submitted_at:$at},
  {state:"CHANGES_REQUESTED", user:{login:"bob", type:"User"}, commit_id:"abc1234ffff", submitted_at:$early},
  {state:"CHANGES_REQUESTED", user:{login:"alice", type:"User"}, commit_id:"abc1234ffff", submitted_at:$at}]' \
  | fx 'api repos/acme/widgets/pulls/7/reviews?per_page=100'
jq -n --arg at "$(iso_ago 3600)" '[{state:"CHANGES_REQUESTED", user:{login:"lint[bot]", type:"Bot"}, commit_id:"def5678ffff", submitted_at:$at}]' \
  | fx 'api repos/acme/widgets/pulls/8/reviews?per_page=100'
jq -n --arg m "$(iso_ago 7200)" '[
  {number:20, title:"Revert \"Add cache\"", body:"Reverts acme/widgets#9", merged_at:$m},
  {number:21, title:"Revert \"Old thing\"", body:"Reverts acme/widgets#3", merged_at:$m},
  {number:22, title:"Fix", body:"Reverts nothing", merged_at:$m}]' \
  | fx 'api repos/acme/widgets/pulls?state=closed&sort=updated&direction=desc&per_page=100'
run_preflight audit
assert_jq '.stats.overruled.changes_requested == [{pr: 7, by: "alice", at: .stats.overruled.changes_requested[0].at}]' \
  'only a person, on the approved commit, after the APPROVE, overrules it'
assert_jq '.stats.overruled.reverted == [{pr: 9, by_pr: 20}]' 'a merged revert of an approved PR counts; one of a PR never approved does not'
assert_jq '.stats.overruled | .approved_prs == 3 and .scanned == 3' 'every approved PR of the week is read'
assert_jq '.checks[] | select(.id == "approve_overruled") | .status == "warn" and (.detail | test("#7 changes requested by alice on the approved commit; #9 reverted by #20"))' \
  'each overruled APPROVE is named'

new_case audit_approve_kept
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
jq -nc --arg ts "$(iso_ago 86400)" '{src:"ledger", pr:7, ts:$ts, sha:"abc1234", kind:"first", verdict:"APPROVE", bullets:{fixed:0, still:0}, findings:[]}' >> "$WORK/REVIEW-LEDGER.jsonl"
run_preflight audit
assert_jq '.checks[] | select(.id == "approve_overruled") | .status == "ok" and (.detail | test("1 approved PRs"))' 'an APPROVE nobody overruled passes'

new_case audit_approve_unread
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
jq -nc --arg ts "$(iso_ago 86400)" '{src:"ledger", pr:7, ts:$ts, sha:"abc1234", kind:"first", verdict:"APPROVE", bullets:{fixed:0, still:0}, findings:[]}' >> "$WORK/REVIEW-LEDGER.jsonl"
fx_fail 'api repos/acme/widgets/pulls/7/reviews?per_page=100'
fx_fail 'api --paginate repos/acme/widgets/pulls/7/reviews?per_page=100'
fx_fail 'api repos/acme/widgets/pulls?state=closed&sort=updated&direction=desc&per_page=100'
run_preflight audit
assert_jq '.stats.overruled | .scanned == 0 and .unread == ["7"] and .reverts_read == false' 'what could not be read is recorded'
assert_jq '.checks[] | select(.id == "approve_overruled") | .status == "warn" and (.detail | test("reviews unreadable for #7")) and (.detail | test("reverts not checked"))' \
  'an unread scan warns instead of passing'

# --- the approved PRs are read in batches of 50, at most 200 -------------------
new_case audit_approve_batched
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
ts="$(iso_ago 86400)"
jq -nc --arg ts "$ts" 'range(1; 206) | {src:"ledger", pr:., ts:$ts, sha:"abc1234", kind:"first", verdict:"APPROVE", bullets:{fixed:0, still:0}, findings:[]}' \
  >> "$WORK/REVIEW-LEDGER.jsonl"
jq -n --arg at "$(iso_ago 3600)" '[{state:"CHANGES_REQUESTED", user:{login:"alice", type:"User"}, commit_id:"abc1234ffff", submitted_at:$at}]' \
  | fx 'api repos/acme/widgets/pulls/170/reviews?per_page=100'
fx_fail 'api repos/acme/widgets/pulls/42/reviews?per_page=100'
fx_fail 'api --paginate repos/acme/widgets/pulls/42/reviews?per_page=100'
GH_CALLS_LOG="$SANDBOX/calls.log" run_preflight audit
assert_jq '.stats.overruled | .approved_prs == 205 and .scanned == 199 and .unread == ["42"]' \
  '200 PRs read, a PR neither the batch nor its REST call answers is unread'
assert_jq '.stats.overruled.changes_requested == [{pr: 170, by: "alice", at: .stats.overruled.changes_requested[0].at}]' \
  'a change request in a later batch is found'
assert_jq '.checks[] | select(.id == "approve_overruled") | .detail | test("5 approved PR\\(s\\) past the 200-PR cap not read")' \
  'the PRs past the cap are named'
if [ "$(grep -c '^api graphql -F query=@' "$SANDBOX/calls.log")" = 4 ] \
   && [ "$(grep -c 'pulls/[0-9]*/reviews' "$SANDBOX/calls.log")" = 1 ] && grep -q 'pulls/42/reviews' "$SANDBOX/calls.log"; then
  printf 'ok   %s: four GraphQL calls, the query in a file, one REST call for the unanswered PR\n' "$CASE"
else printf 'FAIL %s: calls: %s\n' "$CASE" "$(grep -c 'graphql' "$SANDBOX/calls.log")"; FAILED=1; fi

# --- a failed batch falls back to the per-PR REST call, at most 20 -----------
new_case audit_approve_rest_fallback
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
ts="$(iso_ago 86400)"
jq -nc --arg ts "$ts" 'range(1; 23) | {src:"ledger", pr:., ts:$ts, sha:"abc1234", kind:"first", verdict:"APPROVE", bullets:{fixed:0, still:0}, findings:[]}' \
  >> "$WORK/REVIEW-LEDGER.jsonl"
# two pages: the person's change request sits on the second
{ jq -n --arg at "$(iso_ago 3600)" '[{state:"CHANGES_REQUESTED", user:{login:"lint[bot]", type:"Bot"}, commit_id:"abc1234ffff", submitted_at:$at}]'
  jq -n --arg at "$(iso_ago 3600)" '[{state:"CHANGES_REQUESTED", user:{login:"alice", type:"User"}, commit_id:"abc1234ffff", submitted_at:$at}]'
} | fx 'api --paginate repos/acme/widgets/pulls/3/reviews?per_page=100'
fx_fail 'api --paginate repos/acme/widgets/pulls/5/reviews?per_page=100'
fx_fail graphql_approve_overruled
GH_CALLS_LOG="$SANDBOX/calls.log" run_preflight audit
assert_jq '.stats.overruled | .approved_prs == 22 and .scanned == 19 and .unread == ["5", "21", "22"]' \
  'the REST calls read what the batch did not; a failed one and the PRs past the cap stay unread'
assert_jq '.stats.overruled.changes_requested == [{pr: 3, by: "alice", at: .stats.overruled.changes_requested[0].at}]' \
  'a change request on a later REST page counts; a bot is ignored'
if [ "$(grep -c 'pulls/[0-9]*/reviews' "$SANDBOX/calls.log")" = 20 ]; then
  printf 'ok   %s: at most 20 REST calls\n' "$CASE"
else printf 'FAIL %s: REST calls: %s\n' "$CASE" "$(grep -c 'pulls/[0-9]*/reviews' "$SANDBOX/calls.log")"; FAILED=1; fi

# --- a REST call that fails after its first page leaves the PR unread --------
new_case audit_approve_rest_cut
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
jq -nc --arg ts "$(iso_ago 86400)" '{src:"ledger", pr:3, ts:$ts, sha:"abc1234", kind:"first", verdict:"APPROVE", bullets:{fixed:0, still:0}, findings:[]}' \
  >> "$WORK/REVIEW-LEDGER.jsonl"
jq -n --arg at "$(iso_ago 3600)" '[{state:"COMMENTED", user:{login:"alice", type:"User"}, commit_id:"abc1234ffff", submitted_at:$at}]' \
  | fx 'api --paginate repos/acme/widgets/pulls/3/reviews?per_page=100'
fx_fail graphql_approve_overruled
# the connection drops after page 1: gh has printed that page, then exits 1
mkdir -p "$SANDBOX/ghcut"
printf '#!/usr/bin/env bash\n"%s/gh" "$@" || exit\ncase "$*" in (*--paginate*pulls/3/reviews*) exit 1;; esac\n' "$T_DIR/bin" \
  > "$SANDBOX/ghcut/gh"
chmod +x "$SANDBOX/ghcut/gh"
OUT="$(GH_HOST="" WORK_DIR="$WORK" HOME="$FAKE_HOME" \
       CG_PROFILE_REMOTE="$SANDBOX/no-remote" CG_MIRROR_ROOT="$SANDBOX/mirror" \
       PATH="$SANDBOX/ghcut:$T_DIR/bin:$PATH" bash "$REPO_ROOT/scripts/preflight.sh" audit)"
assert_jq '.stats.overruled | .scanned == 0 and .unread == ["3"]' \
  'a REST call that prints page 1 and then fails leaves the PR unread'


# --- mention ledger retention: a description row outlives the 14 days --------
# an open PR's description is scanned at any age, so its `body-<n>` row stays
# until the PR's prune; a comment row older than 14 days is dropped
new_case audit_mentions_trim
base_config
pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
{
  printf '| comment_id | number | handled_at | action |\n'
  printf '| 101 | 1 | %s | answer |\n' "$(iso_ago 1728000)"
  printf '| body-1 | 1 | %s | answer |\n' "$(iso_ago 1728000)"
  printf '| 102 | 1 | %s | answer |\n' "$(iso_ago 3600)"
} > "$WORK/MENTIONS.md"
run_preflight audit
assert_jq '.mode == "audit"' 'audit ran'
OUT="$(cat "$WORK/MENTIONS.md")"
assert_out_absent '^\| 101 \|' 'an old comment row is trimmed'
assert_out_contains '^| body-1 |' 'an old description row stays'
assert_out_contains '^| 102 |' 'a fresh row stays'

# --- roster check: every owner key outside the roster warns ---------------------
roster_case() { # <case> [extra CONFIG lines…]
  new_case "$1"; shift
  base_config '- slack_notifications: enabled' "$@"
  pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
  {
    printf '| login | slack_id | name | expertise (seed) | observed areas |\n'
    printf '| --- | --- | --- | --- | --- |\n'
    printf '| alice | U0123ABCD | Alice K. | frontend | |\n'
  } > "$WORK/DEVELOPERS.md"
  run_preflight audit
}
roster_case audit_roster_ok '- escalation_owner: alice' '- monitor_owner: alice'
assert_jq '.checks[] | select(.id == "roster") | .status == "ok"' 'both owners in the roster pass'
roster_case audit_roster_monitor_owner '- escalation_owner: alice' '- monitor_owner: carol'
assert_jq '.checks[] | select(.id == "roster") | .status == "warn" and .detail == "monitor_owner '"'carol'"' not found in the roster"' \
  'a monitor_owner outside the roster warns'
roster_case audit_roster_both '- escalation_owner: dave' '- monitor_owner: carol'
assert_jq '.checks[] | select(.id == "roster") | .status == "warn" and (.detail | contains("escalation_owner '"'dave'"'") and contains("monitor_owner '"'carol'"'"))' \
  'the warn names both owners, not only the first'

# --- work repo visibility -------------------------------------------------------
# the backup holds all of work/, the benchmark's ground truth included: a public
# one fails, an unreadable one warns (docs/benchmark.md → Isolation)
for v in private public unknown; do
  new_case "audit_work_repo_visibility_$v"
  base_config '- work_repo: acme/cg-state'
  pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
  if [ "$v" = unknown ]; then fx_fail 'api --hostname github.com repos/acme/cg-state'
  else printf '{"visibility":"%s"}' "$v" | fx 'api --hostname github.com repos/acme/cg-state'; fi
  run_preflight audit
  case "$v" in
    (private) assert_jq '.checks[] | select(.id == "work_repo_visibility") | .status == "ok"' 'a private backup passes';;
    (public) assert_jq '.checks[] | select(.id == "work_repo_visibility") | .status == "fail" and (.detail | contains("PUBLIC"))' 'a public backup fails';;
    (unknown) assert_jq '.checks[] | select(.id == "work_repo_visibility") | .status == "warn"' 'an unreadable visibility warns';;
  esac
done

# --- artifact visibility (docs/artifact.md → Visibility) --------------------------
# a public page of a private repository warns; restricted, private and off pass
for v in private_default private_public private_closed public; do
  new_case "audit_artifact_visibility_$v"
  case "$v" in
    (private_public) base_config '- review_guide: public' '- survey_report: dam';;
    (private_closed) base_config '- review_guide: restricted' '- audit_trend: private' '- survey_report: off' '- benchmark_report: off';;
    (*) base_config;;
  esac
  pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
  printf '{"visibility":"%s"}' "$([ "$v" = public ] && echo public || echo private)" | fx "api --hostname github.com repos/$TEST_REPO"
  run_preflight audit
  case "$v" in
    (private_default) assert_jq '.checks[] | select(.id == "artifact_visibility") | .status == "ok"' 'a private repository with no publish keys: every page is private'
      [ "$(jq -r .visibility "$WORK/repo.json" 2>/dev/null)" = private ] && printf 'ok   %s: the visibility is kept in work/repo.json\n' "$CASE" \
        || { printf 'FAIL %s: work/repo.json: %s\n' "$CASE" "$(cat "$WORK/repo.json" 2>/dev/null)"; FAILED=1; };;
    (private_public) assert_jq '.checks[] | select(.id == "artifact_visibility") | .status == "warn" and (.detail | contains("PRIVATE") and contains("review_guide, survey_report"))' 'a private repository with explicit public pages warns and names them';;
    (private_closed) assert_jq '.checks[] | select(.id == "artifact_visibility") | .status == "ok"' 'restricted, private and off pages pass';;
    (public) assert_jq '.checks[] | select(.id == "artifact_visibility") | .status == "ok"' 'a public repository passes';;
  esac
done

# --- guides published before follow review_guide (docs/artifact.md → Visibility) --
for v in private restricted public; do
  new_case "audit_guide_visibility_$v"
  base_config "- review_guide: $v"
  pr_json 1 "open PR" '[]' "1111111111111111111111111111111111111111" | open_prs_fx
  printf '{"visibility":"private"}' | fx "api --hostname github.com repos/$TEST_REPO"
  mkdir -p "$WORK/reviews"
  printf '# PR #7: a\n<!-- artifact-guide: art_7 abc1234 https://dam.example.test/a/7 -->\n' > "$WORK/reviews/pr-7.md"
  printf '# PR #8: b\n<!-- artifact-guide: art_8 abc1234 private -->\n' > "$WORK/reviews/pr-8.md"
  printf '# PR #9: c\n<!-- artifact-guide: art_9 abc1234 https://dam.example.test/a/9 -->\n<!-- artifact-guide-shared: art_9 restricted -->\n' > "$WORK/reviews/pr-9.md"
  run_preflight audit
  case "$v" in
    (private) assert_jq '.checks[] | select(.id == "guide_visibility") | .status == "warn" and (.detail | contains("#7 art_7") and contains("#9 art_9") and (contains("art_8") | not))' 'private: every guide with a link is listed';;
    (restricted) assert_jq '.checks[] | select(.id == "guide_visibility") | .status == "warn" and (.detail | contains("#7 art_7") and (contains("art_9") | not))' 'restricted: a guide given its people is not listed again';;
    (public) assert_jq '.checks[] | select(.id == "guide_visibility") | .status == "ok"' 'public: nothing to change';;
  esac
done

finish
