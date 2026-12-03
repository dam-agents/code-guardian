# Runtime configuration — `work/CONFIG.md`

Read this file when a run has no preflight `config` object (the manual
fallback), when the operator asks to change or explain a value, or when a
definition change adds a key ([self-modification.md](self-modification.md) §2).

**This definition is project-agnostic.** Every instance-specific value lives in
`work/CONFIG.md`, created at onboarding (ONBOARDING Step 4). Each key is one
`- <key>: <value>` bullet parsed by the `cfg()` reader below (surrounding
backticks or quotes and trailing `#` comments are stripped); the rest of the
file is prose the runtime ignores. `bash "$HOME/scripts/verify-onboarding.sh"
[--live]` verifies structure and connectivity (ONBOARDING Step 7).

**Every repo reference — `github_repo`, `definition_repo`, `work_repo`, a skill
source — is `[<host>/]<owner>/<repo>`.** Three segments name the GitHub host
(`github.example.com/acme/widgets`), two use the ambient default (`$GH_HOST`,
else `github.com`). Target, definition, skills and work backup may each sit
on a different host. While any host is not `github.com`, write every
reference with its host, `github.com/…` included (`verify-onboarding.sh`
checks it). `GH_HOST` is exported to the **target** host; cross-host calls
pass `--hostname` (`gh api`) or `[HOST/]OWNER/REPO`
(`gh pr`/`gh issue`/`gh label -R`).

Runs read every key below from the worklist's `config` object
([worklist.md](worklist.md) → **The pre-flight contract**); the reader below
is for the manual fallback and the direct session.

## Keys

**Session model** — no key. The platform sets the model of every session: on
DAM the agent's model settings and each schedule's `model`, set by the
operator. The agent never chooses a session's model: it carries a registered
schedule's `model` unchanged when ONBOARDING Step 6 re-creates that schedule,
and gives the benchmark's sub-agents and trial sessions its own session's
model unless the operator names another ([benchmark.md](benchmark.md) →
**Isolation**, **Trial runs**). The benchmark judge's model is the one
exception (`benchmark_judge`).

### Identity & repositories

- **`github_repo`** — the target-repo reference, written at onboarding.
  **Required**: a missing key stops every run at pre-flight unless the
  last-resort `gh repo view` resolves one.
- **`work_repo`** — the repo that backs `work/` up
  ([persistence.md](persistence.md)). **Missing = local-only persistence**:
  `scripts/work-backup.sh` is a no-op. Onboarding writes it first, before a
  restore can run (ONBOARDING Step 3a).
- **`definition_repo`** — the repo this definition was installed from
  (fork-aware): outer-repo `origin`, target of definition PRs, review-footer
  link. Written at onboarding; missing → `git -C "$HOME" remote get-url origin`.
- **`definition_branch`** — the branch of `definition_repo` this instance runs
  from ([persistence.md](persistence.md) → **Tracked branch**). **Missing =
  `main`.** Operator-only to change.
- **`bot_login`** — the GitHub account people mention and request for this
  agent; the token may post as another login, such as a GitHub App
  ([github-access.md](github-access.md)). **Required.** Missing → the
  `review-request` trigger and mention handling are off.
- **`bot_display_name`** — signature name (default `Code Guardian`). Cosmetic
  only, never used for dedup.
- **`review_marker`** — prefix of the hidden dedup marker
  `<!-- <review_marker> headRefOid=<full-sha> -->` in every posted review.
  **Required, and immutable once the first review is posted** — a later change
  request is refused with the reason.

### Review triggers & delivery

- **`rereview_label`** — the label a human adds to request a **complete**
  re-review (default `code-guardian:rereview`); the other triggers get a delta
  re-review ([review-rereview.md](review-rereview.md) → **Re-review output**).
  First reviews never need it, except on a draft
  ([worklist.md](worklist.md) → **The pre-flight contract**). The agent
  removes it once served. New commits without a trigger flip the tracking row
  to `awaiting_label`.
- **`rereview_trigger`** — what requests a re-review: `label` |
  `review-request` (a pending GitHub review request for `bot_login`) | `both`.
  **Missing = `label`.** `review-request` needs `bot_login` as a user account
  that is a repo collaborator — GitHub cannot request a review from an App;
  `bot_login` missing or an App → label-only with one log line. A served
  review request clears itself when the review posts.
