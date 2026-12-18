# Changelog

**Migration instructions, not a change log.** Per version, the idempotent
**Upgrade** steps a deployed instance applies when crossing it — what to run,
update, or change (schedules, config keys, state formats). Most versions need
nothing. What changed and why lives in the PR and commit history, not here.
Consumed by the version check ([docs/persistence.md](docs/persistence.md) →
**Definition version & upgrade**); authoring rules:
[docs/self-modification.md](docs/self-modification.md) §12.

Entries below 2.4.2 predate this format and also carry a **Changed** block;
they are released history and stay as written.

## 15.7.1 — 2026-12-17

**Upgrade:** `work/desk/artifact.id` exists → publish a revision of `scripts/desk/page.html` at
that id with its `snapshot.md` page data ([docs/desk.md](docs/desk.md) → **Publish**, step 3). It
needs the DAM connection: without it, do as **Publish**, step 2 says. No Desk → nothing to do.

## 15.7.0 — 2026-12-17

**Upgrade:** Only under `benchmark: enabled`, **operator-only**: grant the
agent the DAM connection and turn on its **Create and delete sub-agents**
switch (the agent's Connections → DAM → Platform access); then
`bash "$HOME/scripts/benchmark-isolate.sh" check` names anything else missing
([docs/benchmark.md](docs/benchmark.md) → **Isolation**). Nothing else —
scripts are re-read per run.

## 15.6.6 — 2026-12-14

**Upgrade:** Nothing — scripts are re-read per run.

## 15.6.5 — 2026-12-14

**Upgrade:** Nothing — docs are re-read per run.

## 15.6.4 — 2026-12-11

**Upgrade:** Nothing — docs are re-read per run.

## 15.6.3 — 2026-12-08

**Upgrade:** Nothing — docs are re-read per run.

## 15.6.2 — 2026-12-07

**Upgrade:** Nothing — docs are re-read per run.

## 15.6.1 — 2026-12-07

**Upgrade:** Nothing — docs are re-read per run.

## 15.6.0 — 2026-12-03

**Upgrade:**
1. In `work/CONFIG.md`, rewrite the value `dam` to `public` for `audit_trend`,
   `survey_report`, `benchmark_report`, `health_dashboard` and
   `agent_manifest` (same meaning; a value other than `dam` stays). Idempotent.
2. Tell the operator in chat, in one message: every published page now has
   `public` | `restricted` (named people, `<key>_viewers`) | `private` |
   `off`, with what each means
   ([docs/artifact.md](docs/artifact.md) → **Visibility**), and the new key
   `review_guide`. A missing `review_guide`, `audit_trend`, `survey_report`
   or `benchmark_report` is `public` only for a public repository; for a
   private, internal or unread one it is now `private`. Read the target
   repository's visibility; when it is **private or internal**, say first, in
   bold, with that section's warning, which pages this makes private and
   which stay public by an explicit value, and offer `restricted` or
   `private` for each public one. Write a value only on the operator's
   answer, then apply every key to the kept pages, the ones that now read
   `private` included ([docs/config.md](docs/config.md) → **Changing a
   value**).
3. `work/desk/artifact.id` exists → publish a revision of
   `scripts/desk/page.html` at that id ([docs/desk.md](docs/desk.md) →
   **Publish**, step 3).
4. When the operator sets `review_guide` to `restricted`, `private` or `off`,
   give every guide published before that value now: the guides of PRs with
   no later round publish no more ([docs/artifact.md](docs/artifact.md) →
   **Visibility**, the `guide_visibility` list). The weekly audit does the
   same from then on.

## 15.5.0 — 2026-12-03

**Upgrade:** Nothing — docs are re-read per run. An agent on the Codex harness
reads [docs/harness-codex.md](docs/harness-codex.md).

## 15.4.1 — 2026-12-03

**Upgrade:** `work/desk/artifact.id` exists → publish a revision of `scripts/desk/page.html` at
that id ([docs/desk.md](docs/desk.md) → **Publish**, step 3). No Desk → nothing to do.

## 15.4.0 — 2026-12-01

**Upgrade:** Offer the operator two new off-by-default keys
([docs/config.md](docs/config.md)), and write each to `work/CONFIG.md` only on
their yes:
1. `skip_human_reviewed: enabled` — no first review on a PR that a person
   already reviewed; a re-review trigger still starts one.
2. `rereview_requires_commits: enabled` — a second review only after new
   commits: a trigger at the reviewed head after a description edit, a
   dismissed review or an owed review guide is cleared instead. A
   `guide_label` that no round saw yet still starts a guide round at that
   head.

## 15.3.0 — 2026-11-30

**Upgrade:** Nothing to run. The new optional key `github_verdict` is
`enabled` until the operator sets it (docs/config.md); onboarding does not ask
for it. `github_verdict: disabled` posts every review as a plain COMMENT and
gives the verdict in the chat only. Tell the operator.

## 15.2.3 — 2026-11-27

**Upgrade:**
1. Stop the Desk server once (`pkill -f '[s]cripts/desk/server.mjs'`); the Login item
   `code-guardian-desk` starts it again with the new `data.mjs`. No server runs → nothing to do.
2. `work/desk/artifact.id` exists → publish a revision of `scripts/desk/page.html` at that id
   ([docs/desk.md](docs/desk.md) → **Publish**, step 3).

## 15.2.2 — 2026-11-27

**Upgrade:** Nothing — docs are re-read per run.

## 15.2.1 — 2026-11-27

**Upgrade:** Nothing — docs are re-read per run.

## 15.2.0 — 2026-11-27

**Upgrade:**
1. Stop the Desk server once (`pkill -f '[s]cripts/desk/server.mjs'`); the Login item
   `code-guardian-desk` starts it again with the new `data.mjs`. No server runs → nothing to do.
2. `work/desk/artifact.id` exists → publish a revision of `scripts/desk/page.html` at that id
   ([docs/desk.md](docs/desk.md) → **Publish**, step 3).

## 15.1.3 — 2026-11-27

**Upgrade:** Nothing — docs are re-read per run.

## 15.1.2 — 2026-11-26

**Upgrade:**
1. Stop the Desk server once (`pkill -f '[s]cripts/desk/server.mjs'`); the Login item
   `code-guardian-desk` starts it again with the new `data.mjs` and `server.mjs`. No server runs →
   nothing to do.
2. `work/desk/artifact.id` exists → publish a revision of `scripts/desk/page.html` at that id
   ([docs/desk.md](docs/desk.md) → **Publish**, step 3).

## 15.1.1 — 2026-11-26

**Upgrade:**
1. Stop the Desk server once (`pkill -f '[s]cripts/desk/server.mjs'`); the Login item
   `code-guardian-desk` starts it again with the new `data.mjs`. No server runs → nothing to do.
2. `work/desk/artifact.id` exists → publish a revision of `scripts/desk/page.html` at that id
   ([docs/desk.md](docs/desk.md) → **Publish**, step 3).

## 15.1.0 — 2026-11-26

**Upgrade:**
1. The Desk's server is a Login item now (`kit.yaml` → `startupItems`,
   `code-guardian-desk`): an agent created before 15.1.0 has none. Tell the
   operator once that the platform adds it from the kit, or that they add it
   (command `~/scripts/desk/serve.sh`); nothing else changes until then.
2. Publish the Desk only when the operator asks ([docs/desk.md](docs/desk.md)
   → **Publish**).

## 15.0.3 — 2026-11-26

**Upgrade:** Nothing — docs are re-read per run.

## 15.0.2 — 2026-11-19

**Upgrade:** Nothing — scripts are re-read per run.

## 15.0.1 — 2026-11-19

**Upgrade:** Nothing — docs are re-read per run.

## 15.0.0 — 2026-11-13

**Upgrade:**
1. Delete the schedule `code-guardian-benchmark-monthly` when it exists — the
   benchmark runs only on the operator's request now
   ([docs/benchmark.md](docs/benchmark.md) → **Runs**).
2. Under `benchmark: enabled`, when `work/benchmark/fixture/` holds fixtures and
   no `CORE.json`: run `bash "$HOME/scripts/benchmark-core.sh" migrate
   "$HOME/work/benchmark"` (idempotent) and report each `leak <slug>` line to
   the operator — that fixture stays out of core v1; on the operator's yes
   move it to `fixture/retired/<slug>` ([docs/benchmark.md](docs/benchmark.md) → **Core and adaptive
   set**).
3. Under `benchmark: enabled`, offer the missing keys `benchmark_reference_model`
   (default: this session's model), `benchmark_judge: <a>, <b>` (a judge panel
   of two families), `benchmark_max_parallel` (8) and `benchmark_decision_rule`
   (`cheapest_not_worse`) ([docs/config.md](docs/config.md)); write each only
   on the operator's yes.

## 14.11.0 — 2026-11-09

**Upgrade:** Nothing — docs are re-read per run.

## 14.10.0 — 2026-11-07

**Upgrade:**
1. Write and publish the first public interface card; the weekly audit keeps it
   current after this version ([docs/manifest.md](docs/manifest.md) → **Write,
   check, publish**). No key is needed: a missing `agent_manifest` means `dam`,
   and a failed publish is a `warn` with the card kept in `work/`.
2. Nothing else: `work/PEERS.md` gets its first row only when the operator
   gives a peer's manifest link ([docs/manifest.md](docs/manifest.md) →
   **Peers**).

## 14.9.0 — 2026-11-06

**Upgrade:** Nothing to run. Docs are re-read per run, and the migration
refreshes the harness deny list.

## 14.8.0 — 2026-11-06

**Upgrade:** Nothing — docs are re-read per run.

## 14.7.0 — 2026-11-06

**Upgrade:** Nothing — docs are re-read per run.

## 14.6.0 — 2026-11-06

**Upgrade:** Offer the operator `channel_definition_prs` (off by default): a
roster member's channel ask to change the definition then gets a draft PR on
`definition_repo` ([docs/channel-requests.md](docs/channel-requests.md)).
Write the key only on their yes. A roster member's explicit channel ask for a
definition issue is served under the existing `definition_issues` key.

## 14.5.0 — 2026-11-06

**Upgrade:** Offer the new off-by-default `audit_infographic` key to the
operator: `enabled` posts the weekly audit's *Week in numbers* as one PNG in
the report's Slack thread (needs `slack_notifications: enabled` and a headless
Chrome or Chromium on the pod). Write it to `work/CONFIG.md` only on their yes.

## 14.4.0 — 2026-11-06

**Upgrade:** Nothing to run. A re-review trigger on a reviewed head now
starts a same-SHA re-review when that review was dismissed, and a trigger
cleared with nothing new gets one PR comment per head
([docs/review-bookkeeping.md](docs/review-bookkeeping.md) → **Label
bookkeeping**).

## 14.3.4 — 2026-11-06

**Upgrade:** Nothing — docs are re-read per run.

## 14.3.3 — 2026-11-05

**Upgrade:** Nothing — docs are re-read per run.

## 14.3.2 — 2026-11-04

**Upgrade:** Nothing — docs are re-read per run.

## 14.3.1 — 2026-11-04

**Upgrade:** Nothing to run. The daily brief title names its window as a
date range when the window starts on an earlier day than the post day.

## 14.3.0 — 2026-11-04

**Upgrade:** Nothing to run. A `## Review skills` row can now take the trigger
`issue`: the skill runs only for a PR that names an issue it closes, and is
skipped `no-linked-issue` on every other PR, with no subagent and no cost.
Tell the operator. To save that work on issue-less PRs, change an issue-shaped
row — the bundled `issue-fit` — from `always` to `issue`
(docs/skills.md → **Triggers & file routing**). verify-onboarding now rejects
an unknown trigger value.

## 14.2.0 — 2026-11-03

**Upgrade:** Nothing to run. The new optional key `approve_after_rounds` is off
until the operator sets it (docs/config.md). Tell the operator.

## 14.1.1 — 2026-11-03

**Upgrade:** Nothing — docs are re-read per run.

## 14.1.0 — 2026-10-30

