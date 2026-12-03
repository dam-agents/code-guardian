# Review guide

A guide skill ([skills.md](skills.md) → **Guide skills**) builds a page for
the person who must review the PR, in the same fan-out as the review skills.
Read this file when `review-pr.sh compose-brief` prints a `## Review guide`
block. The link goes into the review itself, as the skill's section — no
separate comment, no trigger to release.

**Where it publishes:** the DAM Artifact Library, via the per-agent MCP tools
(`create_artifact_upload_url` + `create_artifact` / `update_artifact`), into
the owner's folder **`PR review artifacts`** — a fixed name of this definition,
created on the first publish — registered only under the owner's **"artifact
library" experimental flag**. **Best-effort**: a missing DAM surface never
fails the run or delays the post.

Who opens the page is `review_guide` ([config.md](config.md)): see
**Visibility** below. Under `off` no guide skill runs and no guide round starts.

**The gate is the review's triage.** The page first publishes only when this
review's `meta.json` triage is `needs-human` (a `human_review_paths` match is a
lead for that call, [review-mechanics.md](review-mechanics.md) → **Summary
body format**); `quick-check` publishes nothing and drops the section. The
triage is the consent the operator gave when they added the row
([ONBOARDING.md](../ONBOARDING.md) step 7), so no human trigger is needed.
Once published, every later round brings the guide up to date, whatever its
triage and the skill's state (**A kept guide**).

**The guide label forces it.** With `guide_label` set ([config.md](config.md))
and on the PR at `prepare`, the guide brief marks the PR as forced (the
skill's gate passes) and `compose-brief` says to publish whatever the triage;
triage and verdict stay unchanged. The label stays on the PR, so every later
round builds or keeps the guide. `post` writes `<!-- guide-label-seen -->`
into the history section of a round that had the label at `prepare` and ran
its guide skill, whatever the skill's state (`built`, `kept`, `not-needed`,
`budget`, `refused`, or no output); a round at the prior review's SHA writes
it in every case, so a label starts at most one round of its own; a round that
runs no guide skill after one that served the label writes it too. A label the
newest section does not record (also one put on while a review runs) starts a
round: preflight gives the PR a delta re-review with `guide_requested: true`,
at the reviewed head when there are no new commits
([review-rereview.md](review-rereview.md) → **Guide round**).

**A `needs-human` round owes the guide.** When a round's triage is
`needs-human`, a guide skill is configured, and the round neither recorded nor
linked a guide (skill gate said not needed, budget ran out, DAM unavailable, a
step failed), `post` writes `<!-- guide-owed -->` into its history section.
With no new commits, preflight gives the PR one guide round at the reviewed
head (`guide_requested: true`); `prepare` passes the skill's gate as forced,
and that round owes nothing further. The shepherd holds the reviewer nudge
until it ran ([shepherd.md](shepherd.md) → **Scope and brief**). The marker
counts only in the newest history section at the live head: a round at new
commits writes a new section and so clears it.

Under `rereview_requires_commits: enabled` ([config.md](config.md)) the marker
starts no guide round and holds no nudge: the nudge goes without the guide
link, and the next round at new commits builds the guide when its triage is
`needs-human`.

**Steps** — after `meta.json`, before `post`; `compose-brief` prints them with
this PR's paths, id and line:

1. **Tools** — `create_artifact_upload_url` and `create_artifact` (or
   `update_artifact`) not registered → drop the section and run
   `review-pr.sh guide <n> --skipped dam-unavailable`.
2. **Notes** — `review-pr.sh guide <n> --findings <findings file>`, the file
   `post` takes: the script renders **PR, issue and review notes** at the
   template's `<!-- cg:findings -->` mark, in place of an earlier block. It
   holds the PR link and its author, each linked issue (GitHub closing
   reference) with its link, author and state, and every review note, each
   marked as the opinion of its author:
   - **code-guardian** — one note per finding over every round in
     `reviews/pr-<n>.md` and this one: `open` at this round, `fixed` at the
     round whose `delta` said so, or `not in the review` at this round.
   - **every other reviewer**, people and bots — each review (its state,
     date, link and body) and each review thread they opened (its file and
     line, text, link, replies, and `resolved`, `outdated` or `open` as
     GitHub holds it), from one GraphQL call. A failed call renders
     code-guardian's notes only and logs a `guide` warn event.

   Every text is escaped and shortened, every link built by the script from
   numbers and paths (a `#L` fragment only for a numeric line); the model
   never writes this block, and it goes only at a mark on a line of its own.
   The command then takes the vetted script out, redacts and checks the whole
   page again (the raw search for a script URL or remote CSS load skips the
   escaped block; the tag scan reads it), and puts the script back; a failing
   page is refused.
