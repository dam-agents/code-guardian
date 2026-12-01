# PR Shepherd — sending nudges

Read this file on every **shepherd run** whose worklist has a non-empty
`nudges_due`. It runs only under `slack_notifications: enabled`.

`scripts/preflight.sh shepherd` has already decided everything: it classified
every open non-draft PR from **independent reviews** (not the bot, not the
author; only `APPROVED` silences, `CHANGES_REQUESTED` flips to author-directed
mode, a bare `COMMENTED` counts as awaiting), applied the 24 h age gate, the
20 h per-PR cooldown and the ≥2-day escalation tick, reset the ladder (never
the clock) on class transitions, kept `held` rows held, flagged merge
conflicts (`conflict: true`, author-directed), decided **Ready to land**
(under `merge_ready_nudge: enabled`), and updated the ledger's bookkeeping
columns. A PR whose reviews could not be read is **deferred**: no class, no
nudge, its row carried over verbatim. A row whose PR the sweep reads as
closed or merged leaves the ledger. **Rows with a due nudge are left for
your post-send record step.**

## Hard rules

- **Send only what is in `nudges_due`, at most once each.** Per entry, **send
  first**, then **immediately** apply its `row_update` (`nudges`, `level`,
  `status`) plus `last_nudge_at` = the current UTC time to the PR's ledger row.
  A failed send leaves the row untouched and is logged (chat UI +
  `nudge_send` error event); the next sweep re-emits it.
- **Roster-only tagging.** Every `<@…>` token is a `mention` string copied
  verbatim from the entry (`mentions`, `candidates`, `escalation`) — never
  composed; no `<!…>` broadcast (`here`, `channel`, `everyone`, a group). A
  person without one (non-roster, no valid `slack_id`) is named in plain text.
  Before each send, run `. "$HOME/scripts/lib/common.sh" && mentions_check
  "$HOME/work/DEVELOPERS.md"` with the final text on stdin (a quoted heredoc):
  it must exit 0; a failure names the bad tokens — fix the message, never send
  it.
- **One shared channel, no DMs**: send to the shared channel
  ([config.md](config.md) → **Slack, audit, survey, benchmark**,
  `slack_notifications`).

## Scope and brief

Every reviewer-directed entry carries `brief` — the `triage` of the agent's
last review when that review read the current head, else `null`
([review-mechanics.md](review-mechanics.md) → **Summary body format**). Under
`shepherd_scope: needs_human` (the default, [config.md](config.md)) preflight
emits no reviewer-directed nudge for a PR whose `brief.class` is
`quick-check`; a PR with no current triage counts as one that needs a person.

Every reviewer-directed entry also carries `guide` — `{url, sha}` of the
PR's recorded review guide, else `null`. A review of the current head that
owes its guide ([artifact.md](artifact.md) → **Review guide**) holds the nudge
until the guide round ran; a guide that still fails leaves `guide` `null`
(the nudge goes without the link, preflight logs a warning). Under
`rereview_requires_commits: enabled` no guide round comes at that head, so
the owed guide holds nothing: the nudge goes at once, with `guide` `null`.

## Target selection (`needs_target_selection: true`)

None of the reviewer-directed entry's targets is mentionable. Pick **2 of its
`candidates`** (the mentionable roster minus the author; 1 if that is all)
and mark them `*` — a Slack-only suggestion, never requested on GitHub; no
candidate → send without mentions and persist nothing:

- Build keywords from the PR title plus changed paths and extensions
  (`gh api "repos/$REPO/pulls/<n>/files?per_page=100" --jq '[.[].filename]'`).
- Score candidates by overlap with their roster expertise (seed + observed).
  Tie-break by contributor volume on the target repo. Nothing scores → the
  two highest-volume candidates.
- **Persist the chosen pair** into the ledger row's `reviewers` cell before
  sending; later sweeps reuse it.

## Message templates (tone rises with level; always link the PR)

Wording follows ASD-STE100 ([review.md](review.md) → **Criteria & review
style**). `<m1>`/`<m2>`, `<author-m>`, `<escalation-m>` are that person's
`mention` string (**Hard rules**). `<focus>` is the brief's `why` when present
(**Brief tail**), else drawn from the targets' expertise plus the PR content.

**Reviewer-directed** (`awaiting_review`):