**Upgrade:** Nothing to run. A draft PR that carries `rereview_label` or
`rereview_delta_label` now gets a review — the review only: no guide, progress
status, watch rule, CI triage or Slack message. Tell the operator.

## 14.0.0 — 2026-10-30

**Upgrade:** Nothing to run. An instance whose `work/CONFIG.md` has no
`shepherd_scope` key now sends reviewer nudges only for PRs that need a
person. Tell the operator, and add `shepherd_scope: all` only on their ask
(docs/config.md). Reviews posted before this version owe no guide round.

## 13.2.0 — 2026-10-30

**Upgrade:**
1. Re-register `code-guardian-survey-weekly` when its task text still says
   "read exactly the files it lists", per ONBOARDING Step 6e: create the
   corrected schedule, then `delete_schedule` the old id; keep its name, cron,
   `precheck` and `sessionTitle`. Idempotent — skip a schedule that already
   says "the recommended scope". No survey schedule → nothing to do.

## 13.1.0 — 2026-10-30

**Upgrade:** Nothing — docs are re-read per run. From the next review round,
each PR with a published guide gets its page brought up to date in every
round: the PR, its issue and every review note with its author.

## 13.0.1 — 2026-10-30

**Upgrade:** Nothing to run. The migration refreshes the harness hooks.

## 13.0.0 — 2026-10-30

**Upgrade:** Nothing — docs are re-read per run. At the next heartbeat, each
open PR that carries the `guide_label` gets one guide round.

## 12.11.1 — 2026-10-30

**Upgrade:** Nothing — docs are re-read per run.

## 12.11.0 — 2026-10-30

**Upgrade:** Nothing to run. The next benchmark tick emits `create_fixture`
for the 3 missing complex fixtures (existing fixtures stay simple); the run
after it gives the first sufficiency verdicts per tier. Runs before 12.11.0
show "—" for easy and hard recall. Optional: add the `## Benchmark
sufficiency` table to `work/CONFIG.md` (docs/benchmark.md → **Sufficiency by
tier**); without it the defaults apply.

## 12.10.0 — 2026-10-30

**Upgrade:** Nothing — docs are re-read per run.

## 12.9.0 — 2026-10-29

**Upgrade:** Nothing — docs are re-read per run.

## 12.8.0 — 2026-10-27

**Upgrade:** Nothing — docs are re-read per run.

## 12.7.5 — 2026-10-27

**Upgrade:** Nothing — docs are re-read per run.

## 12.7.4 — 2026-10-27

**Upgrade:** Nothing — docs are re-read per run.

## 12.7.3 — 2026-10-27

**Upgrade:** Nothing — docs are re-read per run.

## 12.7.2 — 2026-10-27

**Upgrade:** Nothing — docs are re-read per run.

## 12.7.1 — 2026-10-27

**Upgrade:** Nothing — docs are re-read per run.

## 12.7.0 — 2026-10-27

**Upgrade:** Nothing — docs are re-read per run.

## 12.6.0 — 2026-10-26

**Upgrade:** Offer the daily brief when `slack_notifications: enabled`
(off by default; a yes writes `daily_brief: enabled` and, when wanted,
`brief_language: <language>` — default English — and does Step 6g). Step 6g
creates `code-guardian-brief-daily` (cron `0 6 * * 1-5`, precheck
`precheck.sh brief`, title `Post the daily brief`, task per ONBOARDING Step 6g)
with `list_schedules` first; a kit-created instance gets it disabled, so only
`toggle_schedule` it **enabled** on a yes. **Operator-only:** the kit is read
at create, so an older instance creates the schedule by hand. Then re-run
`bash "$HOME/scripts/verify-onboarding.sh" --live`.

## 12.5.0 — 2026-10-25

**Upgrade:** Nothing — docs are re-read per run.

## 12.4.0 — 2026-10-25

**Upgrade:** Nothing — docs are re-read per run.

## 12.3.0 — 2026-10-25

**Upgrade:** Under `benchmark: enabled`, when `benchmark_judge` in
`work/CONFIG.md` is missing, `off`, or a name that
`bash "$HOME/scripts/benchmark-judge.sh" check <name>` rejects, offer
`benchmark_judge: auto` to the operator: the agent then picks the judge once
from this host's models and every later run uses that pick
([docs/benchmark.md](docs/benchmark.md) → **Choosing the judge**). A yes
writes the value; the first judged run after it starts a new comparability
window for the judge columns. A model id the host serves stays as it is.

## 12.2.1 — 2026-10-25

**Upgrade:** Nothing — docs are re-read per run.

## 12.2.0 — 2026-10-24

**Upgrade:** Off by default: the bundled `agent-engineering` review skill
checks the definition of an autonomous agent — its instructions, scripts,
manifest and releases. The `## Review skills` row
`| agent-engineering | <definition_repo> | .md,.sh,.yaml,.yml | Agent Engineering |`
in `work/CONFIG.md` enables it; offer it with the other optional features
([docs/persistence.md](docs/persistence.md) → **Definition version &
upgrade**), and only when the reviewed repository holds agent instructions
(a `CLAUDE.md` or `AGENTS.md`) and the table has no `agent-engineering` row.
A yes writes the row.

## 12.1.0 — 2026-10-23

**Upgrade:** Nothing — docs are re-read per run.

## 12.0.0 — 2026-10-23

**Upgrade:** The default `rereview_label` is now `code-guardian:rereview`.
When `work/CONFIG.md` has no `rereview_label` value — no line, or a line with
an empty value — write `- rereview_label: code-guardian-review` in its place
so the instance keeps the label it watches. Idempotent — a line with a value
is left as it is. Every other label key keeps its configured value: tell the
operator in one chat line that the suggested label names now follow
`code-guardian:<name>`
(`code-guardian:rereview`, `code-guardian:delta`, `code-guardian:urgent`,
`code-guardian:automerge`, `code-guardian:fix`, `code-guardian:guide`), and
rename a label only on their word.

## 11.1.1 — 2026-10-23

**Upgrade:** Nothing — docs are re-read per run.

## 11.1.0 — 2026-10-23

**Upgrade:** Off by default: the agent can build one review skill made for
the reviewed repository from a short interview, delivered as a pull request
([docs/tailored-skill.md](docs/tailored-skill.md)). When `work/MEMORY.md` →
`## Review Style` has no `Tailored skill:` line, offer it to the operator in
one chat line; a no records `declined <YYYY-MM-DD>`.

## 11.0.0 — 2026-10-23

**Upgrade:**
1. In `work/CONFIG.md`, delete the `artifact_skill` and `artifact_label`
   lines when present; `verify-onboarding.sh` reports both as unknown keys.
   When `artifact_label` was set, offer the operator `guide_label` with the
   same label: a PR with it gets the review guide whatever the triage
   ([docs/config.md](docs/config.md) → `guide_label`). Tell the operator in one
   chat line that assigning `bot_login` to a PR no longer does anything.
2. Re-register each review heartbeat (`code-guardian-review-active`,
   `code-guardian-review-quiet`, `code-guardian-review-offdays`) whose task
   text still says "handle artifacts_due", per ONBOARDING Step 6a (create the
   corrected schedule, then `delete_schedule` the old id; keep its name, cron,
   `precheck` and `sessionTitle`). Idempotent — skip a schedule that already
   carries the Step 6a text. A schedule left as it is stays correct.
3. `<!-- artifact-dam: … -->` markers stay in the history files: the prune
   deletes that DAM artifact when its PR closes.

## 10.8.1 — 2026-10-23

**Upgrade:** Nothing — docs are re-read per run.

## 10.8.0 — 2026-10-22

**Upgrade:** Add the review guide row — now in the default set — to
`## Review skills` in `work/CONFIG.md` when the table has no `review-guide`
row: `| review-guide | <definition_repo> | always | Human Review Guide |`,
right after the `issue-fit` row (else first). Tell the operator in one chat
line that the guide is public by link and that removing the row turns it off.
Idempotent — a table with the row is left as it is. `work/diagrams/` is
created on the first stored map.

## 10.7.0 — 2026-10-22

**Upgrade:** Nothing — docs are re-read per run, and the next survey pass
republishes the artifact in the new layout. Earlier passes keep their 🟢
counts in their history. With `survey_report_findings: enabled`, the page now
shows security findings: confirm that the artifact's audience may read them
([docs/config.md](docs/config.md) → `survey_report_findings`).

## 10.6.0 — 2026-10-22

**Upgrade:** Nothing — docs are re-read per run. Trial benchmarks now run in
sessions of their own, several at once
([docs/benchmark.md](docs/benchmark.md) → **Trial runs**).

## 10.5.0 — 2026-10-22

**Upgrade:** under `benchmark: enabled`, run
`bash "$HOME/scripts/benchmark-isolate.sh" check repos`; a printed reason is
**operator-only** to fix before the next run — make `work_repo` private
([docs/benchmark.md](docs/benchmark.md) → **Isolation**).

## 10.4.0 — 2026-10-22

**Upgrade:** Nothing — docs are re-read per run.

## 10.3.4 — 2026-10-22

**Upgrade:** Nothing — docs are re-read per run. A benchmark run recorded
before this version on the Copilot harness carries a borrowed Claude Code
`harness_version`; correct it by hand only with the operator's decision.

## 10.3.3 — 2026-10-22

**Upgrade:** Nothing — docs are re-read per run. Every migration and version
check refreshes the harness copies itself ([docs/persistence.md](docs/persistence.md)
→ **Definition version & upgrade** → **Migration** step 3).

## 10.3.2 — 2026-10-22

**Upgrade:** Nothing — docs are re-read per run.

## 10.3.1 — 2026-10-22

**Upgrade:** Nothing — docs are re-read per run.

## 10.3.0 — 2026-10-21

**Upgrade:** Nothing — docs are re-read per run. The monitor sends only the
page kinds; the other kinds stay in the dashboard
([docs/monitor.md](docs/monitor.md) → **The alerts**).

## 10.2.1 — 2026-10-21

**Upgrade:** Nothing — docs are re-read per run.

## 10.2.0 — 2026-10-21

**Upgrade:** Nothing — docs are re-read per run.

## 10.1.0 — 2026-10-20

**Upgrade:** Nothing — docs are re-read per run.

## 10.0.0 — 2026-10-20

**Upgrade:**
1. Offer `monitor_owner` ([docs/config.md](docs/config.md) → **Monitor**): the
   roster login the monitor's alert DMs go to when it is not the
   `escalation_owner`. Unset keeps `escalation_owner`.
2. Re-register `code-guardian-monitor-15m` when its task text still says "the
   escalation DM", per ONBOARDING Step 6f: create the corrected schedule, then
   `delete_schedule` the old id; keep its name, cron, `precheck` and
   `sessionTitle`. Idempotent — skip a schedule that already says "the
   monitor-owner DM".

## 9.11.0 — 2026-10-20

**Upgrade:** With `benchmark: enabled` and `benchmark_judge` set to a model
id, run `bash "$HOME/scripts/benchmark-judge.sh" check "<benchmark_judge>"`
once (no model call). When it prints a reason, tell the operator in one line
that the judge needs a signed-in `claude` CLI (`claude auth login` once, or
`ANTHROPIC_API_KEY`) or a `pi` CLI on the host — **operator-only**
([docs/monitor.md](docs/monitor.md) → `judge_unavailable`).

## 9.10.1 — 2026-10-20

**Upgrade:** Nothing — docs are re-read per run, and pi loads the linked
extension anew in each session.

## 9.10.0 — 2026-10-16

**Upgrade:** Link the pi extension: `bash "$HOME/scripts/harness/pi/install.sh"`
(idempotent; a notice and no change where pi is absent).

## 9.9.0 — 2026-10-16

**Upgrade:** Remove the `review_model` line from `work/CONFIG.md`, if
present. The platform sets the session model now
([docs/config.md](docs/config.md) → **Session model**): leave every
registered schedule's `model` as it is, and tell the operator in one line
that the model of each schedule, and of a dispatched review, is set in the
DAM model settings. Then run
`bash "$HOME/scripts/harness/claude-code/install.sh"` (idempotent; a no-op on
another harness): it rewrites the `[code-guardian]` dispatch rule without
`model`, effective from the next session.