3. **Upload** — `create_artifact_upload_url {file_name: "pr-<n>-guide.html"}`,
   then `curl -sS -f -X PUT -H 'Content-Type: text/html' --data-binary @<page> '<url>'`.
   The page is already redacted, checked and given its vetted interaction
   script by `collect`.
4. **Publish** — `list_artifact_folders` → the folder named `PR review
   artifacts`; when none, `create_artifact_folder {name: "PR review artifacts"}`.
   The history file carries a guide id → `update_artifact {id, upload_ref,
   folder_id}`, a new version of the same artifact, which also moves a guide
   published outside the folder; an update that fails because the artifact is
   gone → create it as new. No id → `create_artifact {title: "PR #<n> review
   guide", upload_ref, folder_id, type: "html", visibility: <review_guide>}`. A
   failing folder call → publish without `folder_id`; the run does not fail.
   The page then follows the key (**Visibility** → **Apply**).
5. **Record** — `review-pr.sh guide <n> --id <id> --url <shareUrl>` (`--url
   private` when the last answer has no `shareUrl`) writes
   `<!-- artifact-guide: <id> <sha7> <url> -->` right after the title of
   `reviews/pr-<n>.md`, stores the published page as
   `reviews/pr-artifacts/pr-<n>.guide.html`, and logs the `guide` event
   `PR #<n>: <skill> published → DAM <id>, <R> redacted`. It writes before
   the post, so a review that does not post still leaves the id for the next
   round's update and for the prune.
6. **Section** — the single line
   `📊 [Visual guide for the human reviewer](<shareUrl>) — <what the person must judge> (about <N> min)`;
   with no `shareUrl`, the line names the page as private in the owner's
   library, with no link.

Any step that fails → drop the section, run `review-pr.sh guide <n> --skipped
skill-errored` (a `guide` warn event), and post the review without the guide.
The guide never delays or blocks a post.

**A kept guide** (`🔁 Still holds`, or any state other than `built` once a
guide is published) is not rebuilt. With a stored page, steps 2–6 run with
`--findings <file> --kept` in every round, whatever the triage: the stored
page gets this round's notes block as a new version of the same artifact. Its
marker keeps the SHA the page was built at, for the next gate to compare.
With no stored page the section only links the recorded URL and names the SHA
it describes. This refresh is upkeep, not a review-content call.

**Retention** — the prune deletes the guide with the PR's other state
([review-bookkeeping.md](review-bookkeeping.md) → **Pruning**).

## Visibility

Every page this agent publishes to the DAM Artifact Library has one key in
`work/CONFIG.md` ([config.md](config.md)): `review_guide`, `audit_trend`,
`survey_report`, `benchmark_report`, `health_dashboard`, `agent_manifest`.
Each takes `public` | `restricted` | `private` | `off`; `dam` is the earlier
name of `public`, and any other value reads as `off`. A missing key is
`public` only for a public repository; for a private, internal or unread one
it is `private`, by the visibility `preflight.sh` reads once an hour into
`work/repo.json` (none read yet = not public). `health_dashboard` is `off`
when missing, and `agent_manifest` `public`. A `restricted` page's
people are `<key>_viewers`: comma-separated email addresses, and `desk` for
every email on the Desk's People list (`work/desk/PEOPLE.md`, also the people
added there later); at most 100. The Desk's Settings show the same choices
with their meaning and edit each page's list ([desk.md](desk.md) →
**Settings**).