- **`rereview_delta_label`** — the label a human adds to request a **delta**
  re-review: the changes since the last review. **Missing = off.** It works
  with every `rereview_trigger` value and every token, so it is the delta
  trigger of a GitHub App `bot_login` ([github-access.md](github-access.md) →
  **Triggers by identity**). The agent removes it once served. With
  `rereview_label` also on the PR, the re-review is complete.
- **`urgent_label`** — a **human-managed** label marking a PR urgent; the agent
  never adds or removes it. Its due reviews jump the queue and run
  **rapid-first** (review-urgent.md → **Urgent PRs**). **Missing = off.** Not
  a review trigger.
- **`review_progress`** — `enabled` | `disabled`. **Missing = `disabled`.**
  Publishes each review's progress as a check run or a commit status on the
  reviewed SHA (`context` = `review_marker`); best-effort
  (review-bookkeeping.md → **Progress signal on GitHub**).
- **`approve_after_rounds`** — a positive integer N. **Missing = off.** From the
  N-th review round of a PR on, no open 🔴 → `APPROVE`, its 🟡 still listed
  ([finding-form.md](finding-form.md) → **The approval bar**). A round is one
  posted review of this agent on the PR; the urgent rapid pass is not a round.
  🔴 still blocks; auto-merge still needs no open 🟡 ([auto-merge.md](auto-merge.md)).
- **`skip_human_reviewed`** — `enabled` | `disabled`. **Missing = `disabled`.**
  `enabled` gives no first review to a PR that a person already reviewed: a
  submitted review without this agent's marker, from an account that is not a
  bot and not the PR author. A re-review trigger on the PR (the label, a review
  request, the delta label) still starts the review
  ([worklist.md](worklist.md) → **The pre-flight contract**).
- **`rereview_requires_commits`** — `enabled` | `disabled`. **Missing =
  `disabled`.** `enabled` re-reviews only after new commits, with one
  exception: a `guide_label` that no round saw yet still starts a guide round
  at the reviewed SHA. Any other trigger at the reviewed SHA is cleared, also
  after a description edit or a dismissed review
  ([review-bookkeeping.md](review-bookkeeping.md) → **Label bookkeeping**),
  and a review guide that a round did not publish starts no second round at
  that head and holds no shepherd nudge; the next round at new commits builds
  it ([artifact.md](artifact.md) → **Review guide**).
- **`github_verdict`** — `enabled` | `disabled`. **Missing = `enabled`.**
  Onboarding does not ask for it; the operator sets it in the direct session.
  `disabled` posts every review as a plain GitHub `COMMENT` — never an approval
  or a change request — with no verdict emoji, no `### Verdict` section, no
  verdict note, no verdict in the progress signal, a re-review's `Previous HEAD`
  line or a stale-approval dismissal message, and no approval sentence in a rapid
  review; the verdict goes to the chat report only. The verdict itself,
  the tracking row and auto-merge's check are unchanged
  ([finding-form.md](finding-form.md) → **The approval bar**), so every
  approval on GitHub comes from a person.
- **`ci_triage`** — `enabled` | `disabled`. **Missing = `disabled`.** After a
  review posts, a failing check on the reviewed SHA gets one comment naming the
  probable cause and the smallest fix ([ci-triage.md](ci-triage.md)).
- **`review_dispatch`** — `enabled` | `disabled`. **Missing = `enabled`.** A
  review run with several PRs keeps its first and starts every other in a
  one-time session of its own ([worklist.md](worklist.md) → **Dispatch**).
  `disabled` keeps every PR in the run that found it.
- **`session_awareness`** — `enabled` | `disabled`. **Missing = `enabled`.**
  The scripts read the platform's list of this agent's sessions and signal a
  review session whose PR got a new HEAD ([sessions.md](sessions.md)).
  `disabled`, or a platform without the tools, keeps the event-based rules.
- **`mention_replies`** — `enabled` | `disabled`. **Missing = `enabled`.**
  GitHub comments addressed to the bot are answered, their review feedback
  recorded, and review requests in them served ([mentions.md](mentions.md)).
  Needs `bot_login`.
- **`mention_authors`** — whose GitHub mentions are handled: `collaborators`
  (`author_association` `OWNER`, `MEMBER` or `COLLABORATOR`) | `anyone`.
  **Missing = `collaborators`**; any other value reads as `collaborators`.
  GitHub reads a private organization member as `CONTRIBUTOR` or `NONE` when
  the token cannot see the membership, so an author the association leaves out
  gets one `repos/<repo>/collaborators/<login>/permission` GET per run:
  `triage` or more admits, `read` admits on a private repository only.
  Preflight logs the count it left out.