## 9.8.0 — 2026-10-16

**Upgrade:** Nothing to run. With `benchmark_judge` set, the host needs the
`claude` CLI and access to that model. Judge scores of earlier runs show as
"—" in the report: no pinned judge scored them. Until the next benchmark run,
preflight's `benchmark_results` check warns `judge_pinned` on the newest
results file when an earlier judge scored it; that warn needs no action.

## 9.7.0 — 2026-10-16

**Upgrade:** Nothing — docs are re-read per run.

## 9.6.1 — 2026-10-15

**Upgrade:** Nothing — docs are re-read per run.

## 9.6.0 — 2026-10-15

**Upgrade:** Remove the old backup clone, if present: `rm -rf
/dev/shm/cg-work-backup /dev/shm/cg-work-backup.lock`. The next persist
re-seeds its clone in `/var/tmp/cg-work-backup`
([docs/persistence.md](docs/persistence.md) → **Backup & restore**).

## 9.5.4 — 2026-10-14

**Upgrade:** Nothing — docs are re-read per run.

## 9.5.3 — 2026-10-14

**Upgrade:** Nothing — docs are re-read per run.

## 9.5.2 — 2026-10-14

**Upgrade:** Nothing — docs are re-read per run.

## 9.5.1 — 2026-10-14

**Upgrade:** Nothing — docs are re-read per run.

## 9.5.0 — 2026-10-14

**Upgrade:** Nothing — docs are re-read per run.

## 9.4.1 — 2026-10-14

**Upgrade:** Nothing — docs are re-read per run.

## 9.4.0 — 2026-10-14

**Upgrade:** Nothing — docs are re-read per run.

## 9.3.0 — 2026-10-14

**Upgrade:** the default of `review_interval_quiet` is now `15`. No quiet hours
in `work/CONFIG.md` — `active_hours` missing or `00-23`, and `active_days`
missing or `Mon-Sun` → nothing to do. With a window: `review_interval_quiet`
missing → the new default applies; re-register the review schedules per
[ONBOARDING.md](ONBOARDING.md) Step 6a. Set to `60` → offer the operator `15`
in one line: a PR opened in a quiet hour waits up to 15 minutes instead of 60,
an idle tick starts no session, and one gate pass costs about 30 GitHub API
calls. A yes writes `review_interval_quiet: 15` and re-registers the review
schedules per Step 6a; never change the key without the yes. Any other value →
nothing.

## 9.2.2 — 2026-10-14

**Upgrade:** Nothing — docs are re-read per run.

## 9.2.1 — 2026-10-14

**Upgrade:** Nothing — docs are re-read per run.

## 9.2.0 — 2026-10-13

**Upgrade:** in the direct session, run `bash "$HOME/scripts/github-access.sh"`
and show the report to the operator, per `docs/github-access.md` → **After a
connection change**. Its permission gaps are **operator-only**. Offer each new
key that `work/CONFIG.md` lacks: `rereview_delta_label` (a label that requests
a delta re-review) and, with an artifact skill, `artifact_label` (a label that
requests the artifact). Recommend the keys that `triggers.missing` names. A yes
writes the key and creates the label (ONBOARDING Step 4, items 6 and 7).
The next preflight creates `work/GITHUB.json`; no schedule changes.

## 9.1.3 — 2026-10-13

**Upgrade:** Nothing — docs are re-read per run.

## 9.1.2 — 2026-10-13

**Upgrade:** Nothing — docs are re-read per run.

## 9.1.1 — 2026-10-12

**Upgrade:** Nothing — docs are re-read per run.

## 9.1.0 — 2026-10-12

**Upgrade:** Nothing to run: the monitor starts the technical history in
`work/health/` on its next tick and alerts on a GitHub outage
(`github_alert_threshold`, missing = `2`). Offer the operator two off-by-default
features: `monitor_slack_direct: enabled` — the monitor sends its alerts itself
as a templated DM to `escalation_owner`, so they arrive during a model outage
(needs `slack_notifications: enabled`; [docs/monitor.md](docs/monitor.md) →
**Direct delivery**) — and `health_dashboard: dam` — the health dashboard in
the DAM Artifact Library ([docs/health.md](docs/health.md)).

## 9.0.0 — 2026-10-12

**Upgrade:** The review heartbeat no longer reports the stalled-review and
review anomaly alerts; the new monitor schedule does, so register it first:
reconcile the schedules per ONBOARDING Step 6, which adds
`code-guardian-monitor-15m` (Step 6f, enabled, gated by
`precheck.sh monitor`) and changes no other schedule. Then run
`bash "$HOME/scripts/harness/claude-code/install.sh"` (idempotent; a no-op on
another harness): it registers the `PermissionDenied` and `StopFailure` hooks
and the new `[code-guardian]` auto-mode rules, effective from the next
session. `work/.stall-alert-day`, `work/.review-anomaly-seen` and
`work/REVIEW-USAGE.jsonl` stay as they are. The new keys
`model_alert_threshold` and `classifier_alert_threshold` have working
defaults; nothing to ask.

## 8.19.0 — 2026-10-12

**Upgrade:** When `work/CONFIG.md` has `survey: enabled` and `survey_report:
dam` (or no `survey_report` key) and no `survey_report_findings` key, the
survey artifact stays an index of areas and passes — missing means
`disabled`. Offer the operator the question of ONBOARDING Step 4 item 12
(findings on the public artifact) in the direct session, as a message of its
own, and write `- survey_report_findings: enabled` only on a yes. No schedule
changes; the next survey run republishes the page in the chosen form.

## 8.18.3 — 2026-10-12

**Upgrade:** Run `bash "$HOME/scripts/harness/claude-code/install.sh"`
(idempotent; a no-op on another harness): its auto-mode upload rule now names
`work/survey/` and `work/benchmark/` too, effective from the next session. No
schedule changes.

## 8.18.2 — 2026-10-12

**Upgrade:** Nothing — docs are re-read per run.

## 8.18.1 — 2026-10-12

**Upgrade:** Nothing — docs are re-read per run.

## 8.18.0 — 2026-10-09

**Upgrade:** When `work/CONFIG.md` has no `definition_issues` key, the agent
files no more issues on the definition repo — missing means `disabled`. Ask the
operator the question of ONBOARDING Step 4 item 14 in the direct session, as a
message of its own, and write `- definition_issues: enabled` or
`- definition_issues: disabled` from the answer. Then run
`bash "$HOME/scripts/harness/claude-code/install.sh"` (idempotent; a no-op on
another harness): its auto-mode rule for the tracking issue now names
`scripts/definition-issue.sh`, and it registers the `PreToolUse` hook
`guard-definition-issue.sh`, effective from the next session. No schedule
changes.

## 8.17.0 — 2026-10-09

**Upgrade:** Reconcile the schedules per ONBOARDING Step 6: its table now
compares `sessionTitle` too, so each schedule of 6a–6e is re-registered with
the title its step names. Run `bash "$HOME/scripts/harness/claude-code/install.sh"`
(idempotent; a no-op on another harness): its dispatch auto-mode rule now
names the `sessionTitle` and the `rename_session` call.

## 8.16.4 — 2026-10-09

**Upgrade:** Nothing — docs are re-read per run.

## 8.16.3 — 2026-10-09

**Upgrade:** **Operator-only:** a `## Benchmark model prices` row in
`work/CONFIG.md` no longer prices a later version that follows a dash
(`claude-opus-5` does not price `claude-opus-5-5`). When the audit's
production model has no row of its own, add one with its current published
prices ([docs/benchmark.md](docs/benchmark.md) → **Model prices**).

## 8.16.2 — 2026-10-09

**Upgrade:** Nothing — docs are re-read per run.

## 8.16.1 — 2026-10-08

**Upgrade:** Nothing — docs are re-read per run.

## 8.16.0 — 2026-10-08

**Upgrade:** When `work/CONFIG.md` has no `review_model` key, call
`mcp__platform-outbound__list_schedules` and read `spec.model` of the
schedules ONBOARDING Step 6 defines (6a–6e; never a one-time
`code-guardian-review-pr-<n>`, which carries none from before this version).
One shared value → write `- review_model: <value>`; none carries a model →
write `- review_model: default`; different values → write nothing and ask the
operator which model to use. Then reconcile the schedules per ONBOARDING Step
6 (its table now compares `model` too) and tell the operator in chat which
model every schedule runs on. Run
`bash "$HOME/scripts/harness/claude-code/install.sh"` (idempotent; a no-op on
another harness): its dispatch auto-mode rule now names the `model` too.

## 8.15.1 — 2026-10-08

**Upgrade:** Nothing — docs are re-read per run.

## 8.15.0 — 2026-10-08

**Upgrade:** Nothing required — an instance keeps the cadence its
`work/CONFIG.md` sets. The default is now 24/7 at the active interval. When
`active_hours` ≠ `00-23` or `active_days` ≠ `Mon-Sun`, offer the operator the
switch; on a yes, set `active_hours: 00-23` and `active_days: Mon-Sun`, then
reconcile the review heartbeat per ONBOARDING Step 6a, which re-registers
`code-guardian-review-active` and deletes `code-guardian-review-quiet` and
`code-guardian-review-offdays`.

## 8.14.1 — 2026-10-08

**Upgrade:** Nothing — docs are re-read per run.

## 8.14.0 — 2026-10-08

**Upgrade:** Run `bash "$HOME/scripts/harness/claude-code/install.sh"`
(idempotent; a no-op on another harness). It adds the auto-mode rule that lets
a review run start its other PRs with `mcp__platform-outbound__schedule_once`,
effective from the next session. Without that tool on the platform a run keeps
every PR, as before. The new `review_dispatch` key needs no edit: missing means
`enabled`; write `review_dispatch: disabled` to keep every PR in the run that
found it.

## 8.13.0 — 2026-10-08

**Upgrade:** Nothing — docs are re-read per run.

## 8.12.0 — 2026-10-07

**Upgrade:** Nothing required — the review anomaly alert is on at the default
`review_anomaly_factor` of 4 and judges reviews from the first one measured
after the update; set `- review_anomaly_factor: off` in `work/CONFIG.md` to
opt out.

## 8.11.0 — 2026-10-07

**Upgrade:** Nothing — docs are re-read per run.

## 8.10.0 — 2026-10-07

**Upgrade:** Nothing — docs are re-read per run.

## 8.9.1 — 2026-10-06

**Upgrade:** Nothing — the deny list is unchanged.

## 8.9.0 — 2026-10-06

**Upgrade:** Run `bash "$HOME/scripts/harness/claude-code/install.sh"`
(idempotent; a no-op on another harness). It adds the deny list of unused tools
to `~/.claude/settings.json` and installs the `review-skill` subagent type, both
effective from the next session. The `tokens` event now also counts subagent
transcripts: the first weekly audit after the upgrade reports the step in
estimated spend as this accounting change, not as a cost rise.

## 8.8.2 — 2026-10-06

**Upgrade:** Nothing — docs and scripts are re-read per run.

## 8.8.1 — 2026-10-06

**Upgrade:** Nothing — docs and scripts are re-read per run.

## 8.8.0 — 2026-10-05

**Upgrade:** Nothing — docs and scripts are re-read per run. Offer the
operator the off-by-default agent fixes (`docs/agent-fixes.md`): with the
repository admin's consent, `agent_fixes: enabled` plus a human-managed
`agent_fix_label` gives a labeled PR one round in which I fix my own blocking
findings and push to its branch. On a yes, validate or create the label as
ONBOARDING Step 4 item 6 does for the re-review label.

## 8.7.0 — 2026-10-05

**Upgrade:** Nothing — docs and scripts are re-read per run. Offer the
operator the off-by-default auto-merge (`docs/auto-merge.md`): with the
repository admin's consent, `auto_merge: enabled` plus a human-managed
`auto_merge_label` merges a labeled PR that my review approved as a quick
check and that passes every gate. On a yes, validate or create the label as
ONBOARDING Step 4 item 6 does for the re-review label.

