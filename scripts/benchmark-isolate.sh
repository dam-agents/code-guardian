#!/usr/bin/env bash
# benchmark-isolate.sh — run benchmark Phase 1 in isolated platform sub-agents
# (docs/benchmark.md → Isolation). It executes on the session's command and
# never judges: it bundles each task's Phase-1 inputs, makes one throwaway
# sub-agent per fixture and phase with the `dam` CLI, seeds it over the
# machine link (`ssh sub-<id>`), prompts it headlessly, reads its result back
# over the link, and deletes it.
#
#   benchmark-isolate.sh check [repos | --commit <sha>]
#   benchmark-isolate.sh bundle <fixture-dir> <first|rereview> <out.tgz>
#   benchmark-isolate.sh start [--commit <sha> [--branch <name>]] [--model <m>] [--effort <e>] \
#                              [--max-parallel <n>] [--snapshot <earlier-state-dir>] \
#                              [--only <slug>-<phase>]… <state-dir> <ts> <fixture-root> <slug|adaptive/slug>…
#   benchmark-isolate.sh wait <state-dir>
#   benchmark-isolate.sh collect <state-dir> <raw-dir>
#   benchmark-isolate.sh cleanup <state-dir>… | --stale
#
# `check` prints nothing and exits 0 when the run can be isolated, else one line
# with the reason and exits 1. `repos` checks the work repo alone (preflight's
# benchmark pass): the backup of fixture/ and results/ is not public. The full
# check adds the seeded commit, the `dam` CLI and ssh, this agent's id, its
# DAM connection (`dam agent list` answers) and a free sub-agent slot
# (CG_BENCH_SUBAGENT_LIMIT, the platform's default 10, Apps counted). The
# owner's "Create and delete sub-agents" switch on the DAM connection cannot be
# read: `start` relays the platform's refusal, which names it.
#
# The seeded commit is the $HOME checkout's HEAD, or --commit: any commit of the
# definition remote, fetched into the $HOME repository without a checkout, so
# runs of different branches (trial runs) seed side by side while $HOME stays
# on the production commit. It travels as a git bundle of its history, under a
# ref that exists in $HOME only while the bundle is written. `start` snapshots
# work/MEMORY.md, LESSONS.md, CONFIG.md and the repo-sourced skills once per
# run, under the skills lock that a skill install swaps under
# (lib/skills.sh → with_skills_lock), bundles every task from that snapshot,
# and writes the expected provenance of the sub-agents — the seeded commit's
# definition fields, the snapshot's memory and skills — to
# <state-dir>/expect.json, with memory_source. When
# work/benchmark/fixture/CORE.json exists, the snapshot takes MEMORY.md and
# LESSONS.md from fixture/core-memory/ — from <fixture-root>/core-memory/ when
# the root holds its own CORE.json, as a retired core version of a bridge run
# does (the frozen core memory, refused when
# either is missing) and memory_source is "core-frozen", else "live"; CONFIG.md
# is always the live one. --snapshot reuses the snapshot, memory_source and
# expect.json of an earlier state-dir of the same run and seeded commit, so
# every model of a multi-model run gets one identical snapshot.
#
# A slug `adaptive/<slug>` names a fixture under the fixture root's sibling
# adaptive/; it is bundled at the same path as a core one, and its task id is
# <slug>-<phase>, so a slug in both parts is refused. `start` runs at most
# --max-parallel tasks (CONFIG benchmark_max_parallel, else 8; never more than
# the free sub-agent slots) and queues the rest in <state-dir>; `wait` spawns
# queued tasks as running ones end.
#
# `bundle` stages the task's inputs (paths relative to $HOME: the fixture
# directory without manifest.json, work/MEMORY.md, LESSONS.md, CONFIG.md and
# every repo-sourced skill with its cache SHA) and refuses a bundle that holds
# a manifest, a result, or a defect summary of any manifest outside the fixture
# inputs. `start` also refuses a definition history — every commit of every
# local ref and of the seeded commit — that tracks a benchmark path or holds
# such a summary.
#
# A spawn is: `dam agent create cg-bench-<tag>-<task>-<try> --parent <this
# agent>` on this harness and model; every connection the sub-agent holds but
# its model provider revoked (it is made with a copy of the DAM connection);
# the seed bundle and the task bundle sent over `ssh sub-<id>`, checked out
# into its home and unpacked by `benchmark-child.sh unpack`; then `dam run
# --async` with the task's prompt. A spawn that fails after the create deletes
# that sub-agent and leaves the task queued. Every call over the link is
# bounded: a link that goes silent drops after 60 s of unanswered keepalives,
# and on a host with `timeout` a seed ends after CG_BENCH_SEED_S (600) seconds
# and a result read after CG_BENCH_READ_S (60) — a failed spawn, or a failed
# task.
#
# `wait` polls for at most CG_BENCH_WAIT_S (480) seconds: rc 0 when every task
# ended, rc 3 while some still run or wait in the queue, rc 1 when the platform
# refuses a queued spawn (the task stays queued). A task ends when its run is
# done — its result file is read back over the link — or failed, or past
# CG_BENCH_TTL_S (10800) since its spawn (a missing or unreadable spawn time
# counts as past it), which cancels the run; every ended task's sub-agent is
# deleted. `collect` writes each result's raw review and
# skill archive, prints one JSON object (tasks, model, harness_version,
# effort, failed[], mismatches[], undeleted[]) and exits 1 on a failed task, a
# malformed result, a task still queued, provenance that differs from
# <state-dir>/expect.json, or a model other than the one `start` spawned on
# (the id after the provider path, equal in any letter case) — then it writes
# no raw file. With no model recorded in <state-dir> it refuses. `cleanup`
# cancels and deletes every sub-agent its state dirs recorded and did not
# delete; `--stale` deletes this agent's cg-bench-* sub-agents older than
# CG_BENCH_TTL_S, which `start` runs first.
#
# Every spawn names its model: --model, else the session's own
# (lib/harness.sh → cg_harness_model); with neither, `start` refuses. The
# sub-agent gets the served id `dam agent models` lists for this harness: the
# model itself, else its id without a leading path segment (Claude Code's
# `claude/<provider>/<id>` is served as `<provider>/<id>`).
set -u
export LC_ALL=C

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
[ -f "$SCRIPT_DIR/lib/toolpath.sh" ] && . "$SCRIPT_DIR/lib/toolpath.sh" 2>/dev/null
. "$SCRIPT_DIR/lib/common.sh"
. "$SCRIPT_DIR/lib/skills.sh"
. "$SCRIPT_DIR/lib/harness.sh"

