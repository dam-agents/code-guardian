#!/usr/bin/env bash
# Shepherd mode: aged-PR nudge, merge-conflict author nudge (approved PRs
# included), approved-and-clean silence.
. "$(dirname "$0")/helpers.sh"

SHA1="1111111111111111111111111111111111111111"

shep_setup() { # [extra config lines…]
  base_config '- slack_notifications: enabled' "$@"
  cat > "$WORK/DEVELOPERS.md" <<'EOF'
# Developers roster

| login | slack_id | name | expertise (seed) | observed areas |
| --- | --- | --- | --- | --- |
| alice | U0AAAAAA | Alice | backend | |
| bob | U0BBBBBB | Bob | frontend | |
EOF
}
approved_fx() { # <pr-number>
  printf '[{"user":{"login":"bob"},"state":"APPROVED","body":""}]' \
    | fx "api repos/acme/widgets/pulls/$1/reviews?per_page=100"
}
dirty_fx() { # <pr-number>
  printf '{"mergeable_state":"dirty"}' | fx "api repos/acme/widgets/pulls/$1"
}

# --- aged unreviewed PR → L1 nudge, no conflict --------------------------------
new_case shepherd_l1
shep_setup
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
run_preflight shepherd
assert_jq '.nudges_due | length == 1' 'one nudge due'
assert_jq '.nudges_due[0] | .level == 1 and .class == "awaiting_review" and .conflict == false and .needs_target_selection == true' 'L1 reviewer nudge without conflict'

# --- merge conflict → author-directed nudge ------------------------------------
new_case shepherd_conflict
shep_setup
pr_json 1 "conflicted PR" '[]' "$SHA1" | open_prs_fx
dirty_fx 1
run_preflight shepherd
assert_jq '.nudges_due | length == 1' 'conflict nudge due'
assert_jq '.nudges_due[0] | .conflict == true and .targets == "alice!" and .needs_target_selection == false' 'author-directed conflict nudge'

# --- requested changes → author-directed nudge naming who asked ----------------
# bob's newest review requests changes; carol's later comment replaces her own
# earlier change request, so she is no longer one of them
new_case shepherd_changes_by
shep_setup
pr_json 1 "reworked PR" '[]' "$SHA1" | open_prs_fx
printf '%s' '[{"user":{"login":"carol"},"state":"CHANGES_REQUESTED","body":""},
              {"user":{"login":"bob"},"state":"CHANGES_REQUESTED","body":""},
              {"user":{"login":"carol"},"state":"COMMENTED","body":"ok"}]' \
  | fx "api repos/acme/widgets/pulls/1/reviews?per_page=100"
run_preflight shepherd
assert_jq '.nudges_due[0] | .class == "changes_requested" and .targets == "alice!" and .changes_by == ["bob"]' 'the entry names who requested the changes'
new_case shepherd_changes_by_empty
shep_setup
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
run_preflight shepherd
assert_jq '.nudges_due[0] | .class == "awaiting_review" and .changes_by == []' 'a reviewer-directed entry carries no change requester'

# --- approved and clean → silent -----------------------------------------------
new_case shepherd_approved_clean
shep_setup
pr_json 1 "approved PR" '[]' "$SHA1" | open_prs_fx
approved_fx 1
run_preflight shepherd
assert_jq '.nudges_due | length == 0' 'approved clean PR is silent'
assert_file_contains "$WORK/SHEPHERD.md" 'approved' 'ledger records approved state'

# --- approved but conflicted → rebase nudge to the author ----------------------
new_case shepherd_approved_dirty
shep_setup
pr_json 1 "approved conflicted PR" '[]' "$SHA1" | open_prs_fx
approved_fx 1
dirty_fx 1
run_preflight shepherd
assert_jq '.nudges_due | length == 1' 'approved+dirty nudges'
assert_jq '.nudges_due[0] | .conflict == true and .class == "approved" and .targets == "alice!"' 'rebase ask targets the author'

# --- reviews REST faults, GraphQL answers → classified from GraphQL -----------
new_case shepherd_classify_graphql_fallback
shep_setup
pr_json 1 "approved PR" '[]' "$SHA1" | open_prs_fx
fx_fail "api repos/acme/widgets/pulls/1/reviews?per_page=100"
printf '{"data":{"repository":{"pullRequest":{"reviews":{"nodes":[{"state":"APPROVED","body":"","author":{"login":"bob"}}]}}}}}' \
  | fx_graphql_reviews 1