## 8.6.0 — 2026-10-05

**Upgrade:** Nothing — docs and scripts are re-read per run. Reviews posted
before this version carry no `triage`, so their PRs keep every nudge until
the next review. Under `slack_notifications: enabled`, offer the operator two
off-by-default keys (`docs/config.md`): `shepherd_scope: needs_human` sends
reviewer nudges only for PRs whose current review needs a person, and
`human_review_paths` names files that always need one.

## 8.5.0 — 2026-10-05

**Upgrade:** Re-register each review heartbeat (`code-guardian-review-active`,
`code-guardian-review-quiet`, `code-guardian-review-offdays`) whose task text
still says "read
docs/review.md and docs/skills.md", per ONBOARDING Step 6 (create the corrected
schedule, then `delete_schedule` the old id; keep its name, cron and
`precheck`). Idempotent — skip a schedule that already carries the Step 6a
text. A schedule left as it is stays correct and reads the two files in full.

## 8.4.0 — 2026-10-05

**Upgrade:** Nothing for this agent — docs are re-read per run. An agent that
already has the bundled `review-remediation` skill installed mirrors
`.agents/skills/review-remediation/` from `definition_repo` again to pick the
change up.

## 8.3.2 — 2026-10-05

**Upgrade:** Nothing — docs are re-read per run.

## 8.3.1 — 2026-10-05

**Upgrade:** Nothing — docs and scripts are re-read per run.

## 8.3.0 — 2026-10-05

**Upgrade:** Re-run `bash "$HOME/scripts/harness/claude-code/install.sh"`
(idempotent) to add the `[code-guardian]` auto-mode rules to
`~/.claude/settings.json`; effective from the next session. **Operator-only:**
remove any hand-written `autoMode` rules that duplicate them.

## 8.2.1 — 2026-10-02

**Upgrade:** Nothing — docs are re-read per run.

## 8.2.0 — 2026-10-01

**Upgrade:** Nothing — docs are re-read per run. Benchmark results written
before this version carry no `effort`; the report compares them only with each
other.

## 8.1.1 — 2026-10-01

**Upgrade:** Nothing — the change is inside the bundled `review-remediation`
skill. An agent that already has it installed mirrors
`.agents/skills/review-remediation/` from `definition_repo` again to pick the
fix up.

## 8.1.0 — 2026-09-30

**Upgrade:** Nothing — docs are re-read per run. History written before this
version carries no `late` flag and counts as not late.

## 8.0.0 — 2026-09-30

**Upgrade:** `urgent_label` changes meaning: an urgent PR whose rapid pass
finds no 🔴 now gets an approval that can unblock its merge, and the full
review dismisses it when its verdict is below `APPROVE`
(`docs/review-urgent.md` → **Urgent PRs**). When `work/CONFIG.md` sets
`urgent_label`, tell the operator this once in chat before the next urgent
review; to keep the old delivery, the operator removes the key. Nothing else
changes — docs and scripts are re-read per run.

## 7.5.1 — 2026-09-29

**Upgrade:** Nothing — docs are re-read per run.

## 7.5.0 — 2026-09-29

**Upgrade:** Nothing — docs are re-read per run.

## 7.4.0 — 2026-09-29

**Upgrade:** GitHub mentions are handled from repository owners, members and
collaborators only (`docs/config.md` → `mention_authors`, missing =
`collaborators`); an account that GitHub does not show as one gets one
permission lookup, so a private organization member with access is still
answered. Handling every account is an opt-in: ask the operator once
whether mentions from other accounts should keep being answered; a yes adds the
key — idempotent, and it writes nothing that is already there:

```bash
C=/home/agent/work/CONFIG.md
grep -q '^- mention_authors:' "$C" || printf -- '- mention_authors: anyone\n' >> "$C"
bash "$HOME/scripts/verify-onboarding.sh"
```

A no, or no answer, writes nothing. Docs and scripts are re-read per run.

## 7.3.2 — 2026-09-28

**Upgrade:** Nothing — docs and scripts are re-read per run.

## 7.3.1 — 2026-09-28

**Upgrade:** Nothing — scripts are re-read per run.

## 7.3.0 — 2026-09-28

**Upgrade:** Nothing — docs and scripts are re-read per run.

## 7.2.0 — 2026-09-28

**Upgrade:** Nothing — docs and scripts are re-read per run.

## 7.1.0 — 2026-09-28

**Upgrade:** Nothing — docs and scripts are re-read per run.

## 7.0.1 — 2026-09-25

**Upgrade:** Nothing — scripts are re-read per run.

## 7.0.0 — 2026-09-25

**Upgrade:** Memory moves to two layers (`docs/preferences.md` → **Two
layers**). Apply these steps in the migration session, before the next review
run — until they are done, every review reads the oversized files. Each step is
idempotent: a file already inside its bound is skipped.

1. `mkdir -p /home/agent/work/memory/archive`.
2. Every `work/memory/*.md` without `scope:` or `paths:` in its front matter
   moves to `work/memory/archive/<same name>`; when that file exists, append
   the source under `## Archived <date> from memory/<name>` and delete the
   source. Then
   rewrite every `→ memory/<name>.md` pointer in `work/MEMORY.md` and in the
   area files to `→ archive/<name>.md`.
3. `work/LESSONS.md` and every area file past its bound (**Weekly memory
   consolidation** step 6) — skip one whose archive already carries today's
   `## Archived <date> from <file>` heading, which marks a partial earlier
   attempt:
   - append its body to the archive — `work/memory/archive/lessons.md` for
     LESSONS.md, `work/memory/archive/<name>.md` for an area file — under
     `## Archived <date> from <file>`;
   - rewrite the file with its rules only, one line each (**Entry form**):
     LESSONS.md keeps its section headings and one line per lesson, the
     symptom and the working approach; an area file keeps its front matter.
     Read the archived copy in `offset`/`limit` pieces, never whole. Entries
     tagged `[from user]` keep their wording in the archive and their rule in
     the file.
4. Verify: `bash "$HOME/scripts/preflight.sh" memory` prints
   `"over_budget": false`. Still over → tell the operator which files remain
   and why.
5. Back up `work/` (`scripts/work-backup.sh persist`).

## 6.1.0 — 2026-09-25

**Upgrade:** Render the weekly trends report again from the weeks on record,
one time. Do not run an audit and do not append a week.

1. `bash "$HOME/scripts/audit-trend.sh" report "$HOME/work/audit" > "$HOME/work/audit/report.html"`.
   No week files in `work/audit/weeks/` = nothing to render; the step is done.
2. Publish `report.html` in place to each surface of `audit_trend` that has a
   marker in `work/audit/TRENDS.md`, as `docs/trends.md` → **Procedure** step 4
   does. A surface without a marker, or `audit_trend: off`, publishes nothing.
   A failed publish is logged; the next weekly audit publishes the report.

## 6.0.0 — 2026-09-24

**Upgrade:** Gist publishing is removed; every artifact and report publishes
to the DAM Artifact Library only (`docs/artifact.md`).

1. Delete each published gist, then its marker line. The markers are
   `<!-- artifact-gist: <id> -->` in `work/reviews/pr-*.md`,
   `<!-- audit-trend-gist: <id> -->` in `work/audit/TRENDS.md`,
   `<!-- survey-gist: <id> -->` in `work/survey/LEDGER.md` and
   `<!-- benchmark-gist: <id> -->` in `work/benchmark/RESULTS.md`. Per id:
   `gh gist delete <id> --yes`; on success or a 404, remove that marker line.
   A different failure (for example a token without the `gist` scope) keeps
   the line, and the ids that remain go to the operator in one chat message
   (**operator-only** to delete). No marker left = step done.
2. In `work/CONFIG.md`, remove the `- artifact_targets:` line, and rewrite
   each value of `audit_trend`, `survey_report` and `benchmark_report` that is
   not `off` to `dam`:

   ```bash
   C="$HOME/work/CONFIG.md"
   sed -i '/^- artifact_targets:/d' "$C"
   sed -i -E '/^- (audit_trend|survey_report|benchmark_report):[[:space:]]*off([[:space:]]|$)/!s/^(- (audit_trend|survey_report|benchmark_report):)[[:space:]]*[^#]*[^#[:space:]]/\1 dam/' "$C"
   ```
3. Run `bash "$HOME/scripts/verify-onboarding.sh"` and apply what it reports.
4. **Operator-only, optional:** the token no longer needs the `gist` scope.

## 5.6.0 — 2026-09-24

**Upgrade:** When `GH_HOST` names a host other than `github.com`, rewrite
every bare `github_repo`, `definition_repo` and `work_repo` value in
`work/CONFIG.md` with its host (`docs/config.md`); a value that already names
its host stays. Then run `bash "$HOME/scripts/verify-onboarding.sh"` and apply
what it reports.

## 5.5.0 — 2026-09-23

**Upgrade:** Nothing — docs are re-read per run.

## 5.4.4 — 2026-09-23

**Upgrade:** Nothing — docs are re-read per run.

## 5.4.3 — 2026-09-23

**Upgrade:** Nothing — docs are re-read per run.

## 5.4.2 — 2026-09-23

**Upgrade:** Nothing — docs are re-read per run.

## 5.4.1 — 2026-09-23

**Upgrade:** Nothing — docs are re-read per run.

## 5.4.0 — 2026-09-22

**Upgrade:** The ready-to-land nudge is new and off by default
([docs/shepherd.md](docs/shepherd.md) → **Ready to land**). With Slack already
enabled, turn it on by adding the key — idempotent, and it writes nothing that
is already there:

```bash
C=/home/agent/work/CONFIG.md
grep -q '^- merge_ready_nudge:' "$C" || printf -- '- merge_ready_nudge: enabled\n' >> "$C"
bash "$HOME/scripts/verify-onboarding.sh"
```

No schedule changes: it rides on the shepherd sweep that already runs.

## 5.3.0 — 2026-09-22

**Upgrade:** The codebase survey is new and off by default
([docs/survey.md](docs/survey.md)). To turn it on, add the keys and register
its schedule — idempotent, and it writes nothing that is already there:

```bash
C=/home/agent/work/CONFIG.md
grep -q '^- survey:' "$C" || printf -- '- survey: enabled\n' >> "$C"
grep -q '^- survey_report:' "$C" || printf -- '- survey_report: gist\n' >> "$C"
bash "$HOME/scripts/verify-onboarding.sh"
```

Then create `code-guardian-survey-weekly` with the cron, `precheck` and `task`
of [ONBOARDING.md](ONBOARDING.md) Step 6e, unless a schedule of that name
already exists. Leaving `survey` unset changes nothing: the mode reports
`nothing_to_do` and the schedule is never registered.

## 5.2.0 — 2026-09-22

**Upgrade:** Nothing — the weekly audit computes the new project-health
figures on its own, and the shepherd starts recording `work/PR-EVENTS.jsonl`
on its next sweep. Weeks already on record render the new columns as `—`; a
repository with no shepherd schedule leaves the human-latency and conflict
figures unmeasured, which the report states.

## 5.1.0 — 2026-09-22

**Upgrade:** CI failure triage is new and off by default
([docs/ci-triage.md](docs/ci-triage.md)). To turn it on, add the key and
confirm the file still validates — idempotent, and it writes nothing that is
already there:

```bash
C=/home/agent/work/CONFIG.md
grep -q '^- ci_triage:' "$C" || printf -- '- ci_triage: enabled\n' >> "$C"
bash "$HOME/scripts/verify-onboarding.sh"
```

No schedule changes: the triage runs inside the review heartbeat that already
fires.

## 5.0.4 — 2026-09-22

**Upgrade:** Nothing — docs are re-read per run.

## 5.0.3 — 2026-09-22

**Upgrade:** Nothing — docs are re-read per run.

## 5.0.2 — 2026-09-22