HOME_DIR="${HOME:-/home/agent}"
WORK="${WORK_DIR:-$HOME_DIR/work}"
CONFIG="$WORK/CONFIG.md"
BUNDLE_MAX="${CG_BENCH_BUNDLE_MAX:-67108864}"   # bytes of one task bundle
TTL_S="${CG_BENCH_TTL_S:-10800}"                # 3 h from a task's spawn
WAIT_S="${CG_BENCH_WAIT_S:-480}"
POLL_S="${CG_BENCH_POLL_S:-15}"
CREATE_S="${CG_BENCH_CREATE_S:-300}"            # dam agent create --wait
LIMIT="${CG_BENCH_SUBAGENT_LIMIT:-10}"          # sub-agents per parent, Apps counted
SEED_S="${CG_BENCH_SEED_S:-600}"                # one seed over the link
READ_S="${CG_BENCH_READ_S:-60}"                 # one result read over the link
SSH_OPTS="-o BatchMode=yes -o ConnectTimeout=30 -o ServerAliveInterval=15 -o ServerAliveCountMax=4"
SELF="${PLATFORM_AGENT_ID:-}"
PHASES="first rereview"
CORE="$WORK/benchmark/fixture"                  # CORE.json and core-memory/ live here

die() { printf '%s\n' "$*"; exit 1; }

def_ref() { local r; r="$(cfg definition_repo)"; [ -n "$r" ] || r="$(origin_ref "$HOME_DIR")"; printf '%s' "$r"; }

# dam's error output of the last call (one line), for a refusal to relay
DAM_ERRF="$(mktemp "${TMPDIR:-/tmp}/cg-dam-err.XXXXXX")" || exit 1
trap 'rm -f "$DAM_ERRF"' EXIT
dam_err() { grep -v '^[[:space:]]*$' "$DAM_ERRF" 2>/dev/null | head -1 | cut -c1-400; }

check_repos() {
  local wr v
  wr="$(cfg work_repo)"
  if [ -n "$wr" ]; then
    v="$(repo_visibility "$wr")"
    case "$v" in
      (private|internal) ;;
      (public) die "work_repo $wr is public — the sub-agents could read the fixtures' ground truth from the backup; make the repository private";;
      (*) die "work_repo $wr visibility is unreadable — the run cannot show that the backup is private";;
    esac
  fi
  return 0
}

# SEED_SHA = the full SHA of the commit to seed: HEAD, or <sha> fetched from
# the definition remote into the $HOME repository when it is not there yet
seed_commit() { # [sha]
  local want="${1:-HEAD}" d
  git -C "$HOME_DIR" rev-parse --git-dir >/dev/null 2>&1 || die "$HOME_DIR is not a git checkout"
  if ! SEED_SHA="$(git -C "$HOME_DIR" rev-parse -q --verify "$want^{commit}" 2>/dev/null)"; then
    d="$(def_ref)"
    GIT_TERMINAL_PROMPT=0 git -C "$HOME_DIR" fetch -q "https://$(refhost "$d")/$(refslug "$d").git" "$want" >/dev/null 2>&1
    SEED_SHA="$(git -C "$HOME_DIR" rev-parse -q --verify "$want^{commit}" 2>/dev/null)" \
      || die "commit $want is not on $d — push it first and pass its full SHA"
  fi
}

# this agent's sub-agents (dam agent list) → CHILDREN, a JSON array
children() {
  local all
  all="$(dam agent list --json 2>"$DAM_ERRF")" || return 1
  CHILDREN="$(printf '%s' "$all" | jq -c --arg p "$SELF" '[.[]? | select(.parentId == $p)]' 2>/dev/null)" || return 1
  [ -n "$CHILDREN" ]
}

check_platform() {
  local n
  command -v dam >/dev/null 2>&1 || die "no dam CLI here — the sub-agents are made with it, and the DAM connection brings it"
  command -v ssh >/dev/null 2>&1 || die "no ssh client here — the sub-agents are seeded over the machine link (ssh sub-<id>)"
  [ -n "$SELF" ] || die "PLATFORM_AGENT_ID is unset — no agent to make the sub-agents under"
  children || die "dam agent list failed — this agent needs the DAM connection ($(dam_err))"
  n="$(printf '%s' "$CHILDREN" | jq 'length')"
  [ "$n" -lt "$LIMIT" ] || die "no free sub-agent slot: this agent holds $n of $LIMIT — delete one, or wait for a running benchmark"
  return 0
}

check_full() { # [sha]
  check_repos || return 1
  seed_commit "${1:-}"
  check_platform
}

# the served id of <model> for <harness>: the model itself, else the model
# without a leading path segment, as `dam agent models` names it
served_model() { # <model> <harness>
  local m="$1" names
  names="$(dam agent models "$SELF" --harness "$2" --json 2>"$DAM_ERRF" | jq -r '.providers[]?.models[]?.name' 2>/dev/null)" \
    || return 1
  while :; do
    printf '%s\n' "$names" | grep -qxF "$m" && { printf '%s' "$m"; return 0; }
    case "$m" in (*/*/*) m="${m#*/}";; (*) return 1;; esac
  done
}

# the defect summaries of every manifest on disk — core, adaptive, the given
# root, retired ones included: the strings that must never reach a sub-agent
# outside the fixture inputs
truth_patterns() { # <fixture-root> <out-file>
  local r m
  for r in "$1" "$CORE" "$WORK/benchmark/adaptive"; do
    for m in "$r"/*/manifest.json "$r"/retired/*/manifest.json "$r"/retired/*/*/manifest.json; do
      [ -f "$m" ] && jq -r '.defects[]?.summary // empty | select(length >= 16)' "$m" 2>/dev/null
    done
  done | sort -u > "$2"
}

# core-frozen when CORE.json exists (refused without both frozen files), else live
memory_source() {
  [ -f "$CORE/CORE.json" ] || { printf 'live'; return 0; }
  [ -f "$CORE/core-memory/MEMORY.md" ] && [ -f "$CORE/core-memory/LESSONS.md" ] \
    || die "fixture/CORE.json exists but fixture/core-memory/ lacks MEMORY.md or LESSONS.md — restore the frozen core memory before a run"
  printf 'core-frozen'
}