run_preflight shepherd
assert_jq '.nudges_due | length == 0' 'GraphQL-classified approval silences the PR'
assert_file_contains "$WORK/SHEPHERD.md" 'approved' 'ledger records the GraphQL classification'

# --- both reads fault → PR deferred, ledger row untouched ---------------------
new_case shepherd_classify_unavailable
shep_setup
pr_json 1 "unreadable PR" '[]' "$SHA1" | open_prs_fx
cat > "$WORK/SHEPHERD.md" <<EOF
# PR Shepherd Ledger

| PR | eligible_since | reviewers | review_state | nudges | last_nudge_at | level | status |
|----|----------------|-----------|--------------|--------|---------------|-------|--------|
| 1 | 2026-07-01T00:00:00Z | bob | changes_requested | 2 | $(iso_ago 3600) | 2 | nudging-author |
EOF
fx_fail "api repos/acme/widgets/pulls/1/reviews?per_page=100"
run_preflight shepherd
assert_jq '.nudges_due | length == 0' 'an unclassifiable PR never nudges'
assert_file_contains "$WORK/SHEPHERD.md" 'changes_requested' 'ledger keeps the last known state'
assert_out_absent 'awaiting_review' 'an outage is never recorded as a read answer'

# --- triage: the brief rides on the nudge, needs_human skips quick checks -----
# docs/shepherd.md → **Scope and brief**
triage_hist() { # <sha7> <class>
  printf '# PR #1: x\n\n## Review at %s — 2026-07-02T00:00:00Z — APPROVE\n\n<!-- review-meta: {"diff_digest":"x","triage":{"class":"%s","why":"changes the retry policy","verified":"tests","minutes":20}} -->\n' \
    "$1" "$2" > "$WORK/reviews/pr-1.md"
}

new_case shepherd_brief_all_scope
shep_setup '- shepherd_scope: all'
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
triage_hist "${SHA1:0:7}" quick-check
run_preflight shepherd
assert_jq '.nudges_due | length == 1' 'scope all nudges a quick check too'
assert_jq '.nudges_due[0].brief == {class:"quick-check", why:"changes the retry policy", verified:"tests", minutes:20}' 'the nudge carries the triage brief'

new_case shepherd_scope_needs_human_skip
shep_setup '- shepherd_scope: needs_human'
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
triage_hist "${SHA1:0:7}" quick-check
run_preflight shepherd
assert_jq '.nudges_due | length == 0' 'needs_human skips a quick check of this head'
assert_jq '[.logs[] | select(test("quick check per my review"))] | length == 1' 'the skip is logged'

new_case shepherd_scope_default_needs_human
shep_setup
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
triage_hist "${SHA1:0:7}" quick-check
run_preflight shepherd
assert_jq '.nudges_due | length == 0' 'a missing scope key reads as needs_human'

# docs/shepherd.md → **Scope and brief**: the nudge links the review guide
new_case shepherd_guide_link
shep_setup
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
triage_hist "${SHA1:0:7}" needs-human
sed -i.bak '1a\
<!-- artifact-guide: g-1 aaaaaaa https://dam.example/a/g-1 -->' "$WORK/reviews/pr-1.md"
run_preflight shepherd
assert_jq '.nudges_due[0].guide == {sha:"aaaaaaa", url:"https://dam.example/a/g-1"}' 'the nudge carries the recorded guide'

new_case shepherd_guide_owed_waits
shep_setup
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
triage_hist "${SHA1:0:7}" needs-human
printf '<!-- guide-owed -->\n' >> "$WORK/reviews/pr-1.md"
run_preflight shepherd
assert_jq '.nudges_due | length == 0' 'a nudge waits for the guide round its review owes'
assert_jq '[.logs[] | select(test("waits for the guide"))] | length == 1' 'the wait is logged'

new_case shepherd_guide_owed_commits_only
shep_setup '- rereview_requires_commits: enabled'
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
triage_hist "${SHA1:0:7}" needs-human
printf '<!-- guide-owed -->\n' >> "$WORK/reviews/pr-1.md"
run_preflight shepherd
assert_jq '(.nudges_due | length) == 1 and .nudges_due[0].guide == null' 'rereview_requires_commits: an owed guide holds no nudge'