### Skills, review guide, watches

- **`## Review skills` table** — the per-PR review skills ([skills.md](skills.md)).
  Missing or empty → no review skills run (log once). The **trigger** cell is
  `always`, `issue` (only a PR that names an issue it closes, else skipped
  `no-linked-issue`) or an extension list (`.ts,.js`); verify-onboarding
  rejects any other value. A guide skill — the bundled `review-guide`, in the
  default set — builds and keeps current a visual page for the human reviewer
  of a `needs-human` PR, published to the DAM Artifact Library
  ([skills.md](skills.md) → **Guide skills**, [artifact.md](artifact.md) → **Review guide**).
- **`review_guide`** — who opens the review guide page: `public` |
  `restricted` | `private` | `off`. **Missing = `public` for a public repository, else `private`** (artifact.md → **Visibility**). `off` runs no guide
  skill and starts no guide round. What each value means, and the warning for
  a private repository: [artifact.md](artifact.md) → **Visibility**.
- **`<publish key>_viewers`** — for each publish key under `restricted`
  (`review_guide_viewers`, `audit_trend_viewers`, …): comma-separated email
  addresses, `desk` for everyone on the Desk's People list. **Missing = none:**
  only the owner opens the page ([artifact.md](artifact.md) →
  **Visibility**).
- **`guide_label`** — a label a human adds to ask for the review guide of a PR
  whatever the review's triage. **Missing = the triage alone decides.** It
  stays on the PR; when no review round saw it yet, it starts a delta round
  that publishes the guide ([artifact.md](artifact.md) → **Review guide**).
- **`## Watch rules` table** — instance-local "when a PR does X, give a
  heads-up in Y" rules, delivered to the vetted targets `chat`,
  `slack[:<chat-id>]`, `pr-comment` ([watches.md](watches.md)). Missing or
  empty = no watches; Slack targets require `slack_notifications: enabled`.
- **`project_profile`** — `enabled` (default) | `disabled`. Keeps
  `work/PROFILE.md`, the generated map of the reviewed repository, current on
  every heartbeat with a review due ([profile.md](profile.md)). Orientation
  only; its absence never blocks a review.

### Auto-merge (off until the admin opts in)

- **`auto_merge`** — `enabled` | `disabled`. **Missing = `disabled`.** Merges a
  PR that a person labeled with `auto_merge_label` and that passes every gate
  of [auto-merge.md](auto-merge.md). Only the repository admin enables it
  (ONBOARDING Step 4).
- **`auto_merge_label`** — the **human-managed** consent label. Required while
  `auto_merge` is `enabled`; missing → auto-merge stays off, logged once per
  run.
- **`auto_merge_max_lines`** — the largest `additions + deletions` that merges.
  **Missing or not a number = `100`.**
- **`auto_merge_method`** — `squash` | `merge` | `rebase`. **Missing =
  `squash`**; an unknown value is logged and reads as `squash`.

### Agent fixes (off until the admin opts in)

- **`agent_fixes`** — `enabled` | `disabled`. **Missing = `disabled`.** A PR a
  person labeled with `agent_fix_label` gets one round in which the agent
  fixes its own open blocking findings and pushes to its branch
  ([agent-fixes.md](agent-fixes.md)). Only the repository admin enables it
  (ONBOARDING Step 4).
- **`agent_fix_label`** — the **human-managed** label that asks for one round;
  the agent removes it when the round starts. Required while `agent_fixes` is
  `enabled`; missing → agent fixes stay off, logged once per run.

### Slack, audit, survey, benchmark

- **`slack_notifications`** — `enabled` | `disabled`. Gates everything Slack.
  **Missing file or key = `disabled`** — never send Slack messages without a
  recorded opt-in. **Shared channel:** a post goes out with
  `mcp__platform-outbound__send_channel_message` (`channel: "slack"`). Call
  `describe_channel` (`slack`) once per run: when it lists one conversation,
  omit `chatId`; when it lists more, set `chatId` to the `id` of its first
  listed conversation that is not a 1:1 DM.