# copies of the files a sub-agent gets besides its fixture, at their
# $HOME-relative paths: work/MEMORY.md, LESSONS.md, CONFIG.md and every
# repo-sourced skill with its cache SHA, the skills under the skills lock
snapshot_skills() { # <dir>
  local f n
  for f in "$HOME_DIR"/.claude/skills/.cache/*.sha; do
    [ -f "$f" ] || continue
    n="${f##*/}"; n="${n%.sha}"
    [ -d "$HOME_DIR/.claude/skills/$n" ] || continue
    mkdir -p "$1/.claude/skills/.cache"
    cp -a "$HOME_DIR/.claude/skills/$n" "$1/.claude/skills/" && cp "$f" "$1/.claude/skills/.cache/" || return 1
  done
  return 0
}
snapshot() { # <dir>
  local f src
  src="$(memory_source)" || die "$src"
  mkdir -p "$1/work" || return 1
  if [ "$src" = core-frozen ]; then
    for f in MEMORY.md LESSONS.md; do cp "$CORE/core-memory/$f" "$1/work/" || return 1; done
  else
    for f in MEMORY.md LESSONS.md; do [ -f "$WORK/$f" ] && cp "$WORK/$f" "$1/work/"; done
  fi
  [ -f "$WORK/CONFIG.md" ] && cp "$WORK/CONFIG.md" "$1/work/"
  with_skills_lock "$HOME_DIR" snapshot_skills "$1"
}

bundle() { # <fixture-dir> <phase> <out.tgz> [snapshot-dir]
  local b="${1%/}" ph="$2" out="$3" snap="${4:-}" slug stage d f n pats hits
  slug="${b##*/}"
  case "$ph" in (first|rereview) ;; (*) die "phase must be first or rereview";; esac
  [ -d "$b" ] || die "no fixture directory $b"
  stage="$(mktemp -d "${TMPDIR:-/tmp}/cg-bench-stage.XXXXXX")" || die "no scratch dir"
  if [ -n "$snap" ]; then cp -a "$snap/." "$stage/" || { rm -rf "$stage"; die "$slug: snapshot copy failed"; }
  else snapshot "$stage" || { rm -rf "$stage"; die "$slug: snapshot failed"; }; fi
  d="$stage/work/benchmark/fixture/$slug"; mkdir -p "$d"
  for f in base head-v1 pr.json diff-v1.patch; do
    [ -e "$b/$f" ] || { rm -rf "$stage"; die "$slug: $f missing"; }; cp -a "$b/$f" "$d/"
  done
  if [ "$ph" = rereview ]; then
    for f in head-v2 diff-v1-v2.patch prior-review.md; do
      [ -e "$b/$f" ] || { rm -rf "$stage"; die "$slug: $f missing"; }; cp -a "$b/$f" "$d/"
    done
  fi
  if [ -n "$(find "$stage" -name manifest.json -o -name RESULTS.md -o -path '*/results/*' | head -1)" ]; then
    rm -rf "$stage"; die "$slug: the bundle holds a manifest or a result"
  fi
  pats="$stage.pats"; truth_patterns "${b%/*}" "$pats"
  if [ -s "$pats" ]; then
    hits="$(cd "$stage" && grep -rIlF -i -f "$pats" --exclude-dir=fixture . 2>/dev/null | head -3 | tr '\n' ' ')"
    [ -z "$hits" ] || { rm -rf "$stage" "$pats"; die "$slug: ground truth (a manifest defect summary) in ${hits% } — remove it before a run"; }
  fi
  rm -f "$pats"
  tar -C "$stage" -czf "$out" . || { rm -rf "$stage"; die "$slug: tar failed"; }
  rm -rf "$stage"
  n="$(wc -c < "$out" | tr -d ' ')"
  [ "$n" -le "$BUNDLE_MAX" ] || die "$slug-$ph: bundle is $n bytes, over $BUNDLE_MAX"
  return 0
}

# the seeded repository: no commit of any local ref or of the seeded commit's
# history — the sub-agent gets that history, and a public remote holds more —
# tracks a benchmark path or holds a defect summary
seed_clean() { # <fixture-root> <sha>
  local pats hits log line
  git -C "$HOME_DIR" log --all "$2" --format= --name-only 2>/dev/null \
    | grep -qE '^work/benchmark/|(^|/)manifest\.json$|(^|/)RESULTS\.md$' \
    && die "the definition history tracks a benchmark fixture or result — it must never leave work/"
  pats="$(mktemp "${TMPDIR:-/tmp}/cg-bench-pats.XXXXXX")"; truth_patterns "$1" "$pats"
  if [ -s "$pats" ]; then
    log="$pats.log"; git -C "$HOME_DIR" log --all "$2" --reverse -p --format='commit %h' > "$log" 2>/dev/null
    line="$(grep -n -m1 -iF -f "$pats" "$log" | cut -d: -f1)"
    if [ -n "$line" ]; then
      hits="$(head -n "$line" "$log" | grep '^commit ' | tail -1 | cut -d' ' -f2)"
      rm -f "$pats" "$log"; die "ground truth (a manifest defect summary) in the definition history: commit ${hits:-unknown}"
    fi
    rm -f "$log"
  fi
  rm -f "$pats"
}

sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -d' ' -f1; else shasum -a 256 | cut -d' ' -f1; fi; }

# the seeded commit as a git bundle, once per state dir: a ref of this run
# names it in $HOME only while the bundle is written
seed_bundle() { # <state-dir> <sha> <tag>
  local st="$1" sha="$2" ref="refs/cg-bench/$3" rc
  [ -s "$st/seed.bundle" ] && [ "$(cat "$st/seed_ref" 2>/dev/null)" = "$ref" ] && return 0
  git -C "$HOME_DIR" update-ref "$ref" "$sha" || die "the seed ref could not be written"
  git -C "$HOME_DIR" bundle create -q "$st/seed.bundle.tmp" "$ref" >/dev/null 2>&1; rc=$?
  git -C "$HOME_DIR" update-ref -d "$ref" 2>/dev/null
  [ "$rc" -eq 0 ] && mv "$st/seed.bundle.tmp" "$st/seed.bundle" || { rm -f "$st/seed.bundle.tmp"; die "the seed bundle could not be written"; }
  printf '%s\n' "$ref" > "$st/seed_ref"
}