new_case shepherd_guide_missing_warns
shep_setup
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
triage_hist "${SHA1:0:7}" needs-human
run_preflight shepherd
assert_jq '(.nudges_due | length) == 1 and .nudges_due[0].guide == null' 'a guide that never came leaves the nudge without its link'
assert_jq '[.logs[] | select(test("goes without its link"))] | length == 1' 'the missing guide is logged'

new_case shepherd_scope_skip_keeps_level
shep_setup '- shepherd_scope: needs_human'
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
cat > "$WORK/SHEPHERD.md" <<EOF
# PR Shepherd Ledger

| PR | eligible_since | reviewers | review_state | nudges | last_nudge_at | level | status |
|----|----------------|-----------|--------------|--------|---------------|-------|--------|
| 1 | 2026-07-01T00:00:00Z | bob | awaiting_review | 1 | $(iso_ago 259200) | 2 | nudging |
EOF
triage_hist "${SHA1:0:7}" quick-check
run_preflight shepherd
assert_jq '.nudges_due | length == 0' 'needs_human skips the escalation tick of a quick check'
assert_file_contains "$WORK/SHEPHERD.md" '| 1 | 2026-07-01T00:00:00Z | bob | awaiting_review | 1 | .* | 2 | nudging |' 'a skipped nudge never climbs the ladder'

new_case shepherd_scope_needs_human_nudges
shep_setup '- shepherd_scope: needs_human'
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
triage_hist "${SHA1:0:7}" needs-human
run_preflight shepherd
assert_jq '(.nudges_due | length) == 1 and .nudges_due[0].brief.class == "needs-human"' 'needs_human nudges a PR that needs a person'
assert_jq '.config.shepherd_scope == "needs_human" and .config.human_review_paths == null' 'the config object carries the scope keys'

new_case shepherd_scope_stale_triage
shep_setup '- shepherd_scope: needs_human'
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
triage_hist "aaaaaaa" quick-check
run_preflight shepherd
assert_jq '(.nudges_due | length) == 1 and .nudges_due[0].brief == null' 'a triage of an older head never silences a nudge'

new_case shepherd_scope_rapid_after_full
shep_setup '- shepherd_scope: needs_human'
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
triage_hist "aaaaaaa" quick-check
printf '\n## Review at %s — 2026-07-03T00:00:00Z — RAPID\n\nrapid body\n' "${SHA1:0:7}" >> "$WORK/reviews/pr-1.md"
run_preflight shepherd
assert_jq '(.nudges_due | length) == 1 and .nudges_due[0].brief == null' 'a newer section without review-meta never borrows an older call'

new_case shepherd_scope_no_review
shep_setup '- shepherd_scope: needs_human'
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
run_preflight shepherd
assert_jq '(.nudges_due | length) == 1 and .nudges_due[0].brief == null' 'no review yet reads as needs a person'

new_case shepherd_scope_author_nudge_kept
shep_setup '- shepherd_scope: needs_human'
pr_json 1 "conflicted PR" '[]' "$SHA1" | open_prs_fx
dirty_fx 1
triage_hist "${SHA1:0:7}" quick-check
run_preflight shepherd
assert_jq '(.nudges_due | length) == 1 and .nudges_due[0].targets == "alice!"' 'the scope never drops an author-directed nudge'

# --- PR facts: appended once, and they outlive the ledger row -----------------
# docs/shepherd.md → **PR facts**: the audit counts project health from this
# file, so a sweep must record the first independent review and any conflict.
new_case shepherd_pr_facts
shep_setup
pr_json 1 "reviewed and conflicted" '[]' "$SHA1" | open_prs_fx
printf '[{"user":{"login":"bob"},"state":"COMMENTED","body":"","submitted_at":"2026-09-10T12:00:00Z"},
         {"user":{"login":"bob"},"state":"APPROVED","body":"","submitted_at":"2026-09-11T12:00:00Z"}]' \
  | fx "api repos/acme/widgets/pulls/1/reviews?per_page=100"