**Upgrade:** Nothing — docs are re-read per run.

## 5.0.1 — 2026-09-21

**Upgrade:** Nothing — docs are re-read per run.

## 5.0.0 — 2026-09-21

**Upgrade:** The agent reads no environment variables of its own any more. The
target repo comes from `github_repo` alone, and the state backup from the new
`work_repo` key ([docs/config.md](docs/config.md)).

1. Carry both values into `work/CONFIG.md`, while this session's environment
   still holds them — idempotent, and it writes nothing that is already there:

   ```bash
   C=/home/agent/work/CONFIG.md
   add() { grep -q "^- $1:" "$C" || [ -z "$2" ] || printf -- '- %s: %s\n' "$1" "$2" >> "$C"; }
   add github_repo "${GITHUB_REPO:-}"
   add work_repo   "${GITHUB_REPO_WORK:-}"
   bash "$HOME/scripts/verify-onboarding.sh"
   ```

   A `work_repo` that stays missing while backups were running means **every
   backup stops silently**: read the `config-work_repo` and `live-work-repo`
   lines of the verification before going on, and ask the operator for the
   backup repo reference when neither the key nor the old env var holds one.
2. Re-register every schedule whose `task` still ends with "when
   GITHUB_REPO_WORK is set" — `delete_schedule` + `create_schedule` with the
   text of [ONBOARDING.md](ONBOARDING.md) Step 6 (6a–6d), keeping each existing
   name and cron.
3. **Operator-only:** drop the `GITHUB_REPO` and `GITHUB_REPO_WORK` environment
   variables from the agent's platform configuration. Nothing reads them after
   step 1.

## 4.11.0 — 2026-09-21

**Upgrade:** Confirm the weekly audit still fires: list the schedules and, when
`code-guardian-audit-weekly` is registered but disabled, enable it
(`toggle_schedule`) — an instance created from an earlier kit got it disabled.
Nothing else: `kit.yaml` is read only when a new agent is created from the kit.

## 4.10.0 — 2026-09-21

**Upgrade:** Nothing — docs are re-read per run.

## 4.9.1 — 2026-09-20

**Upgrade:** Nothing — docs are re-read per run.

## 4.9.0 — 2026-09-20

**Upgrade:** Nothing — docs are re-read per run.

## 4.8.0 — 2026-09-20

**Upgrade:** Nothing — docs are re-read per run.

## 4.7.1 — 2026-09-18

**Upgrade:** Nothing — docs are re-read per run.

## 4.6.0 — 2026-09-18

**Upgrade:** Nothing — docs are re-read per run. The first audit after this
version measures `stats.artifacts`; earlier weeks stay `—` in the trend. That
audit can also report artifacts as `unlogged`. The artifact step wrote no
`artifact` event before this version. The next audit reads clean.

## 4.5.0 — 2026-09-17

**Upgrade:** Nothing — docs are re-read per run.

## 4.4.0 — 2026-09-17

**Upgrade:** Check the `## Benchmark model prices` table in `work/CONFIG.md`
against the current published per-MTok prices for every model it lists
(`docs/benchmark.md` → **Model prices**) and correct any stale row —
**operator-only**, and worth doing once on crossing this version: the table
prices the whole rendered history, so a wrong row misreports every cost figure
in the weekly trend artifact and the benchmark report by the factor it is off
by. For `claude-opus-5` the current values are `5 | 25 | 0.5 | 6.25`. From this
version the weekly audit measures the table against the platform's own
attributed spend and warns on drift (`docs/audit.md` → task 27), so a later
stale row surfaces by itself.

## 4.3.0 — 2026-09-17

**Upgrade:** When `work/benchmark/results/` holds at least one run, regenerate
and republish the accumulated report so the published copy carries the new
column help: `bash "$HOME/scripts/benchmark-report.sh" "$HOME/work/benchmark" > "$HOME/work/benchmark/report.html"`,
then the publish step of [docs/benchmark.md](docs/benchmark.md) → **Running the
benchmark** (phase 2, step 9). No results yet → nothing to do; the next
benchmark run regenerates the report anyway.

## 4.2.0 — 2026-09-16

**Upgrade:** Nothing — the change is inside the bundled `review-remediation`
skill. An agent that already has it installed mirrors
`.agents/skills/review-remediation/` from `definition_repo` again to pick the
new step up.

## 4.1.0 — 2026-09-16

**Upgrade:** Nothing — docs are re-read per run. To install the bundled
`review-remediation` skill in the agent that answers reviews, mirror
`.agents/skills/review-remediation/` (`SKILL.md` and its `scripts/`) from
`definition_repo` into that agent's skills directory (operator-only; it is not
a review skill and needs no `## Review skills` row).

## 4.0.1 — 2026-09-16

**Upgrade:** Nothing — the change is a documentation pointer.

## 4.0.0 — 2026-09-15

**Upgrade:** give every schedule except the weekly audit the new gate
(`scripts/precheck.sh`), so an idle tick starts no session. A schedule cannot be
changed in place, so each one is re-registered:

1. `mcp__platform-outbound__list_schedules`. Skip any schedule whose
   `spec.precheck` already is `bash "$HOME/scripts/precheck.sh" <its mode>`.
2. For each remaining review schedule (`…-review-active`, `…-review-quiet`,
   `…-review-offdays`), the shepherd sweep and the monthly benchmark:
   `create_schedule` with the **same** `name`, cron (or `rrule` + `timezone`) and
   `sessionMode`, plus that mode's `precheck` and task text from ONBOARDING
   Step 6 — then `delete_schedule` on the old id at once. A name never updates in
   place: until the old id is gone, both fire.
3. The audit stays ungated. An audit schedule that carries a `precheck` is
   re-registered without one (task text: ONBOARDING Step 6c).
4. Nothing in `work/` changes, and `docs/` is re-read per run.
5. The gate only takes effect on an agent runtime that supports `precheck`
   (platform-side, from 2026-09-15). An older runtime stores the field and
   ignores it: every tick still starts a session, which the task text's fallback
   keeps correct, so adopting the version is safe either way. Confirm it works —
   a gated fire logs a `precheck` event whose `run` is a timestamp, not a session
   id — and where it does not, report the runtime upgrade to the operator
   (**operator-only**: the pod is recreated, a new session is not enough).

## 3.28.1 — 2026-09-11

**Upgrade:** Nothing — the change is a CI test.

## 3.28.0 — 2026-09-11

**Upgrade:** Nothing — `scripts/review-pr.sh` creates
`work/REVIEW-LEDGER.jsonl` on the next posted review
([docs/review.md](docs/review.md) → **Review ledger**), and the weekly audit
counts the ledger together with the review history files still on disk.

## 3.27.4 — 2026-09-11

**Upgrade:** Nothing — `scripts/preflight.sh` is re-read per run.

## 3.27.3 — 2026-09-11

**Upgrade:** Nothing — `docs/mentions.md` is re-read per run with mentions due.

## 3.27.2 — 2026-09-09

**Upgrade:** Nothing — `scripts/profile.sh` is re-read per run. The next review
heartbeat rebuilds the profile slice with ADR scope matching restored.

## 3.27.1 — 2026-09-09

**Upgrade:** Nothing — the suite is invoked per validation run.

## 3.27.0 — 2026-09-09

**Upgrade:**
1. The weekly audit now keeps its numbers: it appends one row per week to
   `work/audit/` and republishes an accumulated trend artifact
   ([docs/trends.md](docs/trends.md)). No schedule change — the existing audit
   job performs it as task 32.
2. Offer the operator the `audit_trend` key in `work/CONFIG.md` (surfaces for
   that artifact: `dam` default, `gist`, `gist,dam`, `off`). Missing key = `dam`,
   so nothing must be written to adopt the version.
3. Reconstruct the weeks the review history still covers, once, before the
   first audit of the new version — skip when `work/audit/weeks/` already has
   files:
   `bash "$HOME/scripts/audit-trend.sh" backfill "$HOME/work/audit" "$HOME/work/reviews"`
4. The `est $` columns of both the trend artifact and the benchmark report read
   the `## Benchmark model prices` table in `work/CONFIG.md`. Absent table =
   costs render "—"; offer it to the operator
   ([docs/benchmark.md](docs/benchmark.md) → **Model prices**).

## 3.26.1 — 2026-09-09

**Upgrade:** Nothing — the check runs on GitHub only.

## 3.26.0 — 2026-09-09

**Upgrade:** Nothing — docs are re-read per run.

## 3.25.1 — 2026-09-09

**Upgrade:** Nothing — docs are re-read per run.

## 3.25.0 — 2026-09-09

**Upgrade:** Nothing — docs are re-read per run.

## 3.24.3 — 2026-09-09

**Upgrade:** Nothing — the fix is in `scripts/preflight.sh`, re-read per run.

## 3.24.2 — 2026-09-08

**Upgrade:** Nothing — docs are re-read per run.

## 3.24.1 — 2026-09-08

**Upgrade:** Nothing — docs are re-read per run.

## 3.24.0 — 2026-09-08

**Upgrade:** Nothing — docs are re-read per run.

## 3.23.1 — 2026-09-07

**Upgrade:** Nothing — docs are re-read per run.

## 3.23.0 — 2026-09-07

**Upgrade:** Nothing — docs are re-read per run.

## 3.22.0 — 2026-09-05

**Upgrade:** Nothing — docs are re-read per run.

## 3.21.3 — 2026-09-04

**Upgrade:** Nothing — docs are re-read per run.

## 3.21.2 — 2026-09-04

**Upgrade:** Nothing — docs are re-read per run.

## 3.21.1 — 2026-09-04

**Upgrade:** Nothing — docs are re-read per run.

## 3.21.0 — 2026-09-04

**Upgrade:** Nothing to run. `work/MEMORY.md` now holds one short line per
rule, with the wording in `work/memory/<topic>.md` under `## Detail`
([docs/preferences.md](docs/preferences.md) → **Entry form**); the next audit's
consolidation distills the lines past 120 characters, which the
`memory_budget` check now counts.

## 3.20.1 — 2026-09-04

**Upgrade:** Nothing.

## 3.20.0 — 2026-09-03

**Upgrade:** Nothing required — the next review heartbeat builds
`work/PROFILE.md` (`project_profile`, default `enabled`; `disabled` in
`work/CONFIG.md` turns the repository map off), and the edited harness adapter
takes effect from the next session. To build the profile now:
`bash "$HOME/scripts/profile.sh" generate`. Area-scoped memory files
(`work/memory/<topic>.md`) are created by the memory consolidation as needed.

## 3.19.0 — 2026-09-03

**Upgrade:** Nothing — docs are re-read per run.

## 3.18.0 — 2026-09-03

**Upgrade:** Optional — the review heartbeat gains a second, slower cadence for
quiet hours. Four `work/CONFIG.md` keys drive it: `active_hours` and
`active_days` delimit the active window, `review_interval_active` (default `5`)
is the cadence inside it, `review_interval_quiet` (default `60`) the one
outside. Missing keys change nothing — the instance keeps the single schedule it
already has. To adopt: write the four keys, then re-register the review
schedules per [ONBOARDING.md](ONBOARDING.md) Step 6a, which replaces the one
existing `code-guardian-review-*` schedule with `…-review-active` plus the
`…-review-quiet` / `…-review-offdays` ones the window calls for —
`delete_schedule` the old one in the same step, or both cadences fire. The trade
to state when offering it: a PR opened in a quiet hour waits up to
`review_interval_quiet` minutes, an `urgent_label` one included.

## 3.17.0 — 2026-09-01

**Upgrade:** Nothing — docs are re-read per run. Skills whose trigger lists
overlap now all receive the shared files, so a `work/CONFIG.md`
`## Review skills` table that relied on row order to keep a skill away from an
extension needs that extension removed from its trigger list instead
([docs/skills.md](docs/skills.md) → **Triggers & file routing**);
**operator-only** to change, and the default table has no overlapping lists.

## 3.16.0 — 2026-09-01

**Upgrade:** Nothing — docs are re-read per run.