# the cap on running sub-agents: a positive integer, else 8
max_parallel() { # [value]
  local v="${1:-$(cfg benchmark_max_parallel)}"
  case "$v" in (''|*[!0-9]*|0*) printf '8';; (*) printf '%s' "$v";; esac
}

# one bounded call over the link: a silent link drops after 4 keepalives of
# 15 s, and the command ends after <seconds> (on a host with `timeout`) — rc
# 255 with a stderr line, the same as a link that does not answer
link() { # <seconds> <sub-agent id> <remote command> — stdin and stdout pass through
  local to=() rc
  command -v timeout >/dev/null 2>&1 && to=(timeout -k 5 "$1")
  # shellcheck disable=SC2086
  ${to[@]+"${to[@]}"} ssh $SSH_OPTS "sub-$2" "$3"; rc=$?
  case "$rc" in (124|137) printf 'the link to %s gave no answer in %ss\n' "$2" "$1" >&2; rc=255;; esac
  return "$rc"
}

# delete one task's sub-agent, once: rc 1 leaves it to `cleanup`
drop_child() { # <state-dir> <task>
  local st="$1" task="$2" id
  id="$(cat "$st/$task.id" 2>/dev/null)"; [ -n "$id" ] || return 0
  [ -f "$st/$task.deleted" ] && return 0
  if dam agent delete "$id" --yes --json >/dev/null 2>"$DAM_ERRF"; then
    : > "$st/$task.deleted"; return 0
  fi
  printf '%s: sub-agent %s not deleted (%s) — benchmark-isolate.sh cleanup %s retries\n' "$task" "$id" "$(dam_err)" "$st"
  return 1
}

# what the sub-agent runs over the link before its prompt: check out the seeded
# commit into its home and unpack the task bundle (benchmark-child.sh unpack)
setup_script() { # <state-dir> <task> <id>
  local st="$1" task="$2" id="$3"
  cat <<EOF
set -eu
d=/tmp/cg-bench
cd "\$HOME"
git config --global --get-all safe.directory 2>/dev/null | grep -qxF "\$HOME" || git config --global --add safe.directory "\$HOME"
[ -d .git ] || git init -q
git fetch -q "\$d/seed.bundle" "$(cat "$st/seed_ref")"
git checkout -q -f --detach FETCH_HEAD
[ "\$(git rev-parse HEAD)" = "$(cat "$st/commit")" ]
CG_BENCHMARK_CHILD=1 CG_BENCH_HARNESS="$(cat "$st/harness")" CG_BENCH_AGENT_ID="$id" \\
  bash "\$HOME/scripts/benchmark-child.sh" unpack "\$d/task.tgz" "$(sha256 < "$st/$task.tgz")"
rm -rf "\$d"
EOF
}

# give a created sub-agent its inputs and its prompt; REASON names a failure
prepare_child() { # <state-dir> <task> <id>
  local st="$1" task="$2" id="$3" conns c left ship out sess h e extra=()
  REASON=""
  conns="$(dam connection list "$id" --json 2>"$DAM_ERRF")" || { REASON="its connections could not be read ($(dam_err))"; return 1; }
  for c in $(printf '%s' "$conns" | jq -r '.[]? | select(.provider == null) | .id' 2>/dev/null); do
    dam connection revoke "$id" --connection "$c" --json >/dev/null 2>"$DAM_ERRF" \
      || { REASON="connection $c could not be revoked ($(dam_err))"; return 1; }
  done
  left="$(dam connection list "$id" --json 2>"$DAM_ERRF" | jq -r '[.[]? | select(.provider == null) | .name] | join(", ")' 2>/dev/null)" \
    || { REASON="its connections could not be read ($(dam_err))"; return 1; }
  [ -z "$left" ] || { REASON="it still holds $left"; return 1; }
  ship="$st/$task.ship"; rm -rf "$ship"; mkdir -p "$ship"
  cp "$st/seed.bundle" "$ship/seed.bundle" && cp "$st/$task.tgz" "$ship/task.tgz" \
    && setup_script "$st" "$task" "$id" > "$ship/setup.sh" || { rm -rf "$ship"; REASON="the inputs could not be staged"; return 1; }
  out="$(tar -C "$ship" -cf - . | link "$SEED_S" "$id" 'd=/tmp/cg-bench; rm -rf "$d" && mkdir -p "$d" && tar -xf - -C "$d" && bash "$d/setup.sh"' 2>&1)" \
    || { rm -rf "$ship"; REASON="the seed over the link failed ($(printf '%s' "$out" | tail -1 | cut -c1-300))"; return 1; }
  rm -rf "$ship"
  h="$(cat "$st/harness")"; e="$(cat "$st/effort" 2>/dev/null)"
  # Claude Code takes the effort as a session setting; pi runs its own default
  [ -n "$e" ] && [ "$h" = claude-code ] && extra=(--setting "effort=$e")
  out="$(dam run "$id" --async --json --prompt-file "$st/$task.prompt" --model "$(cat "$st/dam_model")" \
    ${extra[@]+"${extra[@]}"} 2>"$DAM_ERRF")"
  sess="$(printf '%s' "$out" | jq -r '.sessionId // empty' 2>/dev/null)"
  [ -n "$sess" ] || { REASON="the prompt was refused ($(dam_err))"; return 1; }
  printf '%s\n' "$sess" > "$st/$task.session"
}