dirty_fx 1
run_preflight shepherd
assert_file_contains "$WORK/PR-EVENTS.jsonl" '"kind":"first_review"' 'the first independent review is recorded'
assert_file_contains "$WORK/PR-EVENTS.jsonl" '2026-09-10T12:00:00Z' 'the earliest review is the one recorded, not the latest'
assert_file_contains "$WORK/PR-EVENTS.jsonl" '"kind":"conflict"' 'the conflict is recorded'
BEFORE="$(grep -c '' "$WORK/PR-EVENTS.jsonl")"
run_preflight shepherd
AFTER="$(grep -c '' "$WORK/PR-EVENTS.jsonl")"
if [ "$BEFORE" = "$AFTER" ]; then printf 'ok   %s: a second sweep appends nothing\n' "$CASE"
else printf 'FAIL %s: the second sweep re-appended (%s -> %s)\n' "$CASE" "$BEFORE" "$AFTER"; FAILED=1; fi

# --- a recorded nudge becomes a `nudged` fact, once per nudge ------------------
# the agent's post-send row_update writes last_nudge_at; the next sweep records
# it, so the audit still counts the nudge after pruning drops the row
nudge_row() { # <pr> <last_nudge_at> <level>
  {
    printf '| PR | eligible_since | reviewers | review_state | nudges | last_nudge_at | level | status |\n'
    printf '|----|----|----|----|----|----|----|----|\n'
    printf '| %s | 2026-09-01T00:00:00Z | bob | awaiting_review | 1 | %s | %s | nudging |\n' "$1" "$2" "$3"
  } > "$WORK/SHEPHERD.md"
}
nudged_facts() { jq -cR 'fromjson? | select(.kind == "nudged")' "$WORK/PR-EVENTS.jsonl" 2>/dev/null; }
new_case shepherd_nudged_fact
shep_setup
pr_json 1 "nudged PR" '[]' "$SHA1" | open_prs_fx
printf '{"pr":1,"kind":"first_review","ts":"2026-09-01T00:00:00Z"}\nnot json\n' > "$WORK/PR-EVENTS.jsonl"
nudge_row 1 "$(iso_ago 3600)" 2
run_preflight shepherd
if [ "$(nudged_facts | jq -s 'length == 1 and .[0].pr == 1 and .[0].level == 2')" = true ]; then
  printf 'ok   %s: the recorded nudge is appended with its level, an old file without nudged facts is read\n' "$CASE"
else printf 'FAIL %s: nudged facts: %s\n' "$CASE" "$(nudged_facts)"; FAILED=1; fi
run_preflight shepherd
if [ "$(nudged_facts | grep -c '')" = 1 ]; then printf 'ok   %s: the same nudge is recorded once\n' "$CASE"
else printf 'FAIL %s: the same nudge was recorded again\n' "$CASE"; FAILED=1; fi
nudge_row 1 "$(iso_ago 60)" 3
run_preflight shepherd
if [ "$(nudged_facts | jq -s 'length == 2 and .[1].level == 3')" = true ]; then printf 'ok   %s: a later nudge is a new fact\n' "$CASE"
else printf 'FAIL %s: nudged facts: %s\n' "$CASE" "$(nudged_facts)"; FAILED=1; fi

# the pod has no awk: the ledger row is read without it
new_case shepherd_nudged_fact_noawk
shep_setup
pr_json 1 "nudged PR" '[]' "$SHA1" | open_prs_fx
nudge_row 1 "$(iso_ago 3600)" 2
mkdir -p "$SANDBOX/noawk"; printf '#!/bin/sh\nexit 127\n' > "$SANDBOX/noawk/awk"; chmod +x "$SANDBOX/noawk/awk"
PATH="$SANDBOX/noawk:$PATH" run_preflight shepherd
if [ "$(nudged_facts | jq -s 'length == 1 and .[0].pr == 1 and .[0].level == 2')" = true ]; then
  printf 'ok   %s: the recorded nudge is a fact without awk\n' "$CASE"
else printf 'FAIL %s: nudged facts without awk: %s\n' "$CASE" "$(nudged_facts)"; FAILED=1; fi

