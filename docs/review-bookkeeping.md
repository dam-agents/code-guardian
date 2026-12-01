# Review-run bookkeeping

Read when the worklist's `read_set` names this file: `selfheals_due`,
`label_cleanups_due`, `prunes_due` or `status_resets_due` is non-empty.

## Label bookkeeping (`selfheals_due`, `label_cleanups_due`)

Both run before the review loop, one log line each. A failed removal is logged,
never fatal — preflight re-emits the entry.

- **Self-heal** `{number, sha, ts, status}` → `review-pr.sh row <number> <sha>
  <ts> SEE-GITHUB <status>` (`ts` is the GitHub-reported timestamp; use the
  remote body's verdict when you have it). Log `PR #<n>: self-healed
  REVIEWS.md from remote marker (<status>)`.
- **Same-SHA trigger cleanup** `{number, sha, label, request, delta_label,
  reply}` → a trigger on a PR whose live HEAD is reviewed and has nothing new
  to review: no new commit, and — unless `config.rereview_requires_commits`
  is `enabled` — the review there stands and the description is unchanged
  since; a `guide_label` that no round saw yet is a guide round instead, in
  both modes. Clear what the entry flags — `label: true` → `$REREVIEW_LABEL`,
  `delta_label: true` → `$REREVIEW_DELTA_LABEL`, `request: true` → your
  pending review request (**Trigger removal**) — and log `PR #<n>: re-review
  trigger present but nothing new since <short-sha> — cleared (<the cleared
  triggers, joined by " + ">), no re-review`. `reply: true` → post one PR
  comment first, then append `<!-- trigger-cleanup-reply: <sha> -->` to
  `reviews/pr-<n>.md`, which keeps it to one reply per head. The comment
  follows `config.rereview_requires_commits`:
  - `disabled` → `No new review: the review at <short-sha> stands, and no
    commit, description edit or dismissal came after it. To get a new review,
    push a commit, edit the description, or dismiss the review and add the
    label again.`
  - `enabled` → `No new review: no commit came after the review at
    <short-sha>, and this repository re-reviews only after new commits. To get
    a new review, push a commit.`

  When `config.guide_label` is set and `reviews/pr-<n>.md` has no
  `<!-- guide-label-seen -->` marker, both variants end with `To get only
  the review guide at this commit, add the <guide_label> label.`

  Under `disabled`, an edited description or a dismissed review arrives as a
  `reviews_due` entry instead ([review-rereview.md](review-rereview.md) →
  **Same-SHA re-review**); under `enabled` it is this cleanup too
  ([config.md](config.md)).

## Pruning (`prunes_due`)

Preflight verified every entry `{number, state, dam_id, guide_id}`
CLOSED/MERGED; the candidates are the REVIEWS.md rows and the PRs with step-2
files or a `work/MENTIONS.md` `body-<n>` row but no REVIEWS.md row. Execute
exactly this list — never from list absence, never a bulk delete of
`reviews/pr-*.md`. An entry without an id → read the `<!-- artifact-dam: … -->`
and `<!-- artifact-guide: … -->` markers from `work/reviews/pr-<n>.md` before
step 2 deletes it.

1. Artifacts, a failure logged and never blocking: `guide_id` (the review
   guide, [artifact.md](artifact.md) → **Review guide**) and `dam_id` (a PR
   artifact published before 11.0.0) → one `delete_artifact {id: <id>}` each,
   skipped silently when the MCP tool is absent.
2. `rm -f work/reviews/pr-<n>.md work/reviews/pr-<n>.carry.json
   work/reviews/pr-artifacts/pr-<n>.html work/reviews/pr-artifacts/pr-<n>.guide.html`
   — the PR's ledger rows stay ([review-mechanics.md](review-mechanics.md) →
   **Review ledger**).
3. Delete the PR's REVIEWS.md row (`review-pr.sh row <n> --delete`), and its
   `work/SHEPHERD.md` row and `work/MENTIONS.md` `body-<n>` row when present.
4. Log `PR #<n>: pruned (<state>)`.

## Trigger removal

Use REST — `gh pr edit` goes through GraphQL, which 401s in this pod — with the
label name URL-encoded as one path segment; `$REREVIEW_DELTA_LABEL` the same
way:

```bash
gh api -X DELETE "repos/$REPO/issues/<n>/labels/$(jq -rn --arg v "$REREVIEW_LABEL" '$v | @uri')" >/dev/null \
  || gh pr edit <n> --repo "$REPO" --remove-label "$REREVIEW_LABEL"
```

`review-pr.sh post` removes both labels when the review posts. A served review
request clears itself when `bot_login` posts the review; when the token posts
as another login (a GitHub App token), `post` removes it. The same-SHA cleanup
removes it with:

```bash
gh api -X DELETE "repos/$REPO/pulls/<n>/requested_reviewers" -f "reviewers[]=$BOT_LOGIN" >/dev/null
```

## Progress signal on GitHub (`review_progress`)

`review_progress: enabled` (missing = `disabled`) publishes progress on the
reviewed SHA under the name `$REVIEW_MARKER`, through the channel of
[github-access.md](github-access.md) → **Progress signal channel** (`pending`
is a check run `in_progress`, `success` a completed one). One write per
update, always through the script:

```bash
bash "$HOME/scripts/review-pr.sh" progress <n> <sha> <state> "<line>" [<url>]
```

`<url>` is the row's `target_url`. `description` is one short line — GitHub
truncates past 140 characters. The CI rollup never counts this signal as a
check of the commit ([ci-triage.md](ci-triage.md)).

| Written at | `state` | `description` | `target_url` |
| --- | --- | --- | --- |
| `prepare` — lock written | `pending` | `queued <HH:MM>Z · fetching diff and clone<eta>` | — |
| `prepare` — clone finished | `pending` | `reviewing since <HH:MM>Z · diff + <k> skill(s)<eta>` | — |
| Urgent phase 1 — rapid posted | `pending` | `rapid review: approved · full review running` (or `changes requested`); under `github_verdict: disabled`, `rapid review posted · full review running` | the rapid review |
| `post` — review posted | `success` | `<VERDICT> · <a> critical, <b> warning, <c> suggestion · took <m>m`; under `github_verdict: disabled`, `review posted · <a> critical, <b> warning, <c> suggestion · took <m>m` | the posted review |
| `post` / `abort` — posting aborted | `success` | `no review posted — <reason>; retrying next heartbeat` | — |
| Any command — `state_damaged` | `success` | `no review posted - prepared state damaged; retrying next heartbeat` | — |
| PR closed mid-review | `success` | `PR closed · <n> <scope> finding(s) in issue #<i>` | the issue |
| `status_resets_due` entry | `success` | `review abandoned — resumes when the PR is ready` | — |

- `<eta>` is ` · usually ~<N> min` from `eta_seconds` — whole minutes, minimum
  1, omitted when the field is `null`.
- **`description` is ASCII**: severity words, no emoji — the statuses API
  rejects 4-byte UTF-8.
- Write on the SHA the review locked at Check 1.
- Every terminal outcome is `success`, aborts included, so the status never
  gates a merge.
- `review-pr.sh` writes each row at the step that owns it; the manual fallback
  runs `review-pr.sh progress` at the same step.
- **Best-effort.** A failed write is logged (`progress_status`, warn, with
  the `HTTP <code>` of the first channel's refusal, and `(rate limit)` when
  GitHub names one) and changes nothing — never retried, never a reason to
  abort.

**`status_resets_due`** `{number, sha, reason}` — a locked review was abandoned
with the status left `pending` (`reason: draft` — the PR is now a draft
without a review label). Write the terminal row above, then **delete the PR's
REVIEWS.md row** (`review-pr.sh row <n> --delete`); the `reviews/pr-<n>.md`
history stays.

## Self-check

- **Bookkeeping** — every `selfheals_due` / `label_cleanups_due` /
  `prunes_due` / `status_resets_due` entry executed and logged; every status
  reset on its terminal `success` row, its REVIEWS.md row deleted.