# spawn one built task: one create per attempt, kept at once; rc 1 on a
# refusal, with the task still queued and any sub-agent made for it deleted
spawn() { # <state-dir> <task>
  local st="$1" task="$2" tries name out id
  tries=$(( $(cat "$st/$task.tries" 2>/dev/null || printf 0) + 1 )); printf '%s\n' "$tries" > "$st/$task.tries"
  name="cg-bench-$(cat "$st/tag")-$task-$tries"
  out="$(dam agent create "$name" --parent "$SELF" --harness "$(cat "$st/harness")" --model "$(cat "$st/dam_model")" \
    --description "code-guardian benchmark task $task of run $(cat "$st/ts"); deleted when the task ends" \
    --wait --timeout "$CREATE_S" --json 2>"$DAM_ERRF")"
  id="$(printf '%s' "$out" | jq -r '.id // empty' 2>/dev/null)"
  if [ -z "$id" ]; then printf '%s: spawn refused — %s\n' "$task" "$(dam_err)"; return 1; fi
  printf '%s\n' "$id" > "$st/$task.id"; date -u +%s > "$st/$task.spawned"; rm -f "$st/$task.deleted"
  if ! prepare_child "$st" "$task" "$id"; then
    printf '%s: spawn failed — %s\n' "$task" "$REASON"
    # a sub-agent that stays is cleanup's (<state-dir>/orphans), never polled
    drop_child "$st" "$task" || printf '%s\n' "$id" >> "$st/orphans"
    rm -f "$st/$task.id" "$st/$task.spawned" "$st/$task.deleted" "$st/$task.session"
    return 1
  fi
  rm -f "$st/$task.queued" "$st/$task.tgz"
  printf 'spawned %s -> %s\n' "$task" "$id"
}

# spawn queued tasks, oldest first, while fewer than <cap> run
fill_slots() { # <state-dir> <running> <cap>
  local st="$1" running="$2" cap="$3" task f
  for task in $(for f in "$st"/*.queued; do [ -f "$f" ] && printf '%s %s\n' "$(cat "$f")" "${f##*/}"; done \
                | sort -n | while read -r _ t; do printf '%s\n' "${t%.queued}"; done); do
    [ "$running" -lt "$cap" ] || break
    spawn "$st" "$task" || return 1
    running=$((running + 1))
  done
}