# --- the reviews list is read to its last page --------------------------------
# a person's newest review sits past the first 100 the API returns
new_case shepherd_reviews_second_page
shep_setup
pr_json 1 "long-discussed PR" '[]' "$SHA1" | open_prs_fx
jq -n '[range(100) | {user: {login: "bob"}, state: "CHANGES_REQUESTED", body: "", submitted_at: "2026-07-02T00:00:00Z"}]' \
  | fx "api repos/acme/widgets/pulls/1/reviews?per_page=100"
printf '[{"user":{"login":"bob"},"state":"APPROVED","body":"","submitted_at":"2026-07-03T00:00:00Z"}]' \
  | fx "api repos/acme/widgets/pulls/1/reviews?per_page=100&page=2"
run_preflight shepherd
assert_jq '.nudges_due | length == 0' 'the approval on page 2 silences the PR'
assert_file_contains "$WORK/SHEPHERD.md" '| approved |' 'the ledger records the newest review'

# --- the bot's own review is not a human review -------------------------------
new_case shepherd_pr_facts_bot_excluded
shep_setup
pr_json 1 "only the bot reviewed" '[]' "$SHA1" | open_prs_fx
printf '[{"user":{"login":"test-bot"},"state":"COMMENTED","body":"<!-- cg:review -->","submitted_at":"2026-09-10T12:00:00Z"},
         {"user":{"login":"alice"},"state":"COMMENTED","body":"","submitted_at":"2026-09-11T12:00:00Z"}]' \
  | fx "api repos/acme/widgets/pulls/1/reviews?per_page=100"
run_preflight shepherd
[ -f "$WORK/PR-EVENTS.jsonl" ] && grep -q 'first_review' "$WORK/PR-EVENTS.jsonl" \
  && { printf 'FAIL %s: the bot or the author was counted as a human review\n' "$CASE"; FAILED=1; } \
  || printf 'ok   %s: neither the bot nor the author counts as a human review\n' "$CASE"

# --- ready to land: approved, green, no conflict, no critical of my own -------
# docs/shepherd.md → **Ready to land**
green_fx() { # <sha>
  jq -n --arg n "build" '{total_count:1, check_runs:[{name:$n, status:"completed",
    conclusion:"success", details_url:"", output:{}}]}' \
    | fx "api repos/acme/widgets/commits/$1/check-runs?per_page=100"
}
ready_setup() { # [extra config lines…]
  shep_setup '- merge_ready_nudge: enabled' "$@"
  pr_json 1 "approved PR" '[]' "$SHA1" | open_prs_fx
  approved_fx 1
  green_fx "$SHA1"
}

new_case shepherd_ready_to_land
ready_setup
run_preflight shepherd
assert_jq '(.nudges_due | length) == 1' 'the approved PR is announced'
assert_jq '.nudges_due[0] | .class == "ready_to_land" and .conflict == false' 'the entry carries its own class'
assert_jq '.nudges_due[0] | .targets == "alice!" and .needs_target_selection == false' 'it goes to the author, and picks no reviewer'
assert_jq '.nudges_due[0].row_update.status == "ready-notified"' 'the record marks the PR announced'

# --- said once: a row already marked stays silent -----------------------------
approved_at_fx() { # <pr-number> <submitted-at>
  jq -nc --arg ts "$2" '[{user:{login:"bob"}, state:"APPROVED", body:"", submitted_at:$ts}]' \
    | fx "api repos/acme/widgets/pulls/$1/reviews?per_page=100"
}

new_case shepherd_ready_once
ready_setup
approved_at_fx 1 "$(iso_ago 86400)"   # the approval the message already covered
printf '| 1 | %s | - | approved | 1 | %s | 1 | ready-notified |\n' "$(iso_ago 172800)" "$(iso_ago 7200)" >> "$WORK/SHEPHERD.md"
run_preflight shepherd
assert_jq '(.nudges_due | length) == 0' 'an announced PR is never announced twice'
assert_file_contains "$WORK/SHEPHERD.md" 'ready-notified' 'the row keeps the mark while the PR stays approved'

# --- a second approval is a new landing moment --------------------------------
new_case shepherd_ready_second_approval
ready_setup
approved_at_fx 1 "$(iso_ago 3600)"    # approved again, after the message went out
printf '| 1 | %s | - | approved | 1 | %s | 1 | ready-notified |\n' "$(iso_ago 172800)" "$(iso_ago 7200)" >> "$WORK/SHEPHERD.md"
run_preflight shepherd
assert_jq '(.nudges_due | length) == 1' 'an approval newer than the mark is announced again'
assert_jq '.nudges_due[0] | .class == "ready_to_land" and .targets == "alice!"' 'the second announcement is the same shape'