- **`merge_ready_nudge`** — `enabled` | `disabled`. **Missing = `disabled`.**
  An approved, conflict-free, green PR with no open critical of the agent's own
  gets **one** Slack message that it is ready to land
  ([shepherd.md](shepherd.md) → **Ready to land**). Needs
  `slack_notifications: enabled`; reads the rollup with the CI triage's reader.
- **`shepherd_scope`** — `needs_human` | `all`. **Missing = `needs_human`.**
  Which PRs get reviewer-directed nudges: only those whose last review of the
  current head did not call a quick check, or every waiting PR
  ([shepherd.md](shepherd.md) → **Scope and brief**). Author-directed,
  conflict and ready-to-land nudges are never filtered.
- **`human_review_paths`** — comma-separated shell globs (`*` crosses `/`),
  for example `` `migrations/*, src/auth/*` ``. **Missing = none.** A PR that
  changes a matching file has the match named to the reviewing agent's triage
  call and recorded in `triage.forced`
  ([review-mechanics.md](review-mechanics.md) → **Summary body format**), and
  never auto-merges.
- **`escalation_owner`** — roster login widened to at nudge level 4, and the
  fallback DM target of the monitor's alerts (`monitor_owner`). Slack-only
  key, legitimately absent when Slack is disabled.
- **`audit_report`** — `enabled` (default) | `disabled`. Gates the weekly audit
  run. The report goes to Slack only under `slack_notifications: enabled`,
  otherwise to the chat UI.
- **`audit_trend`** — who opens the weekly trend page ([trends.md](trends.md)),
  updated in place: `public` | `restricted` | `private` | `off`.
  **Missing = `public` for a public repository, else `private`**. `off` keeps the history and the local report. Every publish key, its values
  and their meaning: [artifact.md](artifact.md) → **Visibility**.
- **`audit_infographic`** — `enabled` | `disabled`. **Missing = `disabled`.**
  Attaches the weekly report's *Week in numbers* to the Slack post as one
  picture and keeps only the numbers the picture leaves out as text
  ([audit.md](audit.md) → **Infographic**). Needs
  `slack_notifications: enabled` and a headless Chrome or Chromium on the pod.
- **`agent_manifest`** — who opens the interface card
  ([manifest.md](manifest.md)), updated in place: `public` | `restricted` |
  `private` | `off`, as `audit_trend`. **Missing = `public`.** `off` keeps the
  card in `work/`.
- **`definition_issues`** — `enabled` | `disabled`. **Missing = `disabled`.**
  Whether the agent files anonymous tracking issues on `definition_repo` for
  the audit's definition bugs and channel-refused change requests
  ([runbook.md](runbook.md) → **Definition-repo issues**).
- **`channel_definition_prs`** — `enabled` | `disabled`. **Missing =
  `disabled`.** Whether a roster member's channel ask to change the definition
  gets a draft PR on `definition_repo` instead of the refusal
  ([channel-requests.md](channel-requests.md) → **Draft PR**).
- **`survey`** — `enabled` | `disabled`. **Missing = `disabled`.** The weekly
  security pass over one area of the repository as it stands, reporting only
  blocking findings ([survey.md](survey.md)).
- **`survey_report`** — who opens the accumulated survey page: `public` |
  `restricted` | `private` | `off`, as `audit_trend`. **Missing = `public` for a public repository, else `private`**.
- **`survey_report_findings`** — `enabled` | `disabled`. **Missing =
  `disabled`.** Whether the survey artifact shows the findings themselves —
  severity, summary, **Fix:** line, code location linked to the commit the
  pass read — or stays an index of areas and passes. Under `survey_report:
  public` anyone with the link reads them ([artifact.md](artifact.md) →
  **Visibility**): enable it only for a repository whose weak points may be
  read there.
- **`survey_interval_days`** — the floor between two passes. **Missing or
  unparseable = `7`.** It bounds a drifting cron; the floor is 6 hours short of
  the full interval, because the ledger records the end of a pass.
- **`daily_brief`** — `enabled` | `disabled`. **Missing = `disabled`.** One
  Slack message each weekday morning on the merged PRs ([brief.md](brief.md)).
  Needs `slack_notifications: enabled`. Weekend merges arrive on Monday.
- **`brief_language`** — the language of the brief, as a plain name
  (`English`, `Czech`). **Missing = `English`.** Every other outward text stays
  in ASD-STE100.