# the sub-agents a state dir made and did not delete, as a JSON array
own_ids() { # <state-dir>
  local f t
  { for f in "$1"/*.id; do
      [ -f "$f" ] || continue; t="${f%.id}"
      [ -f "$t.deleted" ] || cat "$f"
    done
    cat "$1/orphans" 2>/dev/null; } | jq -R 'select(length > 0)' | jq -cs .
}

# this agent's cg-bench-* sub-agents older than TTL_S: what a crashed run left
sweep_stale() {
  local id now
  children || { printf 'stale sweep skipped: dam agent list failed (%s)\n' "$(dam_err)"; return 0; }
  now="$(date -u +%s)"
  for id in $(printf '%s' "$CHILDREN" | jq -r --argjson now "$now" --argjson ttl "$TTL_S" '.[]
      | select((.name // "") | startswith("cg-bench-"))
      | select(((.createdAt // "") | sub("\\.[0-9]+Z$"; "Z") | try fromdateiso8601 catch $now) <= ($now - $ttl))
      | .id' 2>/dev/null); do
    if dam agent delete "$id" --yes --json >/dev/null 2>"$DAM_ERRF"; then printf 'deleted stale sub-agent %s\n' "$id"
    else printf 'stale sub-agent %s not deleted (%s)\n' "$id" "$(dam_err)"; fi
  done
  return 0
}

start() {
  local model="" effort="" only="" commit="" branch="" cap="" from="" seen st ts root aroot arg slug dir ph task nonce tgz sha h prompt n seq running f src tries free served
  while [ "$#" -gt 0 ]; do
    case "$1" in
      (--commit) commit="$2"; shift 2;;
      (--branch) branch="$2"; shift 2;;
      (--model) model="$2"; shift 2;;
      (--effort) effort="$2"; shift 2;;
      (--only) only="$only $2"; shift 2;;
      (--max-parallel) cap="$2"; shift 2
        case "$cap" in (''|*[!0-9]*|0*) die "--max-parallel $cap is not a positive integer";; esac;;
      (--snapshot) from="${2%/}"; shift 2;;
      (*) break;;
    esac
  done
  [ "$#" -ge 4 ] || die "usage: benchmark-isolate.sh start [--commit sha [--branch name]] [--model m] [--effort e] [--max-parallel n] [--snapshot state-dir] [--only task]… <state-dir> <ts> <fixture-root> <slug|adaptive/slug>…"
  st="$1" ts="$2" root="${3%/}"; shift 3
  aroot="${root%/*}/adaptive"
  # a retired core version as the root (the old core of a bridge run) bundles
  # its own frozen memory, never the current core's
  [ -f "$root/CORE.json" ] && CORE="$root"
  cap="$(max_parallel "$cap")"
  # every slug resolves to one fixture directory and one task id prefix
  seen=" "
  for arg in "$@"; do
    case "$arg" in
      (adaptive/*) slug="${arg#adaptive/}"; dir="$aroot/$slug"
        [ ! -d "$root/$slug" ] || die "adaptive fixture $slug collides with core fixture $slug — rename one; task ids must be unique";;
      (*) slug="$arg"; dir="$root/$slug";;
    esac
    case "$slug" in (''|*/*|.*) die "bad fixture slug $arg";; esac
    case "$seen" in (*" $slug "*) die "fixture $slug named twice";; esac
    seen="$seen$slug "
    [ -d "$dir" ] || die "no fixture directory $dir"
  done
  if [ -n "$from" ]; then
    [ -d "$from/snapshot" ] && [ -f "$from/expect.json" ] && [ -f "$from/memory_source" ] \
      || die "--snapshot $from holds no snapshot (snapshot/, expect.json, memory_source) — start that state-dir first"
  fi
  # a sub-agent naming no model runs on its own default, not on this session's
  # model, so every spawn names one
  [ -n "$model" ] || model="$(cg_harness_model)"
  [ -n "$model" ] || die "no model for the sub-agents: pass --model <this session's provider-qualified model>"
  case "$model" in (*?/?*) ;; (*) die "--model $model is not provider-qualified (<provider>/<id>)";; esac
  check_full "$commit" || return 1
  sha="$SEED_SHA"
  h="$(cg_harness)"
  served="$(served_model "$model" "$h")" \
    || die "model $model is not served to $h sub-agents of this agent (dam agent models $SELF --harness $h) $(dam_err)"
  [ -z "$from" ] || [ "$(cat "$from/commit" 2>/dev/null)" = "$sha" ] \
    || die "--snapshot $from seeded another commit — one run seeds one commit"
  seed_clean "$root" "$sha" || return 1
  mkdir -p "$st" || die "cannot create $st"
  st="$(cd "$st" && pwd)"
  [ ! -f "$st/commit" ] || [ "$(cat "$st/commit")" = "$sha" ] \
    || die "$st seeded commit $(head -c 12 "$st/commit") — a retry seeds the same commit"
  [ ! -f "$st/model" ] || [ "$(cat "$st/model")" = "$model" ] \
    || die "$st spawned on $(cat "$st/model") — a retry spawns on the same model"
  sweep_stale
  children || die "dam agent list failed ($(dam_err))"
  # the slots this run's own sub-agents do not hold: the cap of what runs at once
  free=$(( LIMIT - $(printf '%s' "$CHILDREN" | jq --argjson own "$(own_ids "$st")" '[.[] | select(.id as $i | $own | index($i) | not)] | length') ))
  [ "$free" -gt 0 ] || die "no free sub-agent slot: this agent holds $((LIMIT - free)) of $LIMIT"
  [ "$cap" -le "$free" ] || cap="$free"
  printf '%s\n' "$ts" > "$st/ts"; printf '%s\n' "$effort" > "$st/effort"; printf '%s\n' "$sha" > "$st/commit"
  printf '%s\n' "$model" > "$st/model"; printf '%s\n' "$served" > "$st/dam_model"; printf '%s\n' "$h" > "$st/harness"
  printf '%s\n' "$cap" > "$st/max_parallel"
  [ -s "$st/tag" ] || printf '%s' "$st" | sha256 | cut -c1-8 > "$st/tag"
  seed_bundle "$st" "$sha" "$(cat "$st/tag")"
  # one snapshot per run, so every task — a retry included — gets the same
  # memory and skills, and the expected provenance describes exactly them
  if [ -n "$from" ]; then
    if [ ! -d "$st/snapshot" ]; then
      cp -a "$from/snapshot" "$st/snapshot.tmp" && mv "$st/snapshot.tmp" "$st/snapshot" \
        || { rm -rf "$st/snapshot.tmp"; die "the snapshot copy from $from failed"; }
    fi
    cp "$from/memory_source" "$st/memory_source" && cp "$from/expect.json" "$st/expect.json" \
      || die "the expected provenance could not be copied from $from"
  else
    if [ ! -d "$st/snapshot" ]; then
      src="$(memory_source)" || die "$src"
      snapshot "$st/snapshot.tmp" && mv "$st/snapshot.tmp" "$st/snapshot" || { rm -rf "$st/snapshot.tmp"; die "the input snapshot failed"; }
      printf '%s\n' "$src" > "$st/memory_source"
    fi
    src="$(cat "$st/memory_source" 2>/dev/null)"; [ -n "$src" ] || src=live
    if [ -z "$commit" ]; then
      bash "$SCRIPT_DIR/benchmark-provenance.sh" --state-root "$st/snapshot" "$WORK/benchmark" > "$st/expect.json.tmp"
    else
      bash "$SCRIPT_DIR/benchmark-provenance.sh" --commit "$sha" ${branch:+--branch "$branch"} \
        --state-root "$st/snapshot" "$WORK/benchmark" > "$st/expect.json.tmp"
    fi
    jq --arg m "$src" '. + {memory_source: $m}' "$st/expect.json.tmp" > "$st/expect.json" 2>/dev/null
    rm -f "$st/expect.json.tmp"
  fi
  jq -e 'type == "object"' "$st/expect.json" >/dev/null 2>&1 || die "the expected provenance could not be written"
  n=0; seq="$(cat "$st/qseq" 2>/dev/null)"; case "$seq" in (''|*[!0-9]*) seq=0;; esac
  for arg in "$@"; do
    case "$arg" in (adaptive/*) slug="${arg#adaptive/}"; dir="$aroot/$slug";; (*) slug="$arg"; dir="$root/$slug";; esac
    for ph in $PHASES; do
      task="$slug-$ph"
      [ -z "$only" ] || case " $only " in (*" $task "*) ;; (*) continue;; esac
      # a retry replaces the task's state; a sub-agent of the earlier attempt goes first
      if [ -f "$st/$task.id" ] && [ ! -f "$st/$task.deleted" ]; then
        drop_child "$st" "$task" || die "$task: the earlier attempt's sub-agent is still there"
      fi
      tries="$(cat "$st/$task.tries" 2>/dev/null)"
      rm -rf "$st/$task".*
      [ -z "$tries" ] || printf '%s\n' "$tries" > "$st/$task.tries"
      nonce="bench-$ts-$task"
      tgz="$st/$task.tgz"
      bundle "$dir" "$ph" "$tgz" "$st/snapshot" || return 1
      prompt="$(sed -e "s/{{SLUG}}/$slug/g" -e "s/{{PHASE}}/$ph/g" -e "s/{{TS}}/$ts/g" -e "s/{{NONCE}}/$nonce/g" \
        "$SCRIPT_DIR/templates/benchmark-child.md")"
      printf '%s\n' "$prompt" > "$st/$task.prompt" || die "$task: prompt not written"
      seq=$((seq + 1)); printf '%s\n' "$seq" > "$st/$task.queued"; printf '%s\n' "$nonce" > "$st/$task.nonce"
      n=$((n + 1))
    done
  done
  printf '%s\n' "$seq" > "$st/qseq"
  [ "$n" -gt 0 ] || die "no task matches${only:+ --only$only}"
  # tasks spawned earlier and not seen ending hold their slot until wait sees them end
  running=0
  for f in "$st"/*.id; do
    [ -f "$f" ] || continue; task="${f##*/}"; task="${task%.id}"
    [ -f "$st/$task.result.json" ] || [ -f "$st/$task.failed" ] || running=$((running + 1))
  done
  fill_slots "$st" "$running" "$cap" || exit 1
  n="$(ls "$st" | grep -c '\.queued$')"
  [ "$n" -eq 0 ] || printf 'queued %s task(s) — wait spawns them as running ones end (max %s at once)\n' "$n" "$cap"
}

