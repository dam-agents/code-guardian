# Monitor — the agent's health alerts

Read on every **monitor run** (the `code-guardian-monitor-15m` schedule,
ONBOARDING Step 6f). Every health alert is the monitor's; the review heartbeat
decides review work only. `scripts/precheck.sh monitor` runs
`scripts/monitor.sh` once per fire. It reads only local files (the events log,
the review usage baseline, the review ledger, the harness settings, the judge
CLIs' readiness via `claude auth status`), the platform's session list
([sessions.md](sessions.md)) and, under `benchmark: enabled`, the judge's
model list (`benchmark-judge.sh resolve`) — no GitHub call, no model call, no
write beyond its own bookkeeping and the technical history
([health.md](health.md)). Its only outward calls are the opt-in **Direct
delivery** and dashboard publish ([health.md](health.md) → **Publish**). An
idle fire starts no session.

## The alerts

Only what stops the agent's own operation pages the operator — these **page
kinds**: `model_unavailable`, `model_recovered`, `github_unavailable`,
`github_recovered`, `dispatch_refused`, `dispatch_lost`, `session_overrun`,
`heartbeat_gap`, `judge_unavailable`, `harness_drift`, `backup_failing`.
Every other kind is **history only**: recorded in the technical history and
the dashboard ([health.md](health.md)) and carried under the worklist's
`recorded` (`conditions`, `stall_alert`, `review_anomaly`); it starts no
session and sends no message. The weekly audit reports stalls, anomalies and
classifier refusals ([audit.md](audit.md)).

| Kind | Condition | Clears when |
| --- | --- | --- |
| `model_unavailable` | `model_alert_threshold` (missing = `2`; `0`/`off` disables) runs ended on an availability-class `api_failure` in one outage — failures less than 60 min apart; `open` while the last is under 60 min old | — (one alert per outage) |
| `model_recovered` | the outage is over (60 min without a failure) and its `model_unavailable` went out while it was still open | — (once per outage) |
| `github_unavailable` | `github_alert_threshold` (missing = `2`; `0`/`off` disables) gate passes in a row that could not list the open PRs (preflight's `could not list open PRs` error); `open` until a review or shepherd pass lists them again | — (one alert per outage) |
| `github_recovered` | that pass came, and the outage's `github_unavailable` went out while it was still open | — (once per outage) |
| `classifier_spike` | `classifier_alert_threshold` (missing = `20`; `0`/`off` disables both classifier alerts) `classifier_block` events in 24 h | — (once per UTC day) |
| `review_post_blocked` | the classifier refused a `review-pr.sh post` in the last 24 h, and no later `posted` step of that PR exists | — (once per run and PR) |
| `harness_drift` | an adapter's `install.sh --check` names a part that is not current (Claude Code: `hooks`, `automode-rules`, `tool-deny`, `skill-agent`, `deny-list-unreadable`, `jq-missing`; pi: `pi-extension`) | the checks print nothing |
| `judge_unavailable` | `benchmark: enabled`, `benchmark_judge` not `off`, and `scripts/benchmark-judge.sh resolve` prints a `judge_unavailable` — `cause: no_cli` (no claude CLI and no `pi` CLI), `not_signed_in` (a signed-out claude CLI and no `pi` CLI) or `not_served` (the host's model list has no model the judge name matches) | the check passes |
| `heartbeat_gap` | no review-gate `precheck` or `heartbeat` event for 1.5 × `review_interval_quiet` (at least 60 min) | the gate ticks again |
| `backup_failing` | under a `work_repo`, a `work_backup` error no later push cleared for 6 h | the next push |
| `dispatch_refused` | `dispatch_refused` events ([runbook.md](runbook.md) → **Review run** step 1) since the last accepted dispatch: the first 60 min old, the newest under 24 h old | the next accepted dispatch, or 24 h without a refusal |
| `dispatch_lost` | a PR that a `dispatch` event handed to a session of its own 30 min to 24 h ago, that no later `hold` event names and no running session names in its title | the hold event or the session comes |
| `session_overrun` | a running review session (title `Review…`, `Re-review…`, `Answer mention…`, `Triage CI…`, `Merge PR…`, `Fix findings…`, `Report review alerts`, `Tidy review state`) whose turn started more than 180 min ago ([sessions.md](sessions.md)) | the turn ends |
| `github_write_denied` | a script's warn or error line in 24 h that quotes a GitHub `HTTP 403` — a rate limit, the gate's list failure, a failed dismissal and the harness hooks' events aside | — (once per UTC day) |
| `approval_not_revoked` | a `dismiss` warn of `review-pr.sh` in 24 h: a review below `APPROVE` could not dismiss a standing approval of the agent, or could not list the PR's reviews ([review-rereview.md](review-rereview.md) → **Revoking a stale approval**) | a later dismissal of that approval; else once per approval (per run for a failed list) |
| `github_identity_changed` | `work/GITHUB.json` → `changed_at` in the last 7 days ([github-access.md](github-access.md) → **Identity**) | — (once per change) |
| `stall_alert` | **Stalled-review rate alert** below | — (once per UTC day) |
| `review_anomaly` | **Review anomaly alert** below | — (once per review) |

**The `api_failure` classes** are the `error` values of Claude Code's
`StopFailure` hook: `rate_limit`, `overloaded`, `authentication_failed`,
`oauth_org_not_allowed`, `account_on_hold`, `billing_error`,
`invalid_request`, `model_not_found`, `server_error`, `max_output_tokens`,
`cloud_credential_error`, `unknown`. The pi adapter maps a provider error
onto this list ([harness-pi.md](harness-pi.md) → **Adapter**). The
availability classes are every class except `invalid_request` and
`max_output_tokens` (agent-caused). The events come from the hooks
`StopFailure` (`api_failure`) and `PermissionDenied` (`classifier_block`)
([harness-claude-code.md](harness-claude-code.md) → **Adapter**). A GitHub
failure's class comes from the error text: `auth` (HTTP 401), `rate_limit`,
`access` (HTTP 403/404), `server_error` (HTTP 5xx), `network`, `unknown`.

**The ledger** — `work/MONITOR.json`, `{alerts: {<id>: {kind, first, claimed,
sent}}}`, one writer at a time. An `alerts_due` entry (one per id) is claimed
when emitted and due again 30 min later until `monitor.sh ack <id>…` records
it sent. A sent alert is never emitted again: each tick counts it in
`suppressed` and logs `suppressed <n> alert(s) already reported`. A cleared
condition leaves the ledger, so its return alerts again. A row stays while a
tick still finds its alert, else 14 days after its claim or send.
`stall_alert` and `review_anomaly` keep their own detection-time claims.

## Monitor run

1. Read the worklist. Each `alerts_due` entry carries its `id`, `kind` (a page
   kind) and the facts of its row above. Under **Direct delivery** it holds
   only what the pass did not send, and `direct` says why. Never report
   `recorded`.
2. Send **one message** for the whole run, in the chat UI: one line per
   alert — what happened, when (UTC), the numbers, the likely cause and the
   one operator action, if any:
   - `model_unavailable` / `model_recovered` — first and last failure, runs
     lost, the classes (`server_error`, `overloaded` → the provider or the
     gateway; `authentication_failed`, `cloud_credential_error`,
     `oauth_org_not_allowed`, `account_on_hold` → credentials or the
     account, operator-only; `rate_limit`, `billing_error` → quota or
     budget).
   - `github_unavailable` / `github_recovered` — first and last failed pass,
     the classes (`auth`, `access` → the token, operator-only; `rate_limit` →
     quota; `server_error`, `network` → GitHub or the network).
   - For both, missed review work recovers on the next heartbeat by itself.
   - `harness_drift` — `bash "$HOME/scripts/harness/claude-code/install.sh"`
     (`pi-extension`: `scripts/harness/pi/install.sh`) is the fix; it takes
     effect from the next session. `jq-missing`: install a working jq first;
     `deny-list-unreadable`: restore `denied-tools.txt` from the definition
     repository first.
   - `judge_unavailable` — the benchmark scores without its judge until the
     operator fixes the host: `claude auth login` once in a shell on the host,
     or `ANTHROPIC_API_KEY` in its environment (`no_cli`: install the CLI),
     or a `pi` CLI on the host; `not_served`: `benchmark_judge` set to `auto`
     or to a model that `benchmark-judge.sh models` lists.
     Operator-only; the agent never signs in.
   - `heartbeat_gap` — the review schedule is disabled, deleted or its gate
     cannot start (`list_schedules`; [worklist.md](worklist.md) → **The
     schedule gate**).
   - `backup_failing` — the sample error; [persistence.md](persistence.md).
   - `dispatch_refused` — the platform's reason from the `dispatch_refused`
     events; a platform setting is the operator's to correct, a cap clears
     by itself.
3. Under `slack_notifications: enabled` **and** a monitor owner, also DM that
   person the same message — never the shared channel; roster-only mentions
   still apply. The monitor owner is `monitor_owner`, or `escalation_owner`
   when `monitor_owner` is unset; a set `monitor_owner` with no roster
   `slack_id` sends no DM — say so in the report.
4. **After the send**, `bash "$HOME/scripts/monitor.sh" ack <every id of
   alerts_due>`. A failed send is logged and not acknowledged: the next tick
   after the claim retries it.
5. Back up `work/` (`scripts/work-backup.sh persist`).

The monitor is a signal, not a repair: never clear locks, re-review, change a
threshold, edit settings or re-run a refused action in response.

## Direct delivery (`monitor_slack_direct: enabled`)

The monitor's pass sends the due alerts itself, with no model in the loop
(`scripts/monitor-direct.sh`), so a model outage or a classifier refusal
cannot stop them.

- **Gate** — `monitor_slack_direct: enabled`, `slack_notifications: enabled`
  and a monitor owner (**Monitor run** step 3) with a roster `slack_id`;
  otherwise the session delivers.
- **Message** — one DM to the monitor owner (`send_channel_message`, `chatId`
  = the roster id): a header, one bullet per alert from a fixed template, at
  most 10 alerts, and the dashboard share URL when one is kept.
- **Type checks** — every value is a UTC time, a whole number, a class word,
  an adapter part or a PR number; an alert with any other value is skipped and
  stays due for the session. The text of an event — error details, commands,
  reasons — is never in the message. The finished text holds no `<`, `>`, `@`,
  link or code fence except the share URL, or it is not sent.
- **Cap** — 12 direct calls per 24 h, each attempt counted
  (`work/MONITOR.json` → `direct`); past it the session delivers.
- **After the send** — the pass acknowledges the sent ids, removes them from
  `alerts_due` and logs `monitor_direct` (info); a tick with nothing left
  starts no session. A failed send logs `monitor_direct` (error), acknowledges
  nothing and leaves the alerts to the session (due again 30 min later, when
  the pass retries). A call with no answer (`unknown`) may have arrived: its
  alerts leave this worklist unacknowledged, and the pass after their claim
  sends them again.
- **Preview** — `bash "$HOME/scripts/monitor-direct.sh" render <file>` prints
  the message for a JSON array of `alerts_due` entries;
  `monitor-direct.sh ready` prints why a send cannot happen, or nothing.

## Stalled-review rate alert (`stall_alert`)

The monitor counts the stalled reviews of the last 24 h — one per dead lock
(PR, lock time), however many `stale in_progress lock` takeover lines it left;
`per_day_7d` counts each stall on the UTC day of its first line. At or above
`stall_alert_threshold` (missing = `4`; `0`/`off` disables) it records
`recorded.stall_alert: {count, threshold, prs, window_hours, per_day_7d}` and
one incident — **once per UTC day** (`work/.stall-alert-day`, claimed under a
lock file at detection). History only ([audit.md](audit.md) task 29).

## Review anomaly alert (`review_anomaly`)

The harness adapter logs one `review_cost` event per finished review: the API
usage between its `locked` and `done` steps, subagents included, and the shape
of that window — `peak_ctx`, `repeats`, `max_out`, `failures`
([harness-claude-code.md](harness-claude-code.md) → **Adapter**). The monitor judges every
event of the last 24 h newer than `work/.review-anomaly-seen` once, under a
`mkdir` claim. Each rule's limit is **max(floor, factor × median)**. A review
at or over any limit is an entry:

| Rule | Field | Floor |
| --- | --- | --- |
| `cost` | tokens priced by `## Benchmark model prices` ([benchmark.md](benchmark.md) → **Model prices**), `unit: usd`; without a row weighted 1 / 5 / 0.1 / 1.25 (input / output / cache read / cache write), `unit: weighted_tokens` | none |
| `time` | `secs` | none |
| `context` | `peak_ctx` — the largest single API call's context | none |
| `repeats` | the most repeated identical tool call | 8 |
| `failures` | `tool_failure` events in the window | 5 |
| `output` | `max_out` — the largest tool result, in characters; a result the harness saved to a file counts at its stated full size | 200 000 |

- **Factor** — `review_anomaly_factor` (missing = `4`; `0`/`off` disables the
  whole alert).
- **Median** — the same model's last 30 reviews before this one. It counts
  from 10 reviews on; before that a new repo is judged on the floors alone,
  and `cost`, `time` and `context` wait.
- **Baseline** — `work/REVIEW-USAGE.jsonl` keeps the last 30 judged reviews
  per model, beyond the 14-day event retention. First contact seeds it from
  every retained event.
- **Entry** — `recorded.review_anomaly: {factor, reviews: [{pr, sha, ts, model,
  reasons: [{rule, value, limit, median, ratio}], unit, cost, samples, secs,
  msgs, subagents, input, output, cache_read, cache_creation, peak_ctx,
  repeats, repeat_tool, max_out, failures, kind, size}]}`; `median` and
  `ratio` are `null` while the floor alone sets the limit; `kind` and `size`
  come from the review ledger, `null` when it has no row.

History only: one incident per review. Reading an entry: `repeats` or many
`msgs` on a small diff is a loop, `context` or high `cache_read` per message a
large context or memory, `output` a huge file or API dump, `failures` a broken
tool, many `subagents` fan-out, a large `size` or a `first` review of a large
PR a legitimate cost. A chronic problem enters the median and stops
recording; the audit's review shape catches that drift ([audit.md](audit.md)
task 37).

## Self-check

- Every `alerts_due` entry is in the one message, and acknowledged after the
  send — never before, never on a failed send. A directly sent alert is not
  in the worklist and gets no second message.
- Nothing of `recorded` in the message.
- Nothing repaired, re-run or reconfigured in response.