| Value | Who opens the page | What it means for the operator |
| --- | --- | --- |
| `public` | anyone who has its link, with **no sign-in** | The link cannot be guessed, but it goes where the agent posts it — a review on GitHub, a Slack message, an audit report — and anyone it is passed on to opens the page, inside the organization or outside it. |
| `restricted` | the owner and the people on `<key>_viewers`, after they **sign in** with that email address | The link goes where `public`'s does, but anyone not on the list is refused. Only the owner makes the page `private` or `public` again, in the app's Share dialog: the agent changes only its list. |
| `private` | the owner, in the DAM app | No link exists: the review and the reports name the page and say it is private. The owner shares it in the app's Share dialog — with named people who sign in (`restricted`), or with a link — and the agent keeps that choice. |
| `off` | nobody: nothing is published | The local copy and the history in `work/` stay. A page published before turns private. |

> 🔴 **A private repository with a public page.** A review guide shows the PR's
> code, its findings and every reviewer's notes; a survey page shows the areas
> of the code and, under `survey_report_findings: enabled`, its security weak
> points; the trend, benchmark and health pages show the repository's name,
> numbers and PR titles. With `public`, **anyone who has the link reads them
> with no sign-in** — a forwarded link, a pasted review, a browser history. A
> private repository's pages are `private` or `off` unless the operator
> decided otherwise with this in view; `restricted` gives the page to named
> people only. Onboarding asks with this warning, the
> weekly audit's `artifact_visibility` check reports every public page of a
> private repository, and the Desk shows it in red. The interface card
> (`agent_manifest`) holds no code and no findings, and is public by design.

**Apply** — at every publish of a page, with `<v>` its key's value:

- **Create:** `create_artifact {…, visibility: "<v>"}`; for `restricted`,
  `visibility: "private"`, then the list below.
- **Update:** the answer of `update_artifact` carries `visibility` and
  `viewers`. When it is not `<v>` → `set_artifact_sharing {id, visibility:
  "<v>"}`, except on a `restricted` page, which only the owner opens up or
  closes: leave it and name it in the run's report.
- **`restricted`:** unless the answer is `restricted` with exactly the
  wanted list (preflight's `config.page_viewers.<key>`) →
  `set_artifact_sharing {id, visibility: "restricted", add_viewers: <wanted,
  not on the page>, remove_viewers: <on the page, not wanted>}`, an empty
  array left out.
- **`restricted` changed to `private` or `off`:** the page stays
  restricted, so the people this agent gave it lose it:
  `set_artifact_sharing {id, remove_viewers: <the earlier list, on the
  page>}`. The people the owner added in the app keep it.
- **`off` with a kept id:** `get_artifact {id}`; a `public` page →
  `set_artifact_sharing {id, visibility: "private"}`. Keep the id: the page
  stays in the library with its history and is never deleted for this.
- **The link:** the `shareUrl` of the last answer, or none. A page with none
  is named as private wherever its link would go.

`health.sh` applies the same rule itself ([health.md](health.md) →
**Publish**). A key changed in the direct session is applied to the kept
pages in that session; a key changed on the Desk applies at each page's next
publish. A guide publishes again only in a round of its PR, so the guides
published before follow `review_guide` through the weekly audit's
`guide_visibility` check, and through the direct session when the key
changes there:

- every `#<n> <id>` the check names (in the direct session: each
  `work/reviews/pr-<n>.md` whose `artifact-guide` marker still has a link),
  under `private` or `off` →
  `set_artifact_sharing {id, visibility: "private"}`, then
  `review-pr.sh guide-sharing <n> --id <id> --visibility private`: the
  history marker loses its link, so no review, nudge or report links the
  page again;
- under `restricted` → the **`restricted`** step above with
  `config.page_viewers.review_guide`, then `review-pr.sh guide-sharing <n>
  --id <id> --visibility restricted`;
- a refusal because the page is restricted by the owner, or gone → leave it
  and name it in the report.

## Self-check

- First published only under a `needs-human` triage or the `guide_label`,
  then brought up to date in every round, recorded with `review-pr.sh guide`
  before the post, and its section dropped on every other outcome.
- Every guide lands in the `PR review artifacts` folder; a failing folder call
  publishes it ungrouped.
- Every review note on the page names its author; the page judges none.
- A `needs-human` round without a guide left `<!-- guide-owed -->` for one
  guide round, unless it was that guide round itself; under
  `rereview_requires_commits: enabled` the marker starts no round and holds
  no nudge.
- Every page publishes with its key's visibility, a `restricted` page is left
  as the owner set it, less the people this agent gave it when the key is no
  longer `restricted`, and `off` publishes nothing and makes a kept public
  page private.