# --- a running check holds it, a failing one cancels it -----------------------
new_case shepherd_ready_ci_running
ready_setup
jq -n '{total_count:1, check_runs:[{name:"build", status:"in_progress", conclusion:null,
        details_url:"", output:{}}]}' | fx "api repos/acme/widgets/commits/$SHA1/check-runs?per_page=100"
run_preflight shepherd
assert_jq '(.nudges_due | length) == 0' 'a running rollup is not green yet'
assert_jq '[.logs[] | select(test("checks still running"))] | length == 1' 'the wait says why'

new_case shepherd_ready_ci_failed
ready_setup
jq -n '{total_count:1, check_runs:[{name:"build", status:"completed", conclusion:"failure",
        details_url:"", output:{}}]}' | fx "api repos/acme/widgets/commits/$SHA1/check-runs?per_page=100"
run_preflight shepherd
assert_jq '(.nudges_due | length) == 0' 'a red rollup is never ready to land'

# --- my own open critical suppresses it --------------------------------------
new_case shepherd_ready_own_critical
ready_setup
printf '## Review at aaaaaaa\n\n<!-- findings-json: [{"severity":"critical","status":"new","summary":"unbounded retry"}] -->\n' \
  > "$WORK/reviews/pr-1.md"
run_preflight shepherd
assert_jq '(.nudges_due | length) == 0' 'an open critical of mine blocks the announcement'
assert_jq '[.logs[] | select(test("open critical"))] | length == 1' 'the reason is logged'
assert_jq '[.logs[] | select(test("checks still running|CI failed"))] | length == 0' 'the rollup is not read for a PR my own critical blocks'

new_case shepherd_ready_critical_fixed
ready_setup
printf '## Review at aaaaaaa\n\n<!-- findings-json: [{"severity":"critical","status":"fixed","summary":"unbounded retry"}] -->\n' \
  > "$WORK/reviews/pr-1.md"
run_preflight shepherd
assert_jq '(.nudges_due | length) == 1' 'a critical the author fixed no longer blocks it'

# --- off by default -----------------------------------------------------------
new_case shepherd_ready_disabled
shep_setup
pr_json 1 "approved PR" '[]' "$SHA1" | open_prs_fx
approved_fx 1
green_fx "$SHA1"
run_preflight shepherd
assert_jq '(.nudges_due | length) == 0' 'no announcement without the key'

# --- mentions: preflight hands over ready strings, the agent never composes one
new_case shepherd_mention_candidates
shep_setup
printf '| carol | - | Carol | docs | |\n| dave | dave | Dave | ops | |\n' >> "$WORK/DEVELOPERS.md"
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
run_preflight shepherd
assert_jq '.nudges_due[0] | .needs_target_selection == true and .mentions == []' 'no known target, so the agent picks'
assert_jq '.nudges_due[0].candidates == [{login:"bob", slack_id:"U0BBBBBB", mention:"<@U0BBBBBB>"}]' 'candidates: the mentionable roster minus the author, each with its mention'

new_case shepherd_mention_strings
shep_setup '- escalation_owner: alice'
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
cat > "$WORK/SHEPHERD.md" <<EOF
# PR Shepherd Ledger

| PR | eligible_since | reviewers | review_state | nudges | last_nudge_at | level | status |
|----|----------------|-----------|--------------|--------|---------------|-------|--------|
| 1 | 2026-07-01T00:00:00Z | bob* | awaiting_review | 3 | $(iso_ago 259200) | 3 | nudging |
EOF
run_preflight shepherd
assert_jq '.nudges_due[0] | .level == 4 and .needs_target_selection == false and .candidates == []' 'persisted targets need no selection'
assert_jq '.nudges_due[0].mentions == [{login:"bob", slack_id:"U0BBBBBB", mention:"<@U0BBBBBB>"}]' 'each target mention carries its ready string'
assert_jq '.nudges_due[0].escalation == {login:"alice", slack_id:"U0AAAAAA", mention:"<@U0AAAAAA>"}' 'the escalation carries its ready string'

