# The schedule gate and the worklist

Read this file when a run has no worklist from the gate — the ungated audit,
the direct session, a gate that broke — when a pass printed no JSON, or when
the operator asks about the gate or a worklist key. A gated run follows
[runbook.md](runbook.md) alone.

## The schedule gate

Every gated schedule — all except the audit — carries a `precheck`:
`scripts/precheck.sh <mode>` runs one pass — `scripts/preflight.sh <mode>`, or
`scripts/monitor.sh` for the monitor ([monitor.md](monitor.md)) — *before* the
platform starts a session and turns the answer into an exit code, so a tick
with no work costs no model call. A started run receives the gate's stdout:
the `worklist: <path>` line, the due keys, and the pass's `logs` to echo.

- **Read that file and never run `preflight.sh` (or `monitor.sh`) again this
  run.** One fire is one pass: the `done → awaiting_label` flip and the
  monitor's claims (alert claims, the once-per-UTC-day stall-record claim, the
  anomaly marker) are already spent, so a second pass answers with less.
- **Bookkeeping alone waits.** `selfheals_due`, `prunes_due` and
  `status_resets_due` never open the gate by themselves: they ride along with
  the next run that has work of its own, and start a run of their own only
  after 6 hours of waiting or 10 pending items that no run took yet. That run's
  worklist carries `housekeeping_only: true` and reads the short set
  ([runbook.md](runbook.md) → **Review run** step 2). Every run that takes the
  batch restarts the wait, and the items it leaves due no longer count toward
  the 10.
- A gated idle tick produces no chat line. `HEARTBEAT.log` and the structured
  log are its record ([logging.md](logging.md)), read by the audit's
  `heartbeats` check and the monitor's `heartbeat_gap` alert. Each fire has one
  run id, handed to the session in the prompt's `run:` line
  ([logging.md](logging.md) → **The events log**).
- The gate broke — a crash, a pass over the gate's own 100 s budget (its prompt
  names the last logged step), the platform's two-minute limit, or a preflight
  that could not decide (no target repo, no answer from the GitHub API) — and
  the session starts anyway with the reason in its prompt: run the entry
  command yourself.
- **One session per error streak.** The first `error` of a gated mode starts
  the session; each later `error` of the same streak answers `nothing_to_do`
  with `gate_error_repeat`, so the fire costs no model call. One more session
  starts 60 min after the last one while the streak lasts. A pass that decides
  ends the streak (`work/.gate-error-<mode>`). The `error` event of every pass
  stays in the structured log, so the monitor's `github_unavailable` alert and
  the audit count each tick.
- **A runtime without precheck support ignores the field**: every fire starts
  a session with nothing from the gate, and the same fallback applies — only
  the saving is missing. The fix is a runtime upgrade (operator-only).
- **The audit is never gated** (its script cannot answer "nothing to do" while
  `audit_report` is enabled), nor is the direct session: both run the **Entry
  command** below.

## The pre-flight contract

**Entry command:** `bash "$HOME/scripts/preflight.sh" <mode>` — `review`,
`shepherd`, `audit`, `benchmark`, `survey` or `brief`; `bash
"$HOME/scripts/monitor.sh"` for the monitor — for a run whose prompt carries
no worklist path. Cadence, gate and task text per run: ONBOARDING Step 6. The
benchmark has no schedule and no gate: the direct session runs its mode
([benchmark.md](benchmark.md) → **Runs**).

**The script detects, it never acts** — no GitHub writes, no commits, no
pushes. It lists open PRs in one REST call and computes every decision. A
draft PR is reviewed only while it carries `rereview_label` or
`rereview_delta_label`; any other draft gets no review decision. A draft gets
the review and nothing more: its `reviews_due` entry carries `draft: true`,
and it gets no urgent handling, no guide round, no guide page, no progress
status, no watch rule, no CI triage and no Slack message. It computes:

- the first-review decision: under `skip_human_reviewed: enabled`, no first
  review on a PR that a person already reviewed, unless a re-review trigger
  asks ([config.md](config.md));
- same-SHA dedup, in-progress locks (50-min TTL; takeover only when the holder
  is not live — its session idle, or it is also silent —
  [review-mechanics.md](review-mechanics.md) → **Live holder**);
- the **re-review trigger gate** (label and/or review request per
  `rereview_trigger`, and `rereview_delta_label`), urgent-label flagging and
  ordering;
- remote marker dedup (anchored + unanchored), verified prune candidates, the
  ledger-deduped mention scan;
- shepherd classifications with the full nudge ladder and merge-conflict
  flagging.