## 3.15.5 — 2026-09-01

**Upgrade:** Nothing — docs are re-read per run and the new detection is
computed by `scripts/preflight.sh` from live GitHub state.

## 3.15.4 — 2026-09-01

**Upgrade:** Nothing — docs are re-read per run.

## 3.15.3 — 2026-09-01

**Upgrade:** Nothing — the harness hooks are registered by path, so the edited
adapters take effect from the next session; docs are re-read per run.

## 3.15.2 — 2026-08-31

**Upgrade:** Nothing — docs are re-read per run.

## 3.15.1 — 2026-08-17

**Upgrade:** Nothing — the next benchmark run regenerates `report.html` in
place (its published URL is unchanged). To restyle it before then:
`bash "$HOME/scripts/benchmark-report.sh" "$HOME/work/benchmark" > "$HOME/work/benchmark/report.html"`.

## 3.15.0 — 2026-08-17

**Upgrade:**
- Offer the operator the optional `## Benchmark model prices` table in
  `work/CONFIG.md` ([docs/benchmark.md](docs/benchmark.md) → **Model
  prices**) — it enables the benchmark report's `est $` cost column; the
  offer only, never enable unasked.
- **Operator-only:** benchmark runs recorded under 3.14.x delegated
  execution undercounted tokens (subagent usage was not summed). If any
  exist in `work/benchmark/results/`, add one line under the RESULTS.md
  header marking those timestamps' token/cost columns non-comparable
  (same pattern as docs/benchmark.md → **Retiring a fixture set**, step 2);
  check first — the line may already be present.

## 3.14.1 — 2026-08-16

**Upgrade:** Nothing — docs are re-read per run.

## 3.14.0 — 2026-08-16

**Upgrade:** Nothing — scripts and docs are re-read per run. Benchmark
review execution is now delegated to per-phase reviewer subagents
([docs/benchmark.md](docs/benchmark.md) → Phase 1), so a full run fits one
session; the segmented mode remains as the no-subagent fallback. An
in-flight segmented run finishes under the version it started on before
adopting this one.

## 3.13.0 — 2026-08-16

**Upgrade:** Nothing — scripts and docs are re-read per run. A manual
benchmark run may now be segmented one-fixture-per-session
([docs/benchmark.md](docs/benchmark.md) → **Segmented run**); a paused
segmented run is marked by `work/benchmark/.run-notes-<ts>.md`, which gates
scheduled benchmark ticks until it finishes or ages past 7 days.

## 3.12.2 — 2026-08-14

**Upgrade:** Nothing — scripts and docs are re-read per run. A scored
benchmark run now takes `work/benchmark/.run-lock` and keys its phase state
by the run nonce, so two overlapping runs no longer corrupt each other's
measurements; a leftover lock from a crashed run expires after 6 h on its
own.

## 3.12.1 — 2026-08-14

**Upgrade:** Nothing — scripts and docs are re-read per run. A fixture set that
already validated stays valid; the new anchor-spacing check only reports
`manifest_spacing` failures on sets whose defects sit closer than 10 lines
apart in one file, which `benchmark-validate.sh fixture` now names.

## 3.12.0 — 2026-08-14

**Upgrade:** the benchmark now refuses to score a fixture set whose ground
truth leaks into the reviewed inputs, and refuses to record results that
drift from the documented shape. Under `benchmark: enabled`, run
`bash "$HOME/scripts/benchmark-validate.sh" fixture "$HOME/work/benchmark/fixture"/*/`
once: on `FAIL`, that set's scores are invalid — retire and replace it, and
mark the affected RESULTS.md rows non-comparable
(docs/benchmark.md → **Retiring a fixture set**; the retire/replace decision
is **operator-only**). The weekly audit re-checks both gates
(`benchmark_fixtures`, `benchmark_results`). No config keys change.

## 3.11.0 — 2026-08-14

**Upgrade:** adds the optional monthly self-benchmark of review quality, off
by default (docs/benchmark.md). Enable by writing `- benchmark: enabled` (and
optionally `- benchmark_judge: <pinned-model-id>`,
`- benchmark_report: gist`) to `work/CONFIG.md` and registering the
`code-guardian-benchmark-monthly` schedule per ONBOARDING.md Step 6d; the
first scheduled run creates the fixture set. Without the key, nothing
changes.

## 3.10.2 — 2026-08-14

**Upgrade:** Nothing — scripts are re-read per run; the next weekly audit
reclaims leftover clones of past dead sessions on its own.

## 3.10.1 — 2026-08-13

**Upgrade:** Nothing — the mention scan re-reads its query per run. Mentions
newer than a previously capped page become visible on the next heartbeat, and
`work/MENTIONS.md` dedups the ones already handled.

## 3.10.0 — 2026-08-12

**Upgrade:** Nothing — `scripts/lib/toolpath.sh` is sourced per run and builds
its own cache. The hooks pick it up from their next session with no
re-registration (`install.sh` registers paths, and none changed).

## 3.9.0 — 2026-08-12

**Upgrade:** From this version on, a migration crossing an **Upgrade** block
that introduces an off-by-default feature asks the operator once whether to
enable it, instead of silently leaving the key unwritten
([docs/persistence.md](docs/persistence.md) → **Definition version & upgrade**,
step 2). Nothing to run for this version itself — docs are re-read per run.

## 3.8.0 — 2026-08-12

**Upgrade:** Nothing — the lock TTL and the live-holder check live inside
`scripts/preflight.sh`, and existing `in_progress` rows are read unchanged. A
lock already past the old 30-min TTL is re-evaluated against the new one on the
next heartbeat; a review running across the update keeps its PR.

## 3.7.2 — 2026-08-11

**Upgrade:** Nothing — docs are re-read per run.

## 3.7.1 — 2026-08-11

**Upgrade:** The definition update itself deletes the renamed `AGENT.md`. One
step, idempotent: when `work/AGENTS.md` is missing, create it from the template
in [ONBOARDING.md](ONBOARDING.md) Step 3c.

## 3.7.0 — 2026-08-11

**Upgrade:** Run the verification once and apply every `FAIL` line's `fix:`
instruction (idempotent, read-only):

```bash
bash "$HOME/scripts/verify-onboarding.sh" --live
```

If it reports `config-github_repo`, add `- github_repo: <[host/]owner/repo>`
to `work/CONFIG.md` — a scheduled run carries no session exports, so an
instance relying on a session-only `$GITHUB_REPO` stops at pre-flight.

## 3.6.0 — 2026-08-11

**Upgrade:** Nothing — docs are re-read per run.

## 3.5.0 — 2026-08-10

**Upgrade:** Existing instances keep working unchanged — a bare `owner/repo`
reference still resolves to `github.com`. To move any repo onto another GitHub
host, do the following, all idempotent:

1. Authenticate the host — `gh auth login --hostname <host>` (**operator-only**),
   then `gh auth setup-git`.
2. Host-prefix the reference in `work/CONFIG.md` (`github_repo`,
   `definition_repo`, a `## Review skills` source) or in the platform's
   `GITHUB_REPO` / `GITHUB_REPO_WORK` env var: `<host>/<owner>/<repo>`.
3. When the **target** repo's host is not `github.com`, append
   `export GH_HOST=<host>` to `~/.bashrc` if that line is absent, and point
   `origin` at the definition host:
   `git -C "$HOME" remote set-url origin "https://<def-host>/<owner/repo>.git"`.
4. A non-`github.com` target repo drops the `gist` artifact surface
   ([docs/artifact.md](docs/artifact.md)); with `artifact_targets: gist` only,
   the artifact feature turns itself off and the weekly audit reports it. Set
   `artifact_targets: dam` or `artifact_skill: none` to make that explicit.

## 3.4.0 — 2026-08-10

**Upgrade:** Optional, operator-only — the progress signal is off unless asked
for. To enable it on a deployed instance, add `- review_progress: enabled` to
`work/CONFIG.md` (any other value, or the missing key, keeps it off). Nothing
else: the commit-status `context` is the existing `review_marker`, and no state
format changed.

## 3.3.0 — 2026-08-10

**Upgrade:** Nothing — docs are re-read per run. Reviews posted before this
version carry a `findings-json` line without the new `fix` field; re-reviews
parse them as before.

## 3.2.0 — 2026-08-07
**Upgrade:** Nothing — docs are re-read per run.

## 3.1.0 — 2026-08-07

**Upgrade:**
Nothing mandatory — the check runs at onboarding (ONBOARDING Step 7).
Optionally run `bash "$HOME/scripts/verify-onboarding.sh"` once (offline,
read-only) and apply the `fix:` instruction of any `FAIL` line, re-running
until it prints `PASS`.

## 3.0.0 — 2026-08-07

**Upgrade:**
1. Update the shepherd and audit schedule task texts to the current
   ONBOARDING Step 6 wording (6b: nudges are sent first and recorded in the
   ledger immediately after the send; 6c: the agent-side check list is now
   "schedules, memory compliance, nudge integrity, reaction feedback").
   Idempotent — skip a schedule that already matches or does not exist (no
   shepherd schedule when Slack is disabled).
2. Nothing else is mandatory — the mention scan starts with the next review
   heartbeat (`mention_replies` missing = `enabled`) and the
   `work/MENTIONS.md` ledger is created on first use. **operator-only
   (optional):** add `- mention_replies: disabled` to `work/CONFIG.md` to
   turn mention handling off.

## 2.7.0 — 2026-08-05

**Upgrade:**
Nothing for the review-procedure changes — docs are re-read per run.
**operator-only (optional):** enable the bundled `issue-fit` skill by adding
`| issue-fit | <definition_repo> | always | Issue Fit |` to
`work/CONFIG.md → ## Review skills` (row semantics: `docs/skills.md`). New
onboardings get it by default.

## 2.6.0 — 2026-08-05

**Upgrade:**
Nothing — the metric is computed by `preflight.sh` and the report is composed
per docs, both read fresh each run. Weekly-report delivery is unchanged: still
sent to Slack every week under `slack_notifications: enabled`.

## 2.5.2 — 2026-08-03

**Upgrade:**
Nothing — the corrected sentence prescribes no action, and the version check
reads only **Upgrade** blocks.

## 2.5.1 — 2026-08-03

**Upgrade:**
Nothing — `install.sh` already chmods the hook it registers, so 2.5.0 works
either way.

## 2.5.0 — 2026-08-03

**Upgrade:**
1. Run `bash "$HOME/scripts/harness/claude-code/install.sh"` (idempotent) — it
   registers the new `log-review-step.sh` `PostToolUse` hook. **Required:**
   without it the derived `review_step` events are never written, and
   docs/review.md now tells the agent not to log them manually. The audit's
   `harness_adapter` check warns by name until it is registered; effective from
   the next session.
2. No state migration — the events log is append-only and the new events share
   the existing `review_step` shape.

## 2.4.2 — 2026-08-03

**Upgrade:**
The `Stop` hook's new behavior is effective from the next session — no step if
the hook is already registered. If the audit's `harness_adapter` check warns it
is missing, run `bash "$HOME/scripts/harness/claude-code/install.sh"` once
(idempotent).

## 2.4.1 — 2026-07-31

**Changed:**
- `scripts/preflight.sh`: a `work/.stall-alert.lock` directory left behind by a
  run killed inside the claim section suppressed every future stall alert,
  silently and permanently. A lock older than 5 minutes is now removed as stale
  before the claim (the section is a few local commands, so a legitimate holder
  is never that old).
- `scripts/harness/claude-code/enforce-review-completion.sh`: the `Stop` hook
  read only today's UTC event file, so a run that locked a PR before UTC
  midnight and stopped after it escaped enforcement. It now also reads
  yesterday's file — the run-id filter already scopes events to the current
  run, so this only widens the window, never the runs considered.
- Tests: stale/fresh claim-lock cases in `test_stall_alert.sh`,
  midnight-spanning cases in `test_stop_hook.sh`.

**Upgrade:**
Nothing — scripts run from the updated checkout; the `Stop` hook is registered
by path, so no re-registration is needed.