# a done run's result file, read back over the link (a sleeping sub-agent is
# woken once); rc 1 with the reason in <task>.failed
fetch_result() { # <state-dir> <task> <view>
  local st="$1" task="$2" view="$3" id slug ph f rc
  id="$(cat "$st/$task.id")"; ph="${task##*-}"; slug="${task%-*}"
  f="\$HOME/work/benchmark/.result-$slug-$ph.json"
  # cat exits 1 on a missing file; link exits 255 when the link does not answer
  link "$READ_S" "$id" "cat \"$f\"" < /dev/null > "$st/$task.result.tmp" 2>/dev/null; rc=$?
  if [ "$rc" -eq 255 ]; then
    dam agent wake "$id" >/dev/null 2>&1
    link "$READ_S" "$id" "cat \"$f\"" < /dev/null > "$st/$task.result.tmp" 2>/dev/null; rc=$?
  fi
  if [ "$rc" -eq 0 ] && jq -e 'type == "object"' "$st/$task.result.tmp" >/dev/null 2>&1; then
    mv "$st/$task.result.tmp" "$st/$task.result.json"; return 0
  fi
  rm -f "$st/$task.result.tmp"
  if [ "$rc" -eq 255 ]; then
    printf 'the result could not be read: the link to %s does not answer\n' "$id" > "$st/$task.failed"
  else
    printf '%s' "$view" | jq -r '"the run ended (\(.result.stopReason // "unknown")) with no result file: \((.result.finalText // "") | .[0:200])"' \
      > "$st/$task.failed" 2>/dev/null || printf 'the run ended with no result file\n' > "$st/$task.failed"
  fi
  return 1
}