- **`benchmark`** — `enabled` | `disabled`. **Missing = `disabled`.** The
  benchmark runs on the operator's request only, never on a schedule, and a
  migration to a new minor or major version asks whether to run it
  ([benchmark.md](benchmark.md) → **Runs**). Needs a non-public `work_repo`
  and a public definition repo ([benchmark.md](benchmark.md) → **Isolation**).
- **`benchmark_reference_model`** — the model id of the regression runs.
  **Missing = none:** the agent proposes one when it creates the fixture set
  and writes it after the operator's OK; the version-bump question then says
  that none is set ([benchmark.md](benchmark.md) → **Runs**).
- **`benchmark_max_parallel`** — the most benchmark sub-agents that run at the
  same time. **Missing or not a positive integer = `8`** (an invalid value is
  logged once) ([benchmark.md](benchmark.md) → **Runs**).
- **`benchmark_judge`** — the judge of the benchmark's LLM-judged quality
  scores: `<a>, <b>` (a panel of two model ids of different families) | `auto`
  | a model id | `off`. **Missing = `off`** (deterministic scoring only). The
  panel's score is the average of its members; a member the host does not
  serve leaves it, and the report says so ([benchmark.md](benchmark.md) →
  **Judge panel**). `auto` = the agent picks one judge once and every later
  run uses that pick; a model id pins the operator's choice by any name the
  host's model list matches; a name the host does not serve fails before the
  run ([benchmark.md](benchmark.md) → **Choosing the judge**). The judge runs
  as its own `claude -p` call (`pi` as fallback on the same model), whatever
  model the reviews ran on, so the host needs the `claude` CLI signed in
  (`claude auth login` once, or `ANTHROPIC_API_KEY`) or a `pi` CLI; without
  them the run keeps deterministic scores and the monitor alerts
  `judge_unavailable`. A changed judge starts a new comparability window.
- **`benchmark_decision_rule`** — what "a better model" means for the run's
  recommendation: `cheapest_not_worse` | `best_quality` | `cost_cap:<N>`.
  **Missing or unknown = `cheapest_not_worse`** (the cheapest model not
  significantly worse than the best one) ([benchmark.md](benchmark.md) →
  **Decision rule**).
- **`benchmark_report`** — who opens the accumulated benchmark page: `public` |
  `restricted` | `private` | `off`, as `audit_trend`. **Missing = `public` for a public repository, else `private`**.
- **`## Benchmark model prices` table** — optional per-MTok USD prices keyed by
  model id, for the `est $` column of the benchmark report and the weekly
  trend artifact, and the `cost` rule of the review anomaly alert
  ([benchmark.md](benchmark.md) → **Model prices**, [monitor.md](monitor.md) →
  **Review anomaly alert**). Missing = costs render "—".
- **`## Benchmark sufficiency` table** — optional bar per task tier (`simple`,
  `complex`: recall, precision, min_defects) for the report's sufficiency
  verdicts ([benchmark.md](benchmark.md) → **Sufficiency by tier**). Missing
  table or tier = recall 0.8, precision 0.7, min_defects 20.
- **`## Benchmark languages` table** — optional, one row `| min_share |
  min_defects |`: a language with at least `min_share` % of the code is a main
  language, and the fixture set holds at least `min_defects` defects of each;
  below that, the report shows the language as too few data ([benchmark.md](benchmark.md) → **Languages**, **Core and adaptive set**).
  Missing table or cell = 10 and 20.

### Monitor

Each threshold below: `0`/`off` disables, an unparseable value falls back to
its default ([monitor.md](monitor.md) → **The alerts**).

- **`stall_alert_threshold`** — stalled reviews (locked, never posted) within
  24 h that record one history incident, at most once per UTC day (no alert).
  **Missing = `4`** (monitor.md → **Stalled-review rate alert**).
- **`review_anomaly_factor`** — a review whose cost, time, peak context,
  repeated calls, failures or largest tool result reaches max(floor, this ×
  the median of its model's recent reviews) records one history incident (no
  alert). **Missing = `4`**; `0`/`off` disables the whole detector; a number
  of `1` or more, decimals included, sets it; any other value falls back to `4`
  (monitor.md → **Review anomaly alert**).
- **`model_alert_threshold`** — runs that ended on an API failure within one
  outage before the monitor alerts. **Missing = `2`.**
- **`github_alert_threshold`** — consecutive gate passes that could not list
  the open PRs before the monitor alerts. **Missing = `2`.**