## 2.4.0 — 2026-07-31

**Changed:**
- New harness adapter **`scripts/harness/claude-code/enforce-review-completion.sh`**,
  registered by `install.sh` as a **`Stop` hook**: at end of turn it reads this
  run's own `review_step` events and refuses the stop (exit 2, stderr shown to
  the model) when a PR was `locked` without a later `done` / `aborted <reason>`,
  naming the PRs and the steps still owed. `rapid posted` and `skill:<name>
  done` are explicitly non-terminal, so an urgent PR's rapid pass and a skill's
  "report to the user" can no longer end a run. This makes the existing
  never-end-mid-pipeline invariant enforced rather than merely stated — a stall
  used to leave an `in_progress` lock until the 30-min TTL and a takeover.
  Fires once per turn (`stop_hook_active` guard), makes no GitHub calls and no
  state writes, logs one `review_incomplete` warn, and no-ops on a
  non-deployed instance. Home: docs/review.md → **Completion enforcement**.
- The hook stops each *individual* stall but can't see a **pattern**, so
  preflight gains the **stalled-review rate alert**: it counts `stale
  in_progress lock` takeovers over the last 24 h and, at or above the new
  `stall_alert_threshold` key (missing = `4`; `0`/`off` disables; unparseable
  falls back to `4`), emits `stall_alert: {count, threshold, prs, window_hours,
  per_day_7d}` — **once per UTC day** (`work/.stall-alert-day`, claimed under a
  `mkdir` lock so concurrent heartbeats can't double-send); `per_day_7d` gives
  the per-day trend, so one bad day reads differently from a chronic one. The
  agent reports it after its review work (so the count includes this run): chat
  UI always, plus a DM to `escalation_owner` under `slack_notifications:
  enabled` — never the shared channel, since this is operations, not team news.
  A due alert alone makes a run non-idle. The four days before this change ran
  1 / 6 / 17 / 5 stalls a day, entirely unreported. The alert is a signal, never
  a repair: no lock clearing, no re-review. Home: docs/review.md →
  **Stalled-review rate alert**.
- Audit `harness_adapter` check now verifies **all three** adapter hooks and
  names the missing ones — it passed on a partially-registered instance before,
  so an upgrade that never re-ran `install.sh` went unnoticed.
- Tests: `scripts/tests/test_stop_hook.sh` (12 assertions over the hook's
  terminal-step logic, loop guard and no-op paths), `test_stall_alert.sh`
  (15 assertions — threshold boundary, distinct-PR list, per-day trend, marker
  + released lock, once-per-day dedup, 24 h window edge, stale marker,
  custom/off/garbage threshold values, and that ordinary fresh-lock skips never
  count), plus two `harness_adapter` cases in `test_audit_stats.sh`.

**Upgrade:**
Docs are re-read per run and the default stall threshold needs no
configuration. Two idempotent steps:
1. Re-run `bash "$HOME/scripts/harness/claude-code/install.sh"` (safe to
   re-run; it rewrites only its own hook entries) — the `Stop` hook only exists
   once registered. Effective from the **next** session; the audit's
   `harness_adapter` check warns until then.
2. Optional: to tune or silence the rate alert, set `stall_alert_threshold:
   <n|off>` in `work/CONFIG.md` (missing key = `4`). Slack delivery
   additionally needs the existing `slack_notifications: enabled` +
   `escalation_owner`; without them the alert still reaches the chat UI.

## 2.3.0 — 2026-07-31

**Changed:**
- Weekly audit gains the **`definition_issues`** check: preflight counts open
  issues on `definition_repo` (PRs filtered out) and reports them — `ok` at
  zero, `warn` with numbers + titles otherwise, `warn` when the repo is
  unresolvable or the list unreadable. The agent's own tracking issues
  (`[audit]`, `[channel request]`) wait for the operator; this keeps them
  from being forgotten (e.g. issue #31 sat unnoticed).

**Upgrade:**
Nothing — docs are re-read per run; the check lives in the script.

## 2.2.1 — 2026-07-31

**Changed:**
- docs/review.md Check 1 now states only the working REST form. The rationale
  stays here and in issue #33: the GraphQL `reviewRequests` field of
  `gh pr view --json` intermittently demands `read:org`, which the token
  deliberately lacks (`repo` + `gist`), silently missing review-request
  re-review triggers (9 `tool_failure` events in the 2026-07-31 audit week);
  the REST endpoint (`requested_reviewers`) is what `scripts/preflight.sh`
  has always used, with zero failures on record. The REST switch itself
  shipped in 2.2.0; the trigger gate is unchanged. Fixes #33.

**Upgrade:**
Nothing — docs are re-read per run.

## 2.2.0 — 2026-07-31

**Changed:**
- New optional `work/CONFIG.md` key **`urgent_label`** (missing = off): a
  **human-managed** GitHub label that makes a PR's due reviews jump the queue
  and run **rapid-first** — a fast preliminary review (diff-only, 🔴-critical
  findings only, clearly marked, own `<review_marker>:rapid` dedup marker,
  `event: COMMENT`) posts immediately, then the normal full review follows in
  the same run. Applies to every review kind while the label is present; the
  agent never adds or removes the label, and the label is a delivery modifier,
  never a review trigger. Preflight flags entries `urgent: true` and orders
  them first; a died run resumes via the `RAPID` verdict on the `in_progress`
  lock row. Home: docs/review.md → **Urgent PRs**.
- **PR closed mid-review** (any review, urgent or not): a review finished
  after its PR closed is no longer just discarded — with ≥1 🔴 Critical
  finding the agent files one deduplicated GitHub issue (marker
  `<review_marker>:issue`), linked to the PR and assigned to its author.
  Preflight emits a closed PR whose row is a `RAPID` lock as a review entry
  flagged `closed: true` instead of a prune, so an owed full review survives
  the closure. Home: docs/review.md → **PR closed mid-review**.
- **Review style defaults** (docs/review.md → **Criteria & review style**):
  reviews are concise (1–2 sentences per finding); code is assumed
  agent-written and agent-read — human-readability/structure nits are out of
  scope unless they create real defect risk; 🟢 suggestions only for
  substantial improvements; the summary never repeats inline-comment text
  (inline-carried findings appear as one-liners in `### Findings`).
- **Immediate urgent Slack alert** (`urgent_alerts_due`): when preflight first
  sees an urgent-labeled PR (no `urgent-announced` marker in its history file)
  and `slack_notifications: enabled`, the agent posts one alert to the shared
  channel **before any other run work** — mentioning roster members (filtered
  to online when a presence lookup is available this session, otherwise all;
  never anyone outside `work/DEVELOPERS.md`). Marker write before send; once
  per PR. Home: docs/review.md → **Urgent PRs**.
- **`findings-json`**: every posted full review now carries a one-line
  machine-readable copy of its `### Findings` (status/severity/file/line/
  inline/summary per finding) in a hidden HTML comment above the dedup marker
  — authors are agents too; re-reviews match deltas against it (text-parse
  fallback for older reviews). Home: docs/review.md → **Summary body format**.
- **Findings-acceptance metric**: audit `stats` gains
  `findings: {fixed, still_present}` counted from this week's re-review
  bullets; the report shows `fixed/(fixed+still)` and task 26 judges it
  (memory consolidation renumbered to task 27).
- **Deterministic test suite + CI**: `scripts/tests/` (offline stub tests for
  `preflight.sh` — fake `gh`/`curl`, sandboxed `work/`; `bash
  scripts/tests/run.sh`) and `.github/workflows/ci.yml` (syntax, tests,
  VERSION↔CHANGELOG consistency, doc-link resolution on every PR) — §9's
  validation sweep, mechanized. `.github/` joins the `.gitignore` allowlist
  and the definition-PR path list; self-modification.md §9 now requires the
  test run, and a `preflight.sh` behavior change updates its test case in the
  same PR.
- Fixes: `iso2epoch`'s BSD fallback now parses the trailing `Z` as UTC
  (`date -j -u`) — lock ages were computed with a timezone skew on macOS dev
  machines (the GNU pod path was always correct). Check 1 in docs/review.md
  now uses the REST PR endpoint (`requested` field) — the branch form of the
  GraphQL `reviewRequests` fix tracked in issue #33.
- Consolidation pass (behavior unchanged): skills.md trust-boundary paragraph,
  audit.md task-4 check list, review.md self-check, and README's heartbeat
  overview deduplicated down to their single homes.

**Upgrade:**
Docs are re-read per run. Optional: to enable urgent handling, add
`urgent_label: <label>` to `work/CONFIG.md` (create the label on the target
repo if missing) — a missing key keeps the feature off; urgent Slack alerts
need nothing beyond the existing `slack_notifications: enabled` + roster.

## 2.1.0 — 2026-07-30

**Changed:**
- `scripts/preflight.sh`: **bug fix** — the `## Review skills` table was read
  with an unbounded `sed` range, so every table *after* it in `work/CONFIG.md`
  (e.g. `## Watch rules`) was parsed as skill rows; the phantom skills reported
  `install-failed` on every review run and in the weekly `skill_*` checks. Both
  call sites now use one `cfg_table <heading>` helper that stops at the next
  `## ` heading.
- Audit gains a **failure diagnosis** pass: preflight groups **every `level:
  error` event** of the past week — failed tool calls, skill installs, sends, API
  decisions — into `failures[]` signatures (`event`/`tool`/`error`, volatile bits
  normalized, each dated `first`/`last`), and the agent diagnoses every one:
  cause + fix per signature, classified environment / agent mistake / definition
  bug, with a deduplicated `[audit]` tracking issue on `definition_repo` for the
  last kind (docs/audit.md task 3). The issue is the audit's only GitHub write.
  Counting errors was never enough — nothing asked *why*.
- Audit gains two precondition checks: `token_scopes` (asserts the scopes the
  scheduled runs actually need — a missing one is operator-only and breaks PR
  state/posting or artifact publishing) and `cli_deps` (required commands
  present). Scopes are specified in one place only: README → **Token scopes**.
- ONBOARDING Step 0 verifies both at setup, and records that OS packages cannot
  be installed on the pod — `awk`, `diff`, and a login-shell `python3` are
  deliberately not required by this definition.
- New runtime state file `work/LESSONS.md` — verified environment facts and
  recurring failure modes, read in review runs (CLAUDE.md step 2), written when a
  root cause is reproduced. Third memory route in
  [docs/preferences.md](docs/preferences.md) → **Operational lessons**; seeded by
  ONBOARDING Step 3b.
- New `work/CONFIG.md` key **`definition_branch`** (missing = `main`): the branch
  of `definition_repo` **an instance runs from** — its update source and the branch
  `/home/agent` is kept on, so a deployment can follow something other than `main`.
  The `definition_version` check warns when the checkout sits elsewhere. A per-agent
  deployment choice only: `main` remains the repository's development branch, the
  base of every definition PR, and the owner of the changelog. Home:
  docs/persistence.md → **Tracked branch**; onboarding derives it from the runbook
  URL.
- **CHANGELOG is append-only, per entry** (docs/self-modification.md §12): a
  branch may keep editing **its own** not-yet-released entry across commits, but
  every older entry already on `main` is immutable — even from a branch — and once
  an entry reaches `main` nothing about it ever changes again; corrections are new
  entries. This *replaces* the previous rule that had an overtaken branch re-date
  the entry which overtook it; an overtaken branch now re-numbers and re-dates
  **its own** pending entry instead.

**Upgrade:**
Docs are re-read per run and the parse fix lives in the script; an instance that
saw phantom `install-failed` skills (one per non-skill CONFIG table row) stops
seeing them. Two idempotent state steps:
1. If `work/LESSONS.md` is missing, create it from the ONBOARDING Step 3b template
   (an existing file is never overwritten — it holds diagnoses that aren't
   reconstructable).
2. If `work/CONFIG.md` has no `definition_branch:` key, append it with the branch
   the checkout is currently on (`git -C /home/agent rev-parse --abbrev-ref HEAD`,
   or `main` when that is detached/unavailable) — recording the status quo, never
   switching branches as part of the upgrade.

## 2.0.0 — 2026-07-29

**Changed:**
- `work/` is now a **plain data directory (no `.git`)**. Backup to
  `$GITHUB_REPO_WORK` moved to the new `scripts/work-backup.sh`
  (`persist` | `restore`), which runs entirely inside a disposable `/dev/shm`
  tmpfs clone — the shared virtiofs/NFS volume is never git-mutated, eliminating
  the `Stale file handle` (ESTALE) + `.nfs*` silly-rename corruption from
  concurrent runs. Nothing authoritative lives on tmpfs (re-seeded from the
  remote every call; robust to pod restart). Concurrency is resolved at the
  remote with an in-run push retry, so reviews still run fully in parallel — no
  run-lock. Only the persist step itself is serialized within the pod
  (concurrent sessions share the clone): a mkdir lock next to the clone,
  lock-or-skip with a stale-lock TTL — a skipped persist is safe, `work/` stays
  the source of truth and the next run backs it up.
- `restore` filters `.nfs*` junk a pre-2.0.0 layout may have committed to the
  backup remote; a new `nfs_junk` audit check counts `.nfs*` files under
  `work/` (docs/audit.md).
- Onboarding provisions `work/` as a data dir and restores via
  `work-backup.sh restore`; all end-of-run "commit & push" steps
  (CLAUDE.md review/shepherd/audit, docs) now call `work-backup.sh persist`;
  the preflight `work_repo` audit check asserts the no-`.git` invariant;
  persistence.md / README.md updated to the new model.

**Upgrade:**
1. If `$GITHUB_REPO_WORK` is set **and** `work/.git` exists (pre-2.0.0 layout):
   back up once with `bash "$HOME/scripts/work-backup.sh" persist`, then remove
   the on-volume git dir — `rm -rf /home/agent/work/.git` (best-effort; leftover
   `.nfs*` held open by another pod can be left in place). The `work/` **data
   files are untouched** and remain the source of truth; any commits in the old
   `work/.git` that never reached the remote are intentionally discarded as
   history — the current files are what the first new persist backs up.
2. The ONBOARDING Step 6 task texts changed (the closing "commit & push work/"
   became "back up work/ (`scripts/work-backup.sh persist`)"). For each
   registered schedule whose task text still says "commit & push work/",
   re-register it with the Step 6 text — `delete_schedule` + `create_schedule`,
   keeping the existing name and cron. Schedules already carrying the new text
   are left alone.
3. Thereafter every run's persist uses the tmpfs clone automatically (CLAUDE.md
   run sequences). Nothing else — docs and scripts are re-read per run.

## 1.7.0 — 2026-07-29

**Changed:**
- **Channel-refused change requests are now recorded**: a config/definition/
  schedule/behavior change asked via a connected channel is still refused,
  but the agent automatically files a tracking issue on the definition repo
  (title `[channel request] <short ask>`; deduped against open issues;
  best-effort — a failed creation is logged, the decline stands) and links
  it in the decline reply. The sole definition-repo write a channel may
  trigger (CLAUDE.md → **Instruction sources & trust boundary**).
- Changelog authoring rules tightened (docs/self-modification.md §12):
  versions are **strictly sequential** (exactly one bump from the newest
  entry, entries land only on top, dates never decrease down the file —
  an entry overtaken by another release is re-dated at merge time), and
  blocks are **honest, possibly empty** — `Nothing — <reason>` in
  **Changed** is valid when a release changes no behavior; fabricated
  content is not.

**Upgrade:**
Nothing — docs are re-read per run.

## 1.6.0 — 2026-07-29

**Changed:**
- New `work/CONFIG.md` key **`rereview_trigger`** (`label` | `review-request`
  | `both`; missing = `label`, the historical behavior): re-reviews can now
  also be requested natively via GitHub's "Re-request review" on the bot (a
  pending review request for `bot_login`). Zero extra API cost —
  `requested_reviewers` is already in preflight's open-PR list call. A served
  request clears itself when the review posts; a same-SHA request is cleared
  by the cleanup step. Needs `bot_login` (and the bot as a repo collaborator
  to be requestable); `bot_login` missing → label-only with one log line.