new_case shepherd_mentions_check
shep_setup
printf '| dave | dave | Dave | ops | |\n' >> "$WORK/DEVELOPERS.md"
mcheck() { RC=0; OUT="$(printf '%s' "$1" | ( . "$REPO_ROOT/scripts/lib/common.sh"; mentions_check "$WORK/DEVELOPERS.md" ) 2>&1)" || RC=$?; }
mcheck 'PR #1 waits. <@U0AAAAAA> <@U0BBBBBB> please look, bob.'
assert_rc 0 'roster slack_ids pass'
mcheck 'PR #1 waits. <@U0AAAAAA> <@dave> please look.'
assert_rc 1 'a login inside a mention fails, even a roster one'
assert_out_contains 'not a roster slack_id: <@dave>' 'the failure names the bad token'
mcheck 'PR #1 waits. <@U0CCCCCC> please look.'
assert_rc 1 'a well-formed id outside the roster fails'
mcheck 'PR #1 waits. <!here> <@U0AAAAAA> please look.'
assert_rc 1 'a broadcast token fails'
assert_out_contains '<!here>' 'the failure names the broadcast'

# a requested reviewer nobody can mention is no target: the persisted pair is
new_case shepherd_mention_unmentionable_requested
shep_setup
printf '| carol | - | Carol | docs | |\n' >> "$WORK/DEVELOPERS.md"
pr_json 1 "old PR" '[]' "$SHA1" | jq '.requested_reviewers = [{login:"carol"}]' | open_prs_fx
cat > "$WORK/SHEPHERD.md" <<EOF
# PR Shepherd Ledger

| PR | eligible_since | reviewers | review_state | nudges | last_nudge_at | level | status |
|----|----------------|-----------|--------------|--------|---------------|-------|--------|
| 1 | 2026-07-01T00:00:00Z | bob* | awaiting_review | 1 | $(iso_ago 259200) | 1 | nudging |
EOF
run_preflight shepherd
assert_jq '.nudges_due[0] | .needs_target_selection == false and .targets == "bob*"' 'the persisted pair stands in for an unmentionable reviewer'
assert_jq '.nudges_due[0].mentions == [{login:"bob", slack_id:"U0BBBBBB", mention:"<@U0BBBBBB>"}]' 'the persisted target is mentioned'

# a slack_id in backticks is still that member's id
new_case shepherd_mention_backticked_id
shep_setup
printf '| dave | `U0DDDDDD` | Dave | ops | |\n' >> "$WORK/DEVELOPERS.md"
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
run_preflight shepherd
assert_jq '[.nudges_due[0].candidates[].login] == ["bob", "dave"]' 'a backticked id is mentionable'

# --- a closed PR's row leaves the ledger; an unreadable one is carried --------
# #5 closed before its first review (no REVIEWS.md row), #6's state does not answer
new_case shepherd_closed_row_dropped
shep_setup
pr_json 1 "old PR" '[]' "$SHA1" | open_prs_fx
printf '{"number":5,"state":"closed","merged":true,"closed_at":"2026-09-01T00:00:00Z"}' | fx 'api repos/acme/widgets/pulls/5'
{
  printf '| PR | eligible_since | reviewers | review_state | nudges | last_nudge_at | level | status |\n'
  printf '|----|----|----|----|----|----|----|----|\n'
  printf '| 5 | 2026-07-01T00:00:00Z | bob | awaiting_review | 0 | - | 0 | watching |\n'
  printf '| 6 | 2026-07-01T00:00:00Z | bob | awaiting_review | 0 | - | 0 | watching |\n'
} > "$WORK/SHEPHERD.md"
run_preflight shepherd
if grep -qE '^\| *5 *\|' "$WORK/SHEPHERD.md"; then printf 'FAIL %s: the closed PR row stays\n' "$CASE"; FAILED=1
else printf 'ok   %s: the closed PR row is dropped\n' "$CASE"; fi
assert_file_contains "$WORK/SHEPHERD.md" '^\| *6 *\|' 'a row whose state does not answer is carried'
assert_file_contains "$WORK/SHEPHERD.md" '^\| *1 *\|' 'the open PR keeps its row'

finish