wait_all() { # <state-dir>
  local st="$1" deadline f task id sess view status running done_n failed_n total unanswered queued cap before now spawned
  cap="$(max_parallel "$(cat "$st/max_parallel" 2>/dev/null)")"
  deadline=$(( $(date -u +%s) + WAIT_S ))
  while :; do
    running=0 done_n=0 failed_n=0 total=0 unanswered=0
    for f in "$st"/*.id; do
      [ -f "$f" ] || continue
      total=$((total + 1)); task="${f##*/}"; task="${task%.id}"
      if [ -f "$st/$task.result.json" ]; then done_n=$((done_n + 1)); continue; fi
      if [ -f "$st/$task.failed" ]; then failed_n=$((failed_n + 1)); continue; fi
      id="$(cat "$f")"; sess="$(cat "$st/$task.session" 2>/dev/null)"
      view="$(dam run get "$id" "$sess" --json 2>"$DAM_ERRF")"
      status="$(printf '%s' "$view" | jq -r '.status // empty' 2>/dev/null)"
      case "$status" in (''|none) grep -qi 'interrupted' "$DAM_ERRF" 2>/dev/null && status=interrupted;; esac
      now="$(date -u +%s)"
      case "$status" in
        (done)
          if fetch_result "$st" "$task" "$view"; then done_n=$((done_n + 1)); else failed_n=$((failed_n + 1)); fi
          drop_child "$st" "$task";;
        (interrupted)
          printf '%s\n' "$(dam_err)" > "$st/$task.failed"; failed_n=$((failed_n + 1)); drop_child "$st" "$task";;
        (*)
          spawned="$(cat "$st/$task.spawned" 2>/dev/null)"
          case "$spawned" in (''|*[!0-9]*) spawned=0;; esac   # unreadable: past the deadline
          if [ $((now - spawned)) -ge "$TTL_S" ]; then
            dam run cancel "$id" "$sess" >/dev/null 2>&1
            printf 'deadline: no result %ss after the spawn\n' "$TTL_S" > "$st/$task.failed"
            failed_n=$((failed_n + 1)); drop_child "$st" "$task"
          else
            running=$((running + 1)); [ "$status" = pending ] || unanswered=$((unanswered + 1))
          fi;;
      esac
    done
    # queued tasks take the slots that ended tasks freed
    before="$(ls "$st" | grep -c '\.queued$')"
    fill_slots "$st" "$running" "$cap" || { printf 'the task stays queued — call wait again, or retry it with start --only\n'; return 1; }
    queued="$(ls "$st" | grep -c '\.queued$')"
    running=$((running + before - queued))
    total=0; for f in "$st"/*.id "$st"/*.queued; do [ -f "$f" ] && total=$((total + 1)); done
    [ "$total" -gt 0 ] || die "no spawned task in $st"
    if [ "$running" -eq 0 ] && [ "$queued" -eq 0 ]; then
      printf 'all %s task(s) ended: %s done, %s failed\n' "$total" "$done_n" "$failed_n"; return 0
    fi
    if [ "$(date -u +%s)" -ge "$deadline" ]; then
      printf '%s of %s task(s) still running, %s queued (%s done, %s failed%s) — call wait again\n' "$running" "$total" "$queued" "$done_n" "$failed_n" \
        "$([ "$unanswered" -gt 0 ] && printf '; %s status read(s) got no answer' "$unanswered")"
      return 3
    fi
    sleep "$POLL_S"
  done
}

collect() { # <state-dir> <raw-dir>
  local st="$1" raw="$2" exp="$1/expect.json" ts asked want f task slug ph r out="[]" bad undeleted
  ts="$(cat "$st/ts" 2>/dev/null)"; [ -n "$ts" ] || die "no run timestamp in $st"
  # the effort start passed stands in where a sub-agent's harness exposes none
  asked="$(cat "$st/effort" 2>/dev/null)"
  # start records the spawn model before any spawn: without it, nothing proves the sub-agents' model
  want="$(cat "$st/model" 2>/dev/null)"; [ -n "$want" ] || die "no spawn model in $st"
  jq -e 'type == "object"' "$exp" >/dev/null 2>&1 || die "expected provenance unreadable: $exp"
  mkdir -p "$raw"
  undeleted="$(own_ids "$st")"
  for f in "$st"/*.queued; do
    [ -f "$f" ] || continue
    task="${f##*/}"; task="${task%.queued}"
    out="$(printf '%s' "$out" | jq --arg t "$task" '. + [{task: $t, failed: "queued, never spawned"}]')"
  done
  for f in "$st"/*.id; do
    [ -f "$f" ] || continue
    task="${f##*/}"; task="${task%.id}"; ph="${task##*-}"; slug="${task%-*}"
    r="$st/$task.result.json"
    if [ ! -f "$r" ]; then
      out="$(printf '%s' "$out" | jq --arg t "$task" --arg why "$(cat "$st/$task.failed" 2>/dev/null || printf 'not ended')" \
        '. + [{task: $t, failed: $why}]')"; continue
    fi
    bad="$(jq -r 'if (.review | type) == "string" and (.review | length) > 0
        and (.measure.seconds | type) == "number"
        and (.measure.tokens == null or (.measure.tokens | type) == "object")
        and (.suppressed | type) == "number" and (.model | type) == "string"
        and (.provenance | type) == "object" and (.skills | type) == "object"
      then "" else "malformed result" end' "$r" 2>/dev/null || printf 'unparsable result')"
    if [ -n "$bad" ]; then
      out="$(printf '%s' "$out" | jq --arg t "$task" --arg why "$bad" '. + [{task: $t, failed: $why}]')"; continue
    fi
    out="$(printf '%s' "$out" | jq --arg t "$task" --arg s "$slug" --arg ph "$ph" --arg id "$(cat "$f")" \
      --arg asked "${asked:-}" --arg want "${want:-}" --slurpfile res "$r" --slurpfile e "$exp" "$MODEL_JQ"'
      $res[0] as $r | $e[0] as $x
      | ($r.provenance | if (.effort // "unknown") == "unknown" and $asked != "" then .effort = $asked else . end) as $p
      | ([ ("definition_version", "memory_sha", "skill_sources")
           | select(($p[.] // null) != ($x[.] // null)) ]
         + (if ($p.definition_ref.sha // null) != ($x.definition_ref.sha // null) then ["definition_ref.sha"] else [] end)
         + (if ($p.effort // "unknown") != "unknown" and ($x.effort // "unknown") != "unknown"
               and $p.effort != $x.effort then ["effort"] else [] end)
         + (if ($r.model | model_key) != ($want | model_key) then ["model"] else [] end)) as $diff
      | . + [{task: $t, slug: $s, phase: $ph, spawn: $id,
              seconds: $r.measure.seconds, tokens: $r.measure.tokens, suppressed: $r.suppressed,
              model: $r.model, harness_version: ($p.harness_version // null), effort: ($p.effort // "unknown"),
              differs: $diff}]')"
  done
  printf '%s' "$out" | jq --argjson u "$undeleted" '
    [.[] | select(has("failed") | not)] as $ok
    | {tasks: (reduce $ok[] as $t ({}; .[$t.slug][$t.phase] =
        {seconds: $t.seconds, tokens: $t.tokens, suppressed: $t.suppressed, spawn: $t.spawn})),
       model: ([$ok[].model] | unique | if length == 1 then .[0] else null end),
       harness_version: ([$ok[].harness_version] | unique | if length == 1 then .[0] else null end),
       effort: ([$ok[].effort] | unique | if length == 1 then .[0] else null end),
       failed: [.[] | select(has("failed")) | {task, reason: .failed}],
       mismatches: ([$ok[] | select(.differs | length > 0) | {task, fields: .differs}]
         + (if ([$ok[].model] | unique | length) > 1 then [{task: "all", fields: ["model"]}] else [] end)
         + (if ([$ok[].effort] | unique | length) > 1 then [{task: "all", fields: ["effort"]}] else [] end)),
       undeleted: $u}' \
    | tee "$st/collected.json"
  jq -e '(.failed | length) == 0 and (.mismatches | length) == 0' "$st/collected.json" >/dev/null || return 1
  # raw files only for a clean collection: results/raw is append-only, and an
  # aborted run records nothing
  for f in "$st"/*.result.json; do
    task="${f##*/}"; task="${task%.result.json}"
    jq -r '.review' "$f" > "$raw/$ts-$task.md"
    rm -rf "$raw/$ts-$task-skills"; mkdir -p "$raw/$ts-$task-skills"
    jq -r '.skills | keys[]' "$f" | while IFS= read -r p; do
      case "$p" in (/*|*..*|'') continue;; esac
      mkdir -p "$raw/$ts-$task-skills/$(dirname "$p")"
      jq -r --arg p "$p" '.skills[$p] | tostring' "$f" > "$raw/$ts-$task-skills/$p"
    done
  done
}

# every sub-agent the state dirs recorded and did not delete: its run
# cancelled, then deleted; rc 1 when one stays
cleanup() { # <state-dir>…
  local st f task id rc=0 left
  for st in "$@"; do
    [ -d "$st" ] || continue
    if [ -s "$st/orphans" ]; then
      left=""
      for id in $(cat "$st/orphans"); do
        if dam agent delete "$id" --yes --json >/dev/null 2>"$DAM_ERRF"; then printf 'deleted %s\n' "$id"
        else left="$left$id"$'\n'; rc=1; printf 'sub-agent %s not deleted (%s)\n' "$id" "$(dam_err)"; fi
      done
      printf '%s' "$left" > "$st/orphans"
    fi
    for f in "$st"/*.id; do
      [ -f "$f" ] || continue
      task="${f##*/}"; task="${task%.id}"; id="$(cat "$f")"
      [ -f "$st/$task.deleted" ] && continue
      [ -f "$st/$task.result.json" ] || [ -f "$st/$task.failed" ] \
        || dam run cancel "$id" "$(cat "$st/$task.session" 2>/dev/null)" >/dev/null 2>&1
      if drop_child "$st" "$task"; then printf 'deleted %s (%s)\n' "$id" "$task"; else rc=1; fi
    done
  done
  return "$rc"
}

ACTION="${1:-}"; shift 2>/dev/null || true
case "$ACTION" in
  (check)
    case "${1:-}" in
      (repos) check_repos;;
      (--commit) [ -n "${2:-}" ] || die "usage: benchmark-isolate.sh check --commit <sha>"; check_full "$2";;
      (*) check_full;;
    esac;;
  (bundle)
    [ "$#" -eq 3 ] || die "usage: benchmark-isolate.sh bundle <fixture-dir> <first|rereview> <out.tgz>"
    bundle "$@";;
  (start) start "$@";;
  (wait)
    [ "$#" -eq 1 ] || die "usage: benchmark-isolate.sh wait <state-dir>"
    wait_all "$1";;
  (collect)
    [ "$#" -eq 2 ] || die "usage: benchmark-isolate.sh collect <state-dir> <raw-dir>"
    collect "$@";;
  (cleanup)
    [ "$#" -ge 1 ] || die "usage: benchmark-isolate.sh cleanup <state-dir>… | --stale"
    if [ "$1" = --stale ]; then [ -n "$SELF" ] || die "PLATFORM_AGENT_ID is unset"; sweep_stale
    else cleanup "$@"; fi;;
  (*) printf 'usage: benchmark-isolate.sh check [repos] | bundle | start | wait | collect | cleanup (see the header)\n' >&2; exit 2;;
esac