- `label_cleanups_due` entries are now objects `{number, label, request}`
  naming the trigger(s) to clear (docs/review.md → **Label bookkeeping**);
  Check 1 / Check 2 verify the live trigger (`labels` + `reviewRequests`)
  instead of the label alone.

**Upgrade:**
Nothing — docs are re-read per run and the gate stays label-only until the
operator sets `rereview_trigger: review-request` (or `both`) in
`work/CONFIG.md` (operator-only, direct session).

## 1.5.0 — 2026-07-29

**Changed:**
- Instance-local **watch rules**: an optional `## Watch rules` table in
  `work/CONFIG.md` ("when a PR does X, give a heads-up in Y"), evaluated
  during each PR's review against the already-fetched diff — or against a
  configured review skill's section used as the detection signal — deduped
  per PR+rule via a `<!-- watch-sent: <id> -->` marker in the history file,
  write-before-send. Delivery targets are a closed, vetted set: `chat` ·
  `slack[:<chat-id>]` (gated by `slack_notifications: enabled`) ·
  `pr-comment`; comma-separated per rule, new types only via definition PR.
  New home: docs/watches.md; one-line hooks in CLAUDE.md, docs/review.md,
  docs/skills.md. Keeps team-specific triggers, channels, and wording out of
  the public definition repo — rules are private runtime state.

**Upgrade:**
- Nothing required — a missing/empty table means no watches. To add one, the
  operator asks in the direct session; the agent appends the row to
  `work/CONFIG.md` → `## Watch rules` (format in docs/watches.md). Cost: no
  new schedules or API calls — evaluation reuses the review's diff; one
  delivery per matched PR per target.

## 1.4.0 — 2026-07-28

**Changed:**
- `scripts/harness/claude-code/log-tool-event.sh`: `tool_failure` events now
  capture the fullest error context available (falling back through
  `tool_response` → error/stderr/stdout fields → the raw payload) so a failed
  call is never logged as bare `null` (docs/logging.md).
- `scripts/preflight.sh`: emits a once-per-restart `pod_boot` warn event via an
  ephemeral `/tmp` sentinel, making pod restarts (previously invisible)
  diagnosable (docs/logging.md).
- `docs/review.md` → **Error handling**: a transient tool failure (context
  fetch, clone, skill, post) is retried once; still failing → abort the PR
  **releasing its lock** (as a Check 2 failure), never leaving an
  `in_progress` lock behind, never retrying a call more than once. New
  CLAUDE.md invariant + review-run self-check line.

**Upgrade:** Nothing — the hook command path is unchanged, so the richer
`tool_failure` capture applies automatically from the next session; preflight
and docs are re-read per run.

## 1.3.0 — 2026-07-28

**Changed:**
- Unified structured logging (new home: `docs/logging.md`): all diagnostic
  events go to `work/logs/events-YYYY-MM-DD.jsonl` (`ts`/`run`/`job`/`level`/
  `event`/`msg`) via the new harness-agnostic `scripts/log.sh`. Preflight now
  logs a per-run heartbeat summary and its previously silent errors (API
  decision sites, skill installs); the new Claude Code harness adapter
  (`scripts/harness/claude-code/`, detected via `CLAUDECODE=1`, replaceable
  per-harness) auto-captures every failed tool call through
  `PostToolUseFailure`/`PostToolUse` hooks. New `log_level` config key
  (`info` default | `debug`); replaces `review_progress_log` — review
  milestones are now always-on `review_step` events. A `SessionEnd` hook
  additionally logs one `tokens` event per run (per-job API usage summed
  from the session transcript); the audit aggregates weekly totals into
  `stats.tokens` and the report.
- The weekly audit triages the events log (`events_errors` +
  `recurring_errors` checks, `log_events` stats, harness-adapter check; the
  report surfaces recurring/severe errors) and performs the log retention
  cleanup: events files older than 14 days deleted (weekly cadence → files
  are 14–21 days old when removed), `HEARTBEAT.log`/`SHEPHERD.log` trimmed
  in place to 14 days, `AUDIT.log` exempt.

**Upgrade:**
1. Run `bash "$HOME/scripts/harness/claude-code/install.sh"` (idempotent;
   prints a notice and exits on non-Claude-Code harnesses; hooks take effect
   from the next session).
2. In `work/CONFIG.md`: remove the `review_progress_log` key if present
   (replaced by `log_level`; if it was `enabled` and you want the extra
   detail, set `log_level: debug`). Delete `work/REVIEW-DEBUG.log` if
   present.
3. Nothing else — `work/logs/` is created on first write.
## 1.2.0 — 2026-07-27

**Changed:**
- Visual PR artifacts can dual-publish: a new `artifact_targets` config key
  (default `gist`; `gist,dam`) publishes the one on-disk HTML to a secret
  gist and/or the platform's DAM Artifact Library. DAM is best-effort behind
  the owner's experimental MCP flag — listed-but-unavailable logs and skips,
  never failing the run; pruning cleans up both surfaces
  (docs/artifact.md, docs/review.md → **Pruning**). Tracking files gain an
  `<!-- artifact-dam: <id> -->` marker alongside the gist marker; preflight
  reads both for prune ids and the `retry_unassign` idempotency guard.

**Upgrade:**
- Nothing required — `artifact_targets` missing = `gist`, the prior behavior.
  To opt this instance into the DAM surface, set `artifact_targets: gist,dam`
  in `work/CONFIG.md` (operator, in the direct session); DAM publishing then
  activates automatically whenever the artifact-library MCP tools are present.

## 1.1.1 — 2026-07-27

**Changed:**
- Trust boundary sharpened: channel/PR requests may only ever result in
  `work/` (runtime-state) writes and normal review output on the target
  repo — never any change to the definition repo (CLAUDE.md →
  **Instruction sources & trust boundary**).

**Upgrade:**
- Nothing — docs are re-read per run.

## 1.1.0 — 2026-07-27

**Changed:**
- Anyone in the connected channel can request a review of a specific PR —
  equivalent to adding the re-review label, including killing a stuck
  (stale-locked) review and re-running it (docs/review.md →
  **Slack-requested review**).

**Upgrade:**
- Nothing — docs are re-read per run.

## 1.0.0 — 2026-07-27

**Changed:**
- Versioning introduced: `VERSION`, this changelog, the check + migration
  procedure (docs/persistence.md), authoring rules
  (docs/self-modification.md §12), `work/VERSION` at ONBOARDING Step 7, and
  the weekly audit's `definition_version` drift check.

**Upgrade:**
- Nothing to apply — the check serving this migration just records the
  version (writes `work/VERSION`).

---

## Pre-versioning history (informative)

Definition PRs merged before versioning existed, with what a deployed
instance had to do — kept for operators updating very old instances. All
steps are idempotent; apply only what is missing, newest last:

- **PR #16 — deterministic preflight, split docs, dual schedules.** Entry
  commands of the schedules changed to `bash "$HOME/scripts/preflight.sh"
  <mode>`; re-register the review + shepherd schedules per ONBOARDING Step 6
  if they still use the old task text.
- **PR #17 — weekly audit (third run type).** Create the
  `code-guardian-audit-weekly` schedule per ONBOARDING Step 6c if missing.
  `work/CONFIG.md` needs no change (missing `audit_report` = `enabled`).
- **PR #19 — instruction-source trust boundary.** Nothing to configure.
  Recommended: re-state the channel-command policy once in the direct
  session so it also lands in `work/MEMORY.md`.
- **PR #20 — mid-pipeline stall fix + `review_progress_log`.** Nothing —
  the guardrail applies on the next run; the config key is opt-in
  (missing = `disabled`).
- **PR #21 — observed insights + weekly memory consolidation.** Nothing —
  docs are re-read per run; `MEMORY.md` gains its section on first insight.
- **PR #22 — untracked `work/` seeds.** Nothing — updating the definition
  checkout suffices; existing runtime files are preserved.