- L1: `👀 PR #<n> "<title>" by <author> has been open <age> with no review yet. <m1> <m2> could you take a look? Focus: <focus>. <url>`
- L2: `⏰ Reminder — PR #<n> "<title>" is now <age> old and still unreviewed. <m1> <m2> a review would unblock <author>. Focus: <focus>. <url>`
- L3: `🚨 PR #<n> "<title>" has waited <age> for review. <m1> <m2> please prioritise this when you can. Focus: <focus>. <url>`
- L4: `📣 PR #<n> "<title>" by <author> has gone <age> without a review despite reminders. Looping in <escalation-m> (<escalation_owner>) to help find a reviewer. Focus: <focus>. <url>`

**Author-directed** (`changes_requested`; never re-ping the reviewer).
`<reviewer>` is the entry's `changes_by` logins in plain text, joined with
`, `:

- L1: `🔧 PR #<n> "<title>" has changes requested by <reviewer>. <author-m> could you address the feedback and re-request review when ready? <url>`
- L2: `⏰ PR #<n> "<title>" still has open change requests from <reviewer>. <author-m> a follow-up would move this forward. <url>`
- L3: `🚨 PR #<n> "<title>" has had requested changes unresolved for <age>. <author-m> please push an update or reply to the reviewer. <url>`
- L4: `📣 PR #<n> "<title>" by <author> has sat with unresolved change requests for <age>. Looping in <escalation-m> (<escalation_owner>). <author-m> let's get this unblocked. <url>`

**Ready to land** (`class: "ready_to_land"`, author-targeted) — an approved PR
with no conflict, a green check rollup and no open critical of the agent's
own. One message, no ladder, no focus line:

- `✅ PR #<n> "<title>" is approved, the checks pass and it has no conflicts. <author-m> it is ready to land. <url>`

Its `row_update` sets `ready-notified`, which preflight keeps for the approval
it announced: an approval submitted after the message — once new commits
dropped the first — is announced again.

**Conflict-directed** (`conflict: true`, any review class including approved;
always author-targeted) — lead with the conflict fact, then the author-directed
tone ladder:

- L1: `🔀 PR #<n> "<title>" has merge conflicts with the base branch. <author-m> please rebase or merge so it can land. <url>`
- L2+: the author-directed templates' rising tone, keeping the conflict
  wording.

**Brief tail** — when `brief` is non-null, `Focus:` is `why`, and every
reviewer-directed template ends, before `<url>`, with the parts that have a
value: `≈ <minutes> min · Checked: <verified>`. A `forced` match adds
`· Sensitive path: <forced>`. A non-null `guide` adds `· 📊 Guide: <guide.url>`,
with or without a `brief`.

**Level 4** = widen and hold: include the `escalation` entry's `mention`
(missing → send without it and log). Its `row_update` sets `held`, and
preflight emits no further nudge until the class changes.

## Expertise auto-refinement

For each worklist PR authored by a roster member, derive area keywords from
its title plus changed paths and **append** new ones (deduped, short) to that
member's "Observed areas" in `work/DEVELOPERS.md`. Never touch the
operator-authored seed expertise.

## PR facts (`work/PR-EVENTS.jsonl`)

Each sweep appends one line per fact the first time it sees it, never
rewriting one: `first_review` (the earliest independent review, dated by its
`submitted_at`, with the hours from `eligible_since`), `conflict` (dated by
the sweep that saw it), and `nudged` (ts = the row's `last_nudge_at`, with its
`level`; written once per recorded nudge by the next sweep or before a prune).
The file outlives pruned ledger rows; the audit reads it ([audit.md](audit.md)
→ task 33).

## Ledger & history

`work/SHEPHERD.md` is table-only (per-sweep history goes to the append-only
`work/SHEPHERD.log`, never loaded into context). Your ledger writes are exactly
two: the post-send `row_update`, and selected targets into `reviewers`.

## Shepherd-run self-check

Every send matched a `nudges_due` entry · every reviewer-directed nudge with a
`brief` carried its tail · every sent nudge's `row_update` was written
immediately AFTER the send, with a real UTC `last_nudge_at`, and a failed send
left its row untouched · only copied `mention` strings, and `mentions_check`
passed before each send · every reviewer-directed nudge with a `guide`
carried its link · targets persisted when selected · a ready-to-land
entry sent to its author alone, once · send failures logged · observed areas
appended additively · `work/` backed up last
([persistence.md](persistence.md)).