- **`classifier_alert_threshold`** — auto-mode classifier refusals within 24
  h that record one history incident per UTC day (no alert); a refused review
  post is its own incident. **Missing = `20`**; `0`/`off` disables both.
- **`monitor_owner`** — roster login the monitor's alert DMs go to, both the
  pass's direct delivery and the session's report. **Missing =
  `escalation_owner`**; a login without a roster `slack_id` gets no DM and is
  reported ([monitor.md](monitor.md) → **Monitor run**). Slack-only key.
- **`monitor_slack_direct`** — `enabled` | `disabled`. **Missing =
  `disabled`.** The monitor's pass sends the due alerts itself as one
  templated DM to the monitor owner, with no model in the loop
  ([monitor.md](monitor.md) → **Direct delivery**). Needs
  `slack_notifications: enabled` and the owner's roster `slack_id`; without
  them the session delivers.
- **`health_dashboard`** — who opens the health dashboard: `public` |
  `restricted` | `private` | `off`, as `audit_trend`. **Missing = `off`.** The
  monitor's pass publishes it and updates it in place ([health.md](health.md)
  → **Publish**). `off` keeps the history.

### Cadence & diagnostics

- **`active_hours`**, **`active_days`**, **`review_interval_active`**,
  **`review_interval_quiet`** — the review heartbeat's two cadences.
  `active_hours` (`HH-HH`, platform timezone, both ends inclusive; **missing =
  `00-23`**) and `active_days` (`Mon-Fri` | `Mon-Sun` | a comma list;
  **missing = `Mon-Sun`**) delimit the **active window**; every hour outside it
  is a quiet hour. The heartbeat runs every `review_interval_active` minutes
  inside the window (**missing = `5`**) and every `review_interval_quiet`
  minutes in quiet hours (**missing = `15`**); both divide 60. These four keys
  are the **source of truth for the registered cron schedules** (ONBOARDING
  Step 6a) and for the audit's cadence check.
- **`log_level`** — `info` (default) | `debug`. Verbosity of
  `work/logs/events-*.jsonl` ([logging.md](logging.md)); `debug` additionally
  records successful external tool calls. Diagnostic only, never gating.

## Reader (manual fallback and direct session)

```bash
CONFIG=/home/agent/work/CONFIG.md
. /home/agent/scripts/lib/common.sh   # the scripts' own cfg, refhost, refslug — before the re-export below
TARGET="$(cfg github_repo)"; TARGET="${TARGET:-$(gh repo view --json nameWithOwner -q .nameWithOwner)}"
REPO_HOST="$(refhost "$TARGET")"; REPO="$(refslug "$TARGET")"; export GH_HOST="$REPO_HOST"
BOT_LOGIN="$(cfg bot_login)"; BOT_NAME="$(cfg bot_display_name)"; BOT_NAME="${BOT_NAME:-Code Guardian}"
REVIEW_MARKER="$(cfg review_marker)"
DEF_REF="$(cfg definition_repo)"; DEF_HOST="$(refhost "$DEF_REF")"; DEFINITION_REPO="$(refslug "$DEF_REF")"
REREVIEW_LABEL="$(cfg rereview_label)"; REREVIEW_LABEL="${REREVIEW_LABEL:-code-guardian:rereview}"
REREVIEW_DELTA_LABEL="$(cfg rereview_delta_label)"; GUIDE_LABEL="$(cfg guide_label)"
```

All `gh` commands use `--repo "$REPO"`. `REPO` resolving empty → stop and ask
the operator for the slug, never guess.

## Changing a value (direct session)

- Update the file and confirm — except `review_marker` after the first posted
  review, which is refused.
- On first Slack enablement, build the roster and register the shepherd
  schedule (ONBOARDING Step 4 items 8–9, Step 6b); on disablement, disable
  that schedule. `survey` and `daily_brief` do the same with their schedules
  (Steps 6e, 6g); `benchmark` has none (Step 6d).
- An edited cadence key takes effect once the schedules are reconciled per
  ONBOARDING Step 6.
- A changed publish key is applied to the pages already published in the same
  session ([artifact.md](artifact.md) → **Visibility**). Setting one to
  `public` for a private repository: first say in chat, in plain words, that
  anyone with the link then reads that page with no sign-in.
- **Missing `work/CONFIG.md`** = not onboarded, or state lost: apply per-key
  defaults (Slack disabled, skills disabled, shepherd off), log it once, and
  continue with what still works.