With a review due, it also installs the configured skills (SHA-cached),
refreshes the project profile and attaches each entry's inventory
([profile.md](profile.md)). Its local writes are bookkeeping alone, listed in
the header of [preflight.sh](../scripts/preflight.sh) (and
[monitor.sh](../scripts/monitor.sh) for the monitor). It prints one JSON
object — through the gate above, or on stdout in an ungated run.

**`nothing_to_do: true`** — on stdout in an ungated run or a gated run's
fallback → echo its `logs` to the chat UI as a one-line summary ("no new
changes") and **end the run** — no state writes, no API calls, no self-check
narration.

**`gate_error_repeat`** — the error streak already had its session
(**The schedule gate** above): handle it as `nothing_to_do`.

**`error`** — preflight could not decide and exits 2 (a broken gate). Put the
`error` text in the one chat line in place of "no new changes", then end the
run the same way.

**Otherwise you perform every action in the worklist**, per the referenced
`docs/` file:

| Key | What it is | Where |
| --- | --- | --- |
| `reviews_due` | PRs to review — `kind` (`first`/`re-review`), `prior`, and the `takeover` / `urgent` / `closed` / `full` / `description_changed` / `review_dismissed` / `guide_requested` / `draft` flags; urgent first. Each entry also carries its inventory: `files[]` (classified; `noise_count`, `files_truncated`), `profile_slice` (rows with `verify_live`), `structure_changed`, `history_slice`, `memory_due`, `skill_routing` | [review.md](review.md), [finding-form.md](finding-form.md), [skills.md](skills.md); plus [review-rereview.md](review-rereview.md) for a `re-review`, [review-urgent.md](review-urgent.md) for `urgent` / `closed`, [watches.md](watches.md) with `config.watch_rules` |
| `label_cleanups_due` | `{number, sha, label, request, delta_label, reply}` — a trigger with nothing new to review (no new commits and no `guide_label` that no round saw yet; unless `config.rereview_requires_commits` is `enabled`, also no description edit and the review at the SHA not dismissed) → clear what it flags, reply once per head | review-bookkeeping.md → **Label bookkeeping** |
| `selfheals_due` | a remote marker with no local row → write the REVIEWS.md row | review-bookkeeping.md → **Label bookkeeping** |
| `prunes_due` | PRs verified CLOSED/MERGED → delete their state, review guide included | review-bookkeeping.md → **Pruning** |
| `ci_failures_due` | `{number, sha, url, checks[]}` — a reviewed PR whose checks failed on the reviewed SHA → one triage comment | [ci-triage.md](ci-triage.md) + [review.md](review.md) |
| `merges_due` | `{number, sha, method}` — a labeled PR that passed every auto-merge gate (only under `auto_merge: enabled`) → `review-pr.sh merge` | [auto-merge.md](auto-merge.md) |
| `fixes_due` | `{number, sha, findings}` — a labeled PR whose current review left blocking findings with a fix (only under `agent_fixes: enabled`) → one fix round | [agent-fixes.md](agent-fixes.md) + [review.md](review.md) |
| `status_resets_due` | a progress status left `pending` by an abandoned review (only under `review_progress: enabled`) → close it out, delete the row | review-bookkeeping.md → **Progress signal on GitHub** |
| `urgent_alerts_due` | urgent PRs not yet announced (only under `slack_notifications: enabled`) → mention-free Slack channel alert, **before any PR work** | review-urgent.md → **Urgent PRs** |
| `mentions_due` | human GitHub text addressed to the bot; ledger-deduped, gated by `mention_replies` → reply, record feedback, or serve a review request, **before the PR's review** | [mentions.md](mentions.md) + [review.md](review.md); [watches.md](watches.md) with `config.watch_rules` |
| `nudges_due` | Slack nudges with a precomputed `row_update`; the send-then-record step is yours | [shepherd.md](shepherd.md) |
| `stats`, `checks`, `failures` | audit mode: 7-day statistics, deterministic health checks, and the week's error events grouped into signatures for you to diagnose | [audit.md](audit.md) |
| `benchmark_due` | benchmark mode: `action: create_fixture` \| `run` (`judge`: `benchmark-judge.sh resolve`'s, `auto` while unpicked; `judge_unavailable` / `isolation_unavailable`: why the judge cannot run / the run cannot be isolated, or null), with the run settings `reference_model`, `max_parallel`, `decision_rule`, `core_version`, the `adaptive` slugs and `bridge` (`{from, fixture_root, fixtures}` of the retired core on the first run of a new core version, else null); a run entry adds `judge_panel` and `panel_note` from `resolve` (the served panel, null without a comma list) | [benchmark.md](benchmark.md) |
| `brief_due` | brief mode: the PRs merged since the last brief, and the language to write it in | [brief.md](brief.md) |
| `survey_due` | survey mode: the area to read this run, with its history slice | [survey.md](survey.md) |
| `alerts_due`, `recorded`, `direct`, `suppressed` | monitor mode: the alerts to report (each with its `id`), the history-only conditions (never reported), the direct send's result, the count of alerts already sent | [monitor.md](monitor.md) |
| `housekeeping_only` | present and `true` when the run carries bookkeeping alone → the short read set and the short self-check | **The schedule gate** |
| `dispatched` | `{number, by}`, present in a worklist `dispatch.sh plan` cut for one PR → the session takes that PR's hold first | [runbook.md](runbook.md) → **Review run** step 1 |
| `read_set` | review mode: the files this run reads before acting — the **Where** files of the due keys above, plus `work/MEMORY.md` and `work/LESSONS.md` | [runbook.md](runbook.md) → **Review run** |
| `skills` | per-skill install status (`installed`/`cached`/`harness`/`install-failed`) | [skills.md](skills.md) |
| `config` | every `work/CONFIG.md` key resolved with its default (`null` for a missing key without one), plus `skills_table` (`[{skill, source, trigger, section}]`) and `watch_rules` (`[{id, watch_for, notify, note}]`); present in a review or shepherd worklist with work, and the run reads its values here — `work/CONFIG.md` itself only in the manual fallback or on an operator change. A monitor worklist carries its own keys alone | [config.md](config.md) |
| `memory` | the memory budget — each measure of MEMORY.md, LESSONS.md and the area files beside its limit, and `over_budget`; an overrun makes the audit's consolidation mandatory | [preferences.md](preferences.md) |
| `profile` | the profile's status (`current` \| `regenerated` \| `unverified` \| `unavailable` \| `disabled`, with mode, base and age) → echo one line; never a reason to skip a review | [profile.md](profile.md) |

**PR holds** — a run holds only the PR it works on, and does that PR's
mentions and review in one hold (`work/.holds.lock/<n>`, taken and given back
by `review-pr.sh hold|release`, [lib/holds.sh](../scripts/lib/holds.sh)).
`hold <n>` gives back every other hold of the run, so a run holds at most one
PR — plus the PR of an on-demand review, whose hold `prepare` takes and
[review-on-demand.md](review-on-demand.md) gives back. Preflight drops, and
logs, the `reviews_due` and `mentions_due` entries of a PR another live run
holds; the first run after the release serves them. A hold whose run is quiet
by the **Live holder** windows ([review-mechanics.md](review-mechanics.md)),
or whose session has ended ([sessions.md](sessions.md) → **Uses**), is dead
and removed; the `Stop` hook releases the holds a finished run still owns
([harness-claude-code.md](harness-claude-code.md) → **Adapter**).

**Dispatch** — under `review_dispatch: enabled` (the default), the run that
receives a worklist with several PRs keeps its first PR, in the order of
[runbook.md](runbook.md) → **Review run** steps 5 to 9, and starts every other
PR at once in a one-time session of its own. `dispatch.sh plan` cuts one unit
worklist per PR next to the gate's file — that PR's entries from every per-PR
key, its urgent alert and bookkeeping rows included, `dispatched: {number,
by}`, and its own `read_set` — and prints the exact `name`
(`code-guardian-review-pr-<n>`), `task` and `sessionTitle` of each
`mcp__platform-outbound__schedule_once` call — no `model`
([config.md](config.md) → **Session model**). The task carries the PR number,
the unit's path and the session's run id alone. `plan` leaves out a PR that a
running session already serves ([sessions.md](sessions.md) → **Uses**).
`dispatch.sh rest` writes the run's own worklist without the PRs the platform
accepted and prints its session title; a refused PR stays in the run. A PR
whose session never starts is the next heartbeat's
([scripts/dispatch.sh](../scripts/dispatch.sh)).

`dispatch.sh` derives the titles from PR numbers and work alone
([runbook.md](runbook.md) → **Session titles**): `Review PR #<n>`
(`Re-review PR #<n>`, `Review urgent PR #<n>`), `Answer mention on #<n>`,
`Triage CI on PR #<n>`, `Merge PR #<n>`, `Fix findings on PR #<n>`;
`Review PRs #<n>, #<m>` for several kept PRs; with none, `Report review
alerts` when `urgent_alerts_due` is due, else `Tidy review state`.
