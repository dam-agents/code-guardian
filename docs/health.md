# Health — the technical history and the dashboard

Read this file when the operator asks why the agent did not run, about a past
outage or about the health dashboard, or before a change to what the monitor
records.

The monitor's pass ([monitor.md](monitor.md)) runs `scripts/health.sh` on
every tick: it keeps the technical facts the 14-day events log loses and shows
them on one page. No model call.

## Records (`work/health/`)

```
hours.jsonl       # one row of counts per UTC hour, 90 days
incidents.jsonl   # one row per monitor condition, 90 days
status.json       # the state of each service at the last tick
state.json        # the published dashboard: artifact_id, share_url, visibility, viewers, agent_viewers, published_at, status_sig
schedules.json    # the last list_schedules answer, trimmed
dashboard.html    # the last published page
```

- **Hour row** — each tick recomputes the hours from the newest row's day on
  and replaces those days' rows; the first tick backfills every retained
  events file. A row outlives its events file and is never rewritten from a
  failed computation.

  | Field | Counts, per UTC hour |
  | --- | --- |
  | `gate` | `precheck` events per job — the schedule fires that reached their gate |
  | `gate_err` | `precheck` errors — a gate that broke |
  | `sessions` / `reviews` | distinct runs with a `tokens` event (a session that ends twice in one hour counts once) / `review_step … done` |
  | `model_fail` | `api_failure` of the availability classes ([monitor.md](monitor.md) → **The alerts**) |
  | `gh_fail` / `gh_warn` | gate passes that could not list the open PRs / `gh_api` and preflight API-error warnings |
  | `classifier` / `tool_fail` | `classifier_block` / `tool_failure` |
  | `errors` / `warns` / `top_errors` | every error and warn line; the five most frequent error events |
  | `pod_boots` / `backup_err` | `pod_boot` / `work_backup` errors |
  | `direct_sent` / `direct_fail` | `monitor_direct` info / error ([monitor.md](monitor.md) → **Direct delivery**) |

- **Incident** — `{id, kind, first, last_seen, open, end, detail}`, one per
  monitor condition id. An outage or condition is open until it clears; a
  classifier day, refused post, stall day, anomaly, denied GitHub call or
  identity change is a closed point; a recovery notice is none.
- Rows hold counts, class words, UTC times, PR and review ids, HTTP codes and
  adapter parts only — never the text of an event.

## Service status

| Service | `down` | `warn` |
| --- | --- | --- |
| DAM schedules | `heartbeat_gap` | a broken gate in 6 h |
| Harness | — | `harness_drift` |
| Model API | an open `model_unavailable` | a model failure in 2 h |
| GitHub API | an open `github_unavailable` | a failed gate pass or an API warning in 2 h, `github_write_denied`, `approval_not_revoked` |
| Auto-mode classifier | — | `classifier_spike`, `review_post_blocked` |
| Work backup | `backup_failing` | a push error in 6 h |
| Direct Slack alerts | — | the opt-in cannot send, or a failed send in 6 h |

Otherwise `ok`; `na` for the backup without `work_repo` and for direct alerts
without `monitor_slack_direct: enabled`. `status.json` → `sig` joins every
state.

**Sessions** — `status.json` → `tokens_adapter` is `true` when a harness
adapter writes the `tokens` event ([logging.md](logging.md) → **Harness
adapters**): `CLAUDECODE=1`, the Claude Code `SessionEnd` hook in
`~/.claude/settings.json`, or, on a pi agent, the pi extension's link in
`~/.pi/agent/extensions/`. With `false` and no `tokens` event in 24 h, the
Harness note says `Sessions 24 h: not measured`, and a chart window with no
session shows the reviews alone.

## The dashboard

`bash "$HOME/scripts/health.sh" report` prints one self-contained page:
service tiles, 7-day per-hour charts, incidents (plus `no_gate_tick` — history
hours with no gate tick at all), 90-day per-day charts, the 7-day top error
events and the DAM schedules (name, enabled, last run, a result class and
counts — no DAM error text).

**Why did the agent not run at T?** Read the hour rows and incidents of T:

- no gate tick → no schedule fired: the platform or the pod (`pod_boots`,
  `no_gate_tick`, the schedules table);
- `gate_err` → the gate broke (the `precheck` events of that hour);
- `gh_fail` → GitHub; `model_fail` → the model; `classifier` → refusals;
- gate ticks and no session → nothing was due; with sessions not measured,
  gate ticks and no review.

## Publish (`health_dashboard` not `off`)

- The monitor's pass publishes when `sig` differs from the `status_sig` of
  the last publish, or the last publish is 3 h old — never within 30 min of a
  failed attempt, and never in a tick whose direct send found the endpoint
  down.
- It calls the platform-outbound MCP tools itself (`scripts/lib/mcp.sh`):
  `list_schedules` for the schedules table (best-effort), then
  `update_artifact {id, content}` on the kept id — a new version under the same
  share URL — or `create_artifact {title: "<bot_display_name> health", type:
  "html", visibility: <health_dashboard>}` when no id is kept or the update
  answers `not found`. Any other failure creates nothing and keeps the share
  URL. A page whose visibility or viewer list is not the key's gets
  `set_artifact_sharing` (a `restricted` page stays restricted unless the key
  is `restricted` too); a changed key or list makes the publish due at once.
  `state.json` keeps `agent_viewers`, the people the pass gave the page under
  `restricted`: under `private` or `off` they are removed again with
  `remove_viewers`, and the people the owner added stay. An answer with no
  `visibility` under `private` gets `visibility: "private"`. A private page
  keeps no share URL, so the alert DMs carry no link.
  Under `off`, a kept page that is not private yet is made private once
  ([artifact.md](artifact.md) → **Visibility**). A restricted page stays
  restricted: the pass reports `status: "restricted"`, and only the people it
  added lose the page.
- Every request of the pass ends 15 s before the gate's budget; the schedules
  call runs only with 40 s left.
- The page passes `redact_file` before the publish; under `public` its share
  URL opens it for anyone holding it.
- Each publish logs a `health` event: `dashboard published → DAM <id>`, or
  `dashboard not published: <reason>` (warn).

**Cost** — no token: a tick reads the events files since the newest row (about
1 s); a publish adds up to three MCP calls.
