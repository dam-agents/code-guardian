#!/usr/bin/env bash
# benchmark isolation — benchmark-isolate.sh (check, bundle, start, wait,
# collect, cleanup) and benchmark-child.sh (unpack, report): the repository
# gate, a bundle that never carries ground truth, the throwaway sub-agent a
# task gets (dam create, revoked connections, the seed over the link, the
# prompt), the result read back and the sub-agent deleted, the provenance
# check, and the sub-agent guards of preflight.sh and work-backup.sh.
# Contract: docs/benchmark.md → Isolation. The dam CLI and ssh are stubbed
# below, per case, from the calls the script makes.
. "$(dirname "$0")/helpers.sh"

ISO="$REPO_ROOT/scripts/benchmark-isolate.sh"
CHILD="$REPO_ROOT/scripts/benchmark-child.sh"
SELF_ID="agent-0123456789abcdef"
SUMMARY="token compared with == instead of a constant-time check"
M=claude/ibm/aws/claude-sonnet-5-5           # Claude Code's model id …
SERVED=ibm/aws/claude-sonnet-5-5             # … as `dam agent models` serves it
sub() { printf 'agent-%016d' "$1"; }         # the id of the n-th sub-agent the stub makes

vis_fx() { printf '{"visibility":"%s"}' "$2" | fx "api --hostname github.com repos/$1"; }

# the dam CLI: agents in $DAM_DIR/agents.json (create appends, delete drops),
# every call in $DAM_DIR/log; a <name>.err file makes that call fail with it
write_dam_stub() {
  cat > "$SANDBOX/bin/dam" <<'STUB'
#!/usr/bin/env bash
D="${DAM_DIR:?}"; printf '%s\n' "$*" >> "$D/log"
agents() { cat "$D/agents.json" 2>/dev/null || printf '[]'; }
put() { cat > "$D/agents.json.tmp" && mv "$D/agents.json.tmp" "$D/agents.json"; }
case "$1 ${2:-}" in
  ("agent list") agents;;
  ("agent models") cat "$D/models.json";;
  ("agent create")
    [ -f "$D/create.err" ] && { cat "$D/create.err" >&2; exit 1; }
    name="$3"; shift 3; parent=""
    while [ "$#" -gt 0 ]; do case "$1" in (--parent) parent="$2"; shift 2;; (*) shift;; esac; done
    n=$(( $(cat "$D/seq" 2>/dev/null || printf 0) + 1 )); printf '%s\n' "$n" > "$D/seq"
    id="$(printf 'agent-%016d' "$n")"
    agents | jq --arg i "$id" --arg n "$name" --arg p "$parent" --arg t "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" \
      '. + [{id: $i, name: $n, parentId: $p, createdAt: $t, state: "running"}]' | put
    printf '{"id":"%s","name":"%s","state":"running","parentId":"%s"}\n' "$id" "$name" "$parent";;
  ("agent delete")
    [ -f "$D/delete.err" ] && { cat "$D/delete.err" >&2; exit 1; }
    agents | jq --arg i "$3" '[.[] | select(.id != $i)]' | put
    printf '{"deleted":true,"id":"%s"}\n' "$3";;
  ("agent wake") :;;
  ("connection list")
    jq -n --arg r "$(cat "$D/revoked-$3" 2>/dev/null)" \
      '[{id: "conn-dam", name: "DAM", templateId: "dam"}, {id: "conn-cb", name: "curve-bender", provider: {alias: "cb"}}]
       | map(select(.id as $i | ($r | split("\n") | index($i)) | not))';;
  ("connection revoke")
    id="$3"; shift 3
    while [ "$#" -gt 0 ]; do
      case "$1" in (--connection) [ -f "$D/revoke.noop" ] || printf '%s\n' "$2" >> "$D/revoked-$id"; shift 2;; (*) shift;; esac
    done
    printf '{"ok":true}\n';;
  ("run get")
    f="$D/run-$3"
    [ -f "$f.err" ] && { cat "$f.err" >&2; exit 1; }
    k=$(( $(cat "$f.k" 2>/dev/null || printf 0) + 1 )); printf '%s\n' "$k" > "$f.k"
    if [ -f "$f.$k.json" ]; then cat "$f.$k.json"; elif [ -f "$f.json" ]; then cat "$f.json"; else printf '{"status":"pending"}\n'; fi;;
  ("run cancel") :;;
  (run\ *)
    [ -f "$D/run.err" ] && { cat "$D/run.err" >&2; exit 1; }
    id="$2"; shift 2
    while [ "$#" -gt 0 ]; do case "$1" in (--prompt-file) cp "$2" "$D/prompt-$id"; shift 2;; (*) shift;; esac; done
    printf '{"status":"pending","sessionId":"sess-%s"}\n' "$id";;
  (*) printf 'dam stub: unhandled %s\n' "$*" >&2; exit 2;;
esac
STUB
  chmod +x "$SANDBOX/bin/dam"
}

# ssh into sub-<id>: the setup call keeps its stdin in $SSH_DIR/<id>.tar and,
# under SSH_EXEC=1, runs it in $SSH_DIR/<id>/home; any other call runs there;
# under SSH_HANG=1 every call hangs (a link that stops answering)
write_ssh_stub() {
  cat > "$SANDBOX/bin/ssh" <<'STUB'
#!/usr/bin/env bash
S="${SSH_DIR:?}"; host=""
while [ "$#" -gt 0 ]; do case "$1" in (-o) shift 2;; (sub-*) host="$1"; shift; break;; (*) shift;; esac; done
id="${host#sub-}"; cmd="$*"; printf '%s %s\n' "$id" "$cmd" >> "$S/log"
[ "${SSH_HANG:-0}" = 1 ] && exec sleep 60
mkdir -p "$S/$id/home"
case "$cmd" in
  (d=/tmp/cg-bench*)
    cat > "$S/$id.tar"
    [ "${SSH_SETUP_RC:-0}" = 0 ] || { printf 'setup failed on the sub-agent\n' >&2; exit "$SSH_SETUP_RC"; }
    [ "${SSH_EXEC:-0}" = 1 ] || exit 0
    d="$S/$id/cg-bench"; rm -rf "$d"; mkdir -p "$d"; tar -xf "$S/$id.tar" -C "$d"
    sed "s#/tmp/cg-bench#$d#g" "$d/setup.sh" > "$d/setup.local.sh"
    HOME="$S/$id/home" bash "$d/setup.local.sh";;
  (*) HOME="$S/$id/home" bash -c "$cmd";;
esac
STUB
  chmod +x "$SANDBOX/bin/ssh"
}

# a fixture set of one slug, a definition checkout at $FAKE_HOME, and a
# platform where this agent holds no sub-agent and the model is served
iso_case() { # <case> [config lines…]
  new_case "$1"; shift
  base_config '- work_repo: acme/cg-state' '- definition_repo: acme/cg-def' "$@"
  printf '# Memory\n' > "$WORK/MEMORY.md"; printf '# Lessons\n' > "$WORK/LESSONS.md"
  F="$WORK/benchmark/fixture/ts-api"
  mkdir -p "$F/base" "$F/head-v1" "$F/head-v2"
  printf 'a\n' > "$F/base/a.ts"; printf 'b\n' > "$F/head-v1/a.ts"; printf 'c\n' > "$F/head-v2/a.ts"
  printf '{"number":0}' > "$F/pr.json"; : > "$F/diff-v1.patch"; : > "$F/diff-v1-v2.patch"
  printf 'prior\n' > "$F/prior-review.md"
  jq -n --arg s "$SUMMARY" '{fixture:"ts-api", defects:[{id:"D01", file:"a.ts", summary:$s}]}' > "$F/manifest.json"
  mkdir -p "$FAKE_HOME/.claude/skills/.cache" "$FAKE_HOME/.claude/skills/sec-check"
  printf 'skill\n' > "$FAKE_HOME/.claude/skills/sec-check/SKILL.md"
  printf 'abc123' > "$FAKE_HOME/.claude/skills/.cache/sec-check.sha"
  mkdir -p "$FAKE_HOME/docs"
  printf 'definition\n' > "$FAKE_HOME/docs/x.md"
  git -C "$FAKE_HOME" init -q
  git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t add docs
  git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t commit -qm def
  HEAD_SHA="$(git -C "$FAKE_HOME" rev-parse HEAD)"
  vis_fx acme/cg-state private
  DAM_DIR="$SANDBOX/dam"; SSH_DIR="$SANDBOX/ssh"; mkdir -p "$SANDBOX/bin" "$DAM_DIR" "$SSH_DIR"
  write_dam_stub; write_ssh_stub
  printf '[]' > "$DAM_DIR/agents.json"
  jq -n --arg m "$SERVED" '{harness: "claude-code", providers: [{alias: "ibm", models: [{name: $m}, {name: "ibm/aws/claude-opus-5-5"}]}]}' \
    > "$DAM_DIR/models.json"
  : > "$DAM_DIR/log"; : > "$SSH_DIR/log"
}
iso_env() { env -u PI_CODING_AGENT -u PLATFORM_HARNESS -u PI_MODEL GH_HOST="" WORK_DIR="$WORK" HOME="$FAKE_HOME" TMPDIR="$SANDBOX" \
  PATH="$SANDBOX/bin:$T_DIR/bin:$PATH" DAM_DIR="$DAM_DIR" SSH_DIR="$SSH_DIR" PLATFORM_AGENT_ID="$SELF_ID" \
  CLAUDECODE=1 CLAUDE_EFFORT=high CG_BENCH_POLL_S=0 "$@"; }
iso() { OUT="$(iso_env bash "$ISO" "$@" 2>>"$STDERR_LOG")"; RC=$?; }
creates() { grep -c '^agent create ' "$DAM_DIR/log"; }
deletes() { grep -c '^agent delete ' "$DAM_DIR/log"; }
# a file of the task bundle the n-th sub-agent got over the link
bundle_file() { # <n> <path in bundle>
  tar -xOf "$SSH_DIR/$(sub "$1").tar" ./task.tgz | tar -xzOf - "$2"; }

# --- check ---------------------------------------------------------------------
iso_case check_repos_ok
iso check repos
check_eq "$RC:$OUT" "0:" 'a private work repo passes silently'

iso_case check_repos_public_work_repo
vis_fx acme/cg-state public
iso check repos
check_eq "$RC" 1 'a public work repo blocks the run'
assert_out_contains 'work_repo acme/cg-state is public' 'the reason names the repository'

iso_case check_repos_unreadable_work_repo
rm -f "$GH_FIXTURES/$(fx_for 'api --hostname github.com repos/acme/cg-state')"
fx_fail 'api --hostname github.com repos/acme/cg-state'
iso check repos
check_eq "$RC" 1 'an unreadable visibility is no proof of privacy'
assert_out_contains 'visibility is unreadable' 'the reason says so'

iso_case check_full_ok
iso check
check_eq "$RC:$OUT" "0:" 'the checkout, dam, ssh and a free sub-agent slot pass; the definition repo needs no read'

iso_case check_full_no_agent_id
OUT="$(iso_env PLATFORM_AGENT_ID= bash "$ISO" check 2>&1)"; RC=$?
check_eq "$RC" 1 'no agent id, no parent for the sub-agents'
assert_out_contains 'PLATFORM_AGENT_ID is unset' 'the reason names it'

iso_case check_full_no_dam_connection
printf 'error: no credentials for this server\n' > "$DAM_DIR/list.err"
printf '#!/usr/bin/env bash\ncat "$DAM_DIR/list.err" >&2; exit 1\n' > "$SANDBOX/bin/dam"
iso check
check_eq "$RC" 1 'an agent dam cannot act as blocks the run'
assert_out_contains 'needs the DAM connection (error: no credentials' 'the reason relays the CLI error'

iso_case check_full_no_free_slot
jq -n --arg p "$SELF_ID" '[range(10) | {id: ("agent-x" + tostring), name: ("helper-" + tostring), parentId: $p}]' > "$DAM_DIR/agents.json"
iso check
check_eq "$RC" 1 'ten sub-agents leave no slot'
assert_out_contains 'no free sub-agent slot: this agent holds 10 of 10' 'the reason counts them'

iso_case check_commit_unknown
git init -q --bare "$SANDBOX/def.git"
git -C "$FAKE_HOME" config url."$SANDBOX/def.git".insteadOf https://github.com/acme/cg-def.git
iso check --commit 0123456789abcdef0123456789abcdef01234567
check_eq "$RC" 1 'a commit on no remote cannot be seeded'
assert_out_contains 'push it first' 'the reason gives the fix'

# --- bundle --------------------------------------------------------------------
iso_case bundle_first_holds_no_truth
iso bundle "$F" first "$SANDBOX/b.tgz"
check_eq "$RC" 0 'a clean first-review bundle builds'
LIST="$(tar -tzf "$SANDBOX/b.tgz" | sed 's#^\./##' | sort | tr '\n' ' ')"
case "$LIST" in (*manifest.json*) check_eq has-manifest none 'no manifest in the bundle';; (*) check_eq ok ok 'no manifest in the bundle';; esac
case "$LIST" in (*head-v2*|*prior-review.md*) check_eq has-v2 none 'a first review sees no v2 input';; (*) check_eq ok ok 'a first review sees no v2 input';; esac
case "$LIST" in (*work/benchmark/fixture/ts-api/head-v1/a.ts*) check_eq ok ok 'the fixture inputs sit at their production path';; (*) check_eq "$LIST" fixture 'fixture inputs';; esac
case "$LIST" in (*work/MEMORY.md*work/LESSONS.md*|*work/LESSONS.md*work/MEMORY.md*) check_eq ok ok 'memory and lessons travel';; (*) check_eq "$LIST" memory 'memory and lessons';; esac
case "$LIST" in (*.claude/skills/.cache/sec-check.sha*.claude/skills/sec-check/SKILL.md*|*.claude/skills/sec-check/SKILL.md*.claude/skills/.cache/sec-check.sha*) check_eq ok ok 'repo-sourced skills travel with their cache SHA';; (*) check_eq "$LIST" skills 'skills';; esac

iso_case bundle_rereview_carries_v2
iso bundle "$F" rereview "$SANDBOX/b.tgz"
LIST="$(tar -tzf "$SANDBOX/b.tgz" | tr '\n' ' ')"
case "$LIST" in (*head-v2/a.ts*prior-review.md*|*prior-review.md*head-v2/a.ts*) check_eq ok ok 'a re-review gets v2 and the prior review';; (*) check_eq "$LIST" v2 'v2 inputs';; esac

iso_case bundle_refuses_truth_in_lessons
printf '# Lessons\n- %s\n' "$SUMMARY" > "$WORK/LESSONS.md"
iso bundle "$F" first "$SANDBOX/b.tgz"
check_eq "$RC" 1 'a defect summary outside the fixture inputs refuses the bundle'
assert_out_contains 'ground truth .* in ./work/LESSONS.md' 'the refusal names the file'

iso_case bundle_refuses_truth_of_a_retired_fixture
mkdir -p "$WORK/benchmark/fixture/retired/old"
jq -n '{defects:[{summary:"retired defect summary that leaked"}]}' > "$WORK/benchmark/fixture/retired/old/manifest.json"
printf 'retired defect summary that leaked\n' > "$FAKE_HOME/.claude/skills/sec-check/SKILL.md"
iso bundle "$F" first "$SANDBOX/b.tgz"
check_eq "$RC" 1 'retired manifests count as ground truth too'

iso_case bundle_size_cap
iso_env CG_BENCH_BUNDLE_MAX=10 bash "$ISO" bundle "$F" first "$SANDBOX/b.tgz" > "$SANDBOX/out" 2>&1; RC=$?; OUT="$(cat "$SANDBOX/out")"
check_eq "$RC" 1 'a bundle over the cap is refused'
assert_out_contains 'over 10' 'the refusal names the cap'

# --- start -----------------------------------------------------------------------
iso_case start_spawns_both_phases
iso start --model "$M" --effort high "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 0 'start spawns'
check_eq "$(creates)" 2 'one sub-agent per phase'
check_eq "$(cat "$SANDBOX/st/ts-api-first.id"):$(cat "$SANDBOX/st/ts-api-rereview.id")" "$(sub 1):$(sub 2)" 'ids kept per task'
C1="$(grep -m1 '^agent create ' "$DAM_DIR/log")"
TAG="$(cat "$SANDBOX/st/tag")"
case "$C1" in (*"agent create cg-bench-$TAG-ts-api-first-1 --parent $SELF_ID --harness claude-code --model $SERVED "*) check_eq ok ok 'a sub-agent of this agent, on its harness and the served model';; (*) check_eq "$C1" create 'the create call';; esac
check_eq "$(grep -c "^connection revoke $(sub 1) --connection conn-dam " "$DAM_DIR/log")" 1 'the DAM connection is revoked; the model provider stays'
check_eq "$(grep -c "^connection revoke .* --connection conn-cb " "$DAM_DIR/log")" 0 'the model provider is never revoked'
R1="$(grep -m1 "^run $(sub 1) " "$DAM_DIR/log")"
case "$R1" in (*"--async --json --prompt-file "*"--model $SERVED --setting effort=high"*) check_eq ok ok 'the prompt runs headless on the model at the effort';; (*) check_eq "$R1" run 'the run call';; esac
check_eq "$(cat "$SANDBOX/st/ts-api-first.session")" "sess-$(sub 1)" 'the session id is kept'
check_eq "$(grep -c 'fixture `ts-api`, phase `first`, run timestamp `20261101T060000Z`' "$DAM_DIR/prompt-$(sub 1)")" 1 'the prompt names the task'
check_eq "$(grep -c 'usage-nonce:bench-20261101T060000Z-ts-api-first' "$DAM_DIR/prompt-$(sub 1)")" 1 'the nonce is per task'
# what travels over the link: the seed, the task bundle and the setup that checks both
SHIP="$(tar -tf "$SSH_DIR/$(sub 1).tar" | sed 's#^\./##' | grep -v '^$' | sort | tr '\n' ' ')"
check_eq "$SHIP" 'seed.bundle setup.sh task.tgz ' 'the seed bundle, the task bundle and the setup travel'
SETUP="$(tar -xOf "$SSH_DIR/$(sub 1).tar" ./setup.sh)"
SUM="$(tar -xOf "$SSH_DIR/$(sub 1).tar" ./task.tgz | sha256sum | cut -d' ' -f1)"
check_eq "$(printf '%s' "$SETUP" | grep -c "\"$HEAD_SHA\" \]")" 1 'the setup checks out exactly the seeded commit'
check_eq "$(printf '%s' "$SETUP" | grep -c "CG_BENCH_AGENT_ID=\"$(sub 1)\"")" 1 'the setup names the sub-agent for its marker'
check_eq "$(printf '%s' "$SETUP" | grep -c "unpack \"\$d/task.tgz\" \"$SUM\"")" 1 'the setup checks the task bundle it got'
check_eq "$(git bundle list-heads "$SANDBOX/st/seed.bundle" | cut -d' ' -f1)" "$HEAD_SHA" 'the seed bundle holds the seeded commit'
check_eq "$(git -C "$FAKE_HOME" for-each-ref refs/cg-bench | wc -l | tr -d ' ')" 0 'no seed ref stays in the checkout'
check_eq "$(jq -r '[.definition_ref.sha, .skill_sources["sec-check"]] | join("|")' "$SANDBOX/st/expect.json")" "${HEAD_SHA:0:12}|abc123" 'start writes the expected provenance of the seeded commit and the snapshot'
check_eq "$(cat "$SANDBOX/st/snapshot/.claude/skills/sec-check/SKILL.md")" skill 'the snapshot holds the skills the run bundles'

iso_case start_pi_takes_no_effort_setting
iso_env env -u CLAUDECODE PLATFORM_HARNESS=pi PI_MODEL="$SERVED" bash "$ISO" start --effort medium "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api > "$SANDBOX/out" 2>&1; RC=$?
check_eq "$RC" 0 'a pi session spawns on its own model'
check_eq "$(grep -c -- '--harness pi --model '"$SERVED" "$DAM_DIR/log"):$(grep -c -- '--setting' "$DAM_DIR/log")" 2:0 'pi sub-agents get the model and no Claude Code setting'

iso_case start_refuses_an_unserved_model
iso start --model ibm/aws/claude-haiku-9 "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC:$(creates)" 1:0 'a model the providers do not serve makes no sub-agent'
assert_out_contains 'model ibm/aws/claude-haiku-9 is not served to claude-code sub-agents' 'the refusal names model and harness'

iso_case start_bundles_every_task_from_one_snapshot
iso start --model "$M" --only ts-api-first "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
# a skill install between the first spawn and a retry changes nothing of the run
printf 'newer\n' > "$FAKE_HOME/.claude/skills/sec-check/SKILL.md"; printf 'def456' > "$FAKE_HOME/.claude/skills/.cache/sec-check.sha"
iso start --model "$M" --only ts-api-rereview "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 0 'the retry spawns'
check_eq "$(bundle_file 2 ./.claude/skills/.cache/sec-check.sha)" abc123 'the retry bundles the run snapshot, not the newer install'
check_eq "$(jq -r '.skill_sources["sec-check"]' "$SANDBOX/st/expect.json")" abc123 'the expected provenance stays the snapshot'
printf '%s\n' 0123456789abcdef0123456789abcdef01234567 > "$SANDBOX/st/commit"
iso start --model "$M" --only ts-api-rereview "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'a retry never seeds another commit into the run'
assert_out_contains 'a retry seeds the same commit' 'the refusal says so'
printf '%s\n' "$HEAD_SHA" > "$SANDBOX/st/commit"
iso start --model ibm/aws/claude-opus-5-5 --only ts-api-rereview "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'a retry never spawns on another model'
assert_out_contains 'a retry spawns on the same model' 'the refusal says so'

iso_case start_retry_replaces_the_earlier_sub_agent
iso start --model "$M" --only ts-api-first "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
iso start --model "$M" --only ts-api-first "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 0 'a retry of a running task spawns'
check_eq "$(grep -c "^agent delete $(sub 1) --yes" "$DAM_DIR/log")" 1 'the earlier attempt is deleted first'
check_eq "$(grep -c "^agent create cg-bench-.*-ts-api-first-2 " "$DAM_DIR/log")" 1 'the new attempt has a name of its own'

iso_case start_seeds_another_commit
# a trial seeds a branch commit that only the definition remote holds; it is
# fetched without a checkout, and $HOME stays on its own commit. The remote is
# a local bare repository the remote URL is rewritten to: the test stays offline.
printf '10.4.0\n' > "$FAKE_HOME/VERSION"
git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t add VERSION
git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t commit -qm prod
PROD="$(git -C "$FAKE_HOME" rev-parse HEAD)"
git clone -q --bare "$FAKE_HOME" "$SANDBOX/def.git"
git clone -q "$SANDBOX/def.git" "$SANDBOX/dev"
printf '10.5.0\n' > "$SANDBOX/dev/VERSION"
git -C "$SANDBOX/dev" -c user.email=t@t -c user.name=t commit -qam feature
git -C "$SANDBOX/dev" push -q origin HEAD:refs/heads/feature
FEAT="$(git -C "$SANDBOX/dev" rev-parse HEAD)"
git -C "$FAKE_HOME" config url."$SANDBOX/def.git".insteadOf https://github.com/acme/cg-def.git
check_eq "$(git -C "$FAKE_HOME" cat-file -t "$FEAT" 2>/dev/null)" "" 'the commit is not in the checkout before the run'
iso start --model "$M" --commit "$FEAT" --branch feature "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 0 'start fetches and seeds a commit that is not checked out'
check_eq "$(git bundle list-heads "$SANDBOX/st/seed.bundle" | cut -d' ' -f1)" "$FEAT" 'the seed is the given commit'
check_eq "$(jq -r '[.definition_version, .definition_ref.branch, .definition_ref.sha] | join("|")' "$SANDBOX/st/expect.json")" "10.5.0|feature|${FEAT:0:12}" 'the expected provenance is the commit, not the checkout'
check_eq "$(git -C "$FAKE_HOME" rev-parse HEAD):$(cat "$FAKE_HOME/VERSION"):$(git -C "$FAKE_HOME" status --porcelain -uno)" "$PROD:10.4.0:" 'the checkout stays where it was, clean'

iso_case start_refuses_truth_on_the_seeded_branch_only
# the leak sits on a commit no local ref names; the seeded history holds it
printf '%s\n' "$SUMMARY" > "$FAKE_HOME/docs/x.md"
git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t commit -qam leak
LEAKED="$(git -C "$FAKE_HOME" rev-parse HEAD)"
git -C "$FAKE_HOME" reset -q --hard HEAD~1
git -C "$FAKE_HOME" config url."$SANDBOX/none.git".insteadOf https://github.com/acme/cg-def.git
iso start --model "$M" --commit "$LEAKED" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'the seeded commit history is checked too'
assert_out_contains 'ground truth .* in the definition history' 'the refusal says so'

iso_case start_refuses_truth_in_the_seed
printf '%s\n' "$SUMMARY" > "$FAKE_HOME/docs/x.md"
git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t commit -qam leak
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'a seed commit with a defect summary is refused'
assert_out_contains 'ground truth .* in the definition history: commit' 'the refusal names the commit'
check_eq "$(creates)" 0 'nothing is spawned'

iso_case start_refuses_truth_in_an_older_commit
# removed at HEAD, still in the history the sub-agent gets
printf '%s\n' "$SUMMARY" > "$FAKE_HOME/docs/x.md"
git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t commit -qam leak
LEAK="$(git -C "$FAKE_HOME" rev-parse --short HEAD)"
printf 'definition\n' > "$FAKE_HOME/docs/x.md"
git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t commit -qam clean
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'a defect summary anywhere in the history is refused'
assert_out_contains "commit $LEAK" 'the refusal names the leaking commit'

iso_case start_refuses_a_tracked_benchmark_path
mkdir -p "$FAKE_HOME/work/benchmark/fixture/x"; printf '{}' > "$FAKE_HOME/work/benchmark/fixture/x/manifest.json"
git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t add -f work && git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t commit -qm oops
git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t rm -rq work && git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t commit -qm undo
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'a benchmark path ever tracked in the definition is refused'
assert_out_contains 'tracks a benchmark fixture or result' 'the refusal says what'

iso_case start_refuses_without_a_model
iso_env bash "$ISO" start "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api > "$SANDBOX/out" 2>&1; RC=$?; OUT="$(cat "$SANDBOX/out")"
check_eq "$RC" 1 'a Claude Code session that names no model spawns nothing'
assert_out_contains 'no model for the sub-agents' 'the refusal says what is missing'
check_eq "$(creates)" 0 'the agent default never runs a sub-agent'
iso start --model claude-sonnet-5-5 "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'a bare model name is refused before a spawn'
assert_out_contains 'not provider-qualified' 'the refusal names the form'
check_eq "$(env -u CLAUDECODE PLATFORM_HARNESS=pi PI_PROVIDER=platform PI_MODEL=cb/rits/deepseek-v4 bash -c '. "$1"; cg_harness_model' _ "$REPO_ROOT/scripts/lib/harness.sh")" \
  cb/rits/deepseek-v4 'a pi session names its own model, without the router provider name'

iso_case start_only_matches_nothing
iso start --model "$M" --only ts-api-second "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'an --only that names no task fails'
assert_out_contains 'no task matches --only ts-api-second' 'the refusal names it'

iso_case start_refused_spawn
printf 'error: failed to create a sub-agent: the switch "Create and delete sub-agents" is off\n' > "$DAM_DIR/create.err"
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'a refused create stops start'
assert_out_contains 'ts-api-first: spawn refused — error: failed to create a sub-agent: the switch "Create and delete sub-agents" is off' 'the platform reason is relayed'
check_eq "$(creates)" 1 'a refused create is never repeated'
check_eq "$(ls "$SANDBOX/st" | grep -c '\.queued$')" 2 'the tasks stay queued'

iso_case start_spawn_fails_when_a_connection_stays
: > "$DAM_DIR/revoke.noop"
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'a sub-agent that keeps a connection never gets the inputs'
assert_out_contains 'ts-api-first: spawn failed — it still holds DAM' 'the reason names the connection'
check_eq "$(grep -c "^agent delete $(sub 1) --yes" "$DAM_DIR/log"):$(grep -c . "$SSH_DIR/log")" 1:0 'it is deleted before anything is sent'
check_eq "$(test -e "$SANDBOX/st/ts-api-first.id" && echo id || echo none):$(test -e "$SANDBOX/st/ts-api-first.queued" && echo queued)" none:queued 'the task stays queued'

iso_case start_spawn_fails_over_the_link
iso_env SSH_SETUP_RC=1 bash "$ISO" start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api > "$SANDBOX/out" 2>&1; RC=$?; OUT="$(cat "$SANDBOX/out")"
check_eq "$RC" 1 'a failed seed stops start'
assert_out_contains 'spawn failed — the seed over the link failed (setup failed on the sub-agent)' 'the link error is relayed'
check_eq "$(deletes):$(grep -c '^run ' "$DAM_DIR/log")" 1:0 'the sub-agent is deleted and never prompted'

iso_case start_spawn_bounds_a_silent_link
iso_env SSH_HANG=1 CG_BENCH_SEED_S=1 bash "$ISO" start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api > "$SANDBOX/out" 2>&1; RC=$?; OUT="$(cat "$SANDBOX/out")"
check_eq "$RC" 1 'a seed that gets no answer stops start'
assert_out_contains "spawn failed — the seed over the link failed (the link to $(sub 1) gave no answer in 1s)" 'the reason names the limit'
check_eq "$(deletes):$(grep -c '^run ' "$DAM_DIR/log")" 1:0 'the sub-agent is deleted and never prompted'

iso_case start_spawn_keeps_an_undeletable_sub_agent_for_cleanup
: > "$DAM_DIR/revoke.noop"; printf 'error: the server is busy\n' > "$DAM_DIR/delete.err"
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$(cat "$SANDBOX/st/orphans")" "$(sub 1)" 'a sub-agent the delete left is recorded for cleanup'
rm -f "$DAM_DIR/delete.err"
iso cleanup "$SANDBOX/st"
check_eq "$RC:$(grep -c . "$SANDBOX/st/orphans")" 0:0 'cleanup deletes it'

iso_case start_sweeps_stale_sub_agents
jq -n --arg p "$SELF_ID" '[{id: "agent-old", name: "cg-bench-aaaa-x-first-1", parentId: $p, createdAt: "2020-01-01T00:00:00.000Z"},
  {id: "agent-young", name: "cg-bench-bbbb-x-first-1", parentId: $p, createdAt: "2999-01-01T00:00:00.000Z"},
  {id: "agent-helper", name: "helper", parentId: $p, createdAt: "2020-01-01T00:00:00.000Z"},
  {id: "agent-other", name: "cg-bench-cccc-x-first-1", parentId: "agent-someone-else", createdAt: "2020-01-01T00:00:00.000Z"}]' > "$DAM_DIR/agents.json"
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 0 'start runs after the sweep'
check_eq "$(grep '^agent delete ' "$DAM_DIR/log" | cut -d' ' -f3 | tr '\n' ' ')" 'agent-old ' 'only a cg-bench sub-agent of this agent past the deadline is deleted'

iso_case start_caps_by_free_slots
jq -n --arg p "$SELF_ID" '[range(9) | {id: ("agent-x" + tostring), name: ("helper-" + tostring), parentId: $p, createdAt: "2999-01-01T00:00:00.000Z"}]' > "$DAM_DIR/agents.json"
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC:$(creates):$(cat "$SANDBOX/st/max_parallel")" 0:1:1 'one free slot runs one task at a time'

# --- wait / collect ----------------------------------------------------------------
# a state dir as start leaves it, and the views and result files of its tasks
seed_state() {
  mkdir -p "$SANDBOX/st"; printf '20261101T060000Z\n' > "$SANDBOX/st/ts"
  printf '%s\n' "$(sub 1)" > "$SANDBOX/st/ts-api-first.id"; printf '%s\n' "$(sub 2)" > "$SANDBOX/st/ts-api-rereview.id"
  printf 'sess-1\n' > "$SANDBOX/st/ts-api-first.session"; printf 'sess-2\n' > "$SANDBOX/st/ts-api-rereview.session"
  date -u +%s > "$SANDBOX/st/ts-api-first.spawned"; date -u +%s > "$SANDBOX/st/ts-api-rereview.spawned"
  printf 'claude/ibm/aws/claude-opus-5-5\n' > "$SANDBOX/st/model"
  jq -n '{definition_version:"10.4.0", memory_sha:"m1", skill_sources:{"sec-check":"abc123"},
          effort:"high", definition_ref:{branch:"main", sha:"abc"}, harness_version:"2.1.0 (Claude Code)"}' > "$SANDBOX/st/expect.json"
}
done_view() { printf '{"status":"done","result":{"stopReason":"end_turn","finalText":"result written","truncated":false}}\n'; }
result_of() { # <memory_sha> — what benchmark-child.sh report writes
  jq -n --arg m "$1" '{review:"## Review\nbody\n", measure:{seconds:300, tokens:{input:1,output:2,cache_read:3,cache_creation:4,msgs:5}},
    suppressed:1, model:"claude-opus-5-5", skills:{"sec-check.md":"skill out\n"},
    provenance:{definition_version:"10.4.0", memory_sha:$m, skill_sources:{"sec-check":"abc123"},
                effort:"high", definition_ref:{branch:null, sha:"abc"}, harness_version:"2.1.1 (Claude Code)"}}'
}
task_done() { # <n> <slug> <phase> <result json on stdin>
  done_view > "$DAM_DIR/run-$(sub "$1").json"
  mkdir -p "$SSH_DIR/$(sub "$1")/home/work/benchmark"
  cat > "$SSH_DIR/$(sub "$1")/home/work/benchmark/.result-$2-$3.json"
}

iso_case wait_reports_running
seed_state
iso_env CG_BENCH_WAIT_S=0 bash "$ISO" wait "$SANDBOX/st" > "$SANDBOX/out" 2>/dev/null; RC=$?; OUT="$(cat "$SANDBOX/out")"
check_eq "$RC" 3 'running tasks ask for another wait'
assert_out_contains '2 of 2 task' 'the line counts them'
check_eq "$(deletes)" 0 'a running sub-agent is kept'

iso_case wait_and_collect
seed_state
result_of m1 | task_done 1 ts-api first; result_of m1 | task_done 2 ts-api rereview
iso wait "$SANDBOX/st"
check_eq "$RC" 0 'every task ended'
check_eq "$(grep -c "^$(sub 1) cat \"\$HOME/work/benchmark/.result-ts-api-first.json\"" "$SSH_DIR/log")" 1 'the result is read back over the link'
check_eq "$(deletes):$(ls "$SANDBOX/st" | grep -c '\.deleted$')" 2:2 'every ended sub-agent is deleted'
iso collect "$SANDBOX/st" "$SANDBOX/raw"
check_eq "$RC" 0 'matching provenance collects clean'
check_eq "$(cat "$SANDBOX/raw/20261101T060000Z-ts-api-first.md")" "$(printf '## Review\nbody')" 'the raw review is written'
check_eq "$(cat "$SANDBOX/raw/20261101T060000Z-ts-api-rereview-skills/sec-check.md")" 'skill out' 'the skill archive is written'
check_eq "$(printf '%s' "$OUT" | jq -c '.tasks["ts-api"].first')" "{\"seconds\":300,\"tokens\":{\"input\":1,\"output\":2,\"cache_read\":3,\"cache_creation\":4,\"msgs\":5},\"suppressed\":1,\"spawn\":\"$(sub 1)\"}" 'per-task numbers come verbatim'
check_eq "$(printf '%s' "$OUT" | jq -r '[.model, .harness_version, .effort] | join("|")')" 'claude-opus-5-5|2.1.1 (Claude Code)|high' 'the run takes the sub-agents model, harness and effort'
check_eq "$(printf '%s' "$OUT" | jq -c '.undeleted')" '[]' 'no sub-agent stays'

iso_case wait_wakes_a_sleeping_sub_agent
seed_state
result_of m1 | task_done 1 ts-api first; result_of m1 | task_done 2 ts-api rereview
cat > "$SANDBOX/bin/ssh.real" < "$SANDBOX/bin/ssh"; chmod +x "$SANDBOX/bin/ssh.real"
printf '#!/usr/bin/env bash\n[ -f "$SSH_DIR/woken" ] || { grep -q "^agent wake" "$DAM_DIR/log" && : > "$SSH_DIR/woken" || exit 255; }\nexec "$(dirname "$0")/ssh.real" "$@"\n' > "$SANDBOX/bin/ssh"
iso wait "$SANDBOX/st"
check_eq "$RC:$(grep -c '^agent wake ' "$DAM_DIR/log")" 0:1 'a link that does not answer is retried once after a wake'
iso collect "$SANDBOX/st" "$SANDBOX/raw"
check_eq "$RC" 0 'the woken sub-agent result collects'

iso_case wait_names_a_link_that_does_not_answer
seed_state
result_of m1 | task_done 1 ts-api first; result_of m1 | task_done 2 ts-api rereview
printf '#!/usr/bin/env bash\nexit 255\n' > "$SANDBOX/bin/ssh"
iso wait "$SANDBOX/st"
check_eq "$RC:$(deletes)" 0:2 'the tasks end as failed, and their sub-agents are deleted'
check_eq "$(cat "$SANDBOX/st/ts-api-first.failed")" "the result could not be read: the link to $(sub 1) does not answer" 'the reason names the link, not a missing file'

iso_case wait_bounds_a_silent_link
seed_state
result_of m1 | task_done 1 ts-api first; result_of m1 | task_done 2 ts-api rereview
OUT="$(iso_env SSH_HANG=1 CG_BENCH_READ_S=1 bash "$ISO" wait "$SANDBOX/st" 2>>"$STDERR_LOG")"; RC=$?
check_eq "$RC:$(deletes)" 0:2 'a result read that gets no answer ends its task, and the sub-agents are deleted'
check_eq "$(cat "$SANDBOX/st/ts-api-first.failed")" "the result could not be read: the link to $(sub 1) does not answer" 'the reason names the link'

iso_case wait_fails_a_task_with_no_spawn_time
seed_state
: > "$SANDBOX/st/ts-api-first.spawned"; rm -f "$SANDBOX/st/ts-api-rereview.spawned"
iso_env CG_BENCH_WAIT_S=0 bash "$ISO" wait "$SANDBOX/st" > "$SANDBOX/out" 2>/dev/null; RC=$?; OUT="$(cat "$SANDBOX/out")"
check_eq "$RC:$(deletes)" 0:2 'an empty or missing spawn time ends the task at the deadline instead of aborting wait'
check_eq "$(cat "$SANDBOX/st/ts-api-first.failed")" 'deadline: no result 10800s after the spawn' 'the reason is the deadline'

iso_case collect_flags_a_drifted_input
seed_state
result_of m1 | task_done 1 ts-api first; result_of m-other | task_done 2 ts-api rereview
iso wait "$SANDBOX/st"
iso collect "$SANDBOX/st" "$SANDBOX/raw"
check_eq "$RC" 1 'a sub-agent with other inputs fails the collection'
check_eq "$(printf '%s' "$OUT" | jq -c '.mismatches')" '[{"task":"ts-api-rereview","fields":["memory_sha"]}]' 'the drifted field is named'
check_eq "$(ls "$SANDBOX/raw" 2>/dev/null | wc -l | tr -d ' ')" 0 'an aborted collection writes no raw file into the append-only history'

iso_case collect_flags_another_model
seed_state
printf 'claude/ibm/aws/claude-sonnet-5-5\n' > "$SANDBOX/st/model"
result_of m1 | task_done 1 ts-api first; result_of m1 | task_done 2 ts-api rereview
iso wait "$SANDBOX/st"
iso collect "$SANDBOX/st" "$SANDBOX/raw"
check_eq "$RC" 1 'a sub-agent on another model than start asked for fails the collection'
check_eq "$(printf '%s' "$OUT" | jq -c '[.mismatches[].fields[]] | unique')" '["model"]' 'the model is named'
check_eq "$(ls "$SANDBOX/raw" 2>/dev/null | wc -l | tr -d ' ')" 0 'nothing is recorded'

iso_case collect_flags_a_sibling_model
seed_state
result_of m1 | jq '.model = "claude-opus-5-5-mini"' | task_done 1 ts-api first
result_of m1 | jq '.model = "claude-opus-5-5-mini"' | task_done 2 ts-api rereview
iso wait "$SANDBOX/st"
iso collect "$SANDBOX/st" "$SANDBOX/raw"
check_eq "$RC" 1 'a sibling of the asked model fails the collection'
check_eq "$(printf '%s' "$OUT" | jq -c '[.mismatches[].fields[]] | unique')" '["model"]' 'the model is named'

iso_case collect_refuses_without_a_model
seed_state
rm -f "$SANDBOX/st/model"
result_of m1 | task_done 1 ts-api first; result_of m1 | task_done 2 ts-api rereview
iso wait "$SANDBOX/st"
iso_env bash "$ISO" collect "$SANDBOX/st" "$SANDBOX/raw" > "$SANDBOX/out" 2>&1; RC=$?; OUT="$(cat "$SANDBOX/out")"
check_eq "$RC" 1 'a state dir with no spawn model collects nothing'
assert_out_contains 'no spawn model' 'the refusal says what is missing'
check_eq "$(ls "$SANDBOX/raw" 2>/dev/null | wc -l | tr -d ' ')" 0 'nothing is recorded'

iso_case collect_takes_the_asked_effort
seed_state
printf 'high\n' > "$SANDBOX/st/effort"
result_of m1 | jq '.provenance.effort = "unknown"' | task_done 1 ts-api first
result_of m1 | jq '.provenance.effort = "unknown"' | task_done 2 ts-api rereview
iso wait "$SANDBOX/st"
iso collect "$SANDBOX/st" "$SANDBOX/raw"
check_eq "$RC:$(printf '%s' "$OUT" | jq -r '.effort')" '0:high' 'a harness that exposes no effort records the effort start asked for'

iso_case collect_names_a_task_with_no_result
seed_state
result_of m1 | task_done 1 ts-api first
printf '{"status":"done","result":{"stopReason":"max_tokens","finalText":"ran out of room"}}\n' > "$DAM_DIR/run-$(sub 2).json"
iso wait "$SANDBOX/st"
assert_out_contains '1 done, 1 failed' 'wait counts the failure'
check_eq "$(deletes)" 2 'the failed task sub-agent is deleted too'
iso collect "$SANDBOX/st" "$SANDBOX/raw"
check_eq "$RC" 1 'a task with no result fails the collection'
check_eq "$(printf '%s' "$OUT" | jq -r '.failed[0] | "\(.task): \(.reason)"')" 'ts-api-rereview: the run ended (max_tokens) with no result file: ran out of room' 'the failure keeps the stop reason and the last words'

iso_case collect_names_an_interrupted_task
seed_state
result_of m1 | task_done 1 ts-api first
printf 'error: the run was interrupted and will not finish — the agent went down mid-run; run it again\n' > "$DAM_DIR/run-$(sub 2).err"
iso wait "$SANDBOX/st"
iso collect "$SANDBOX/st" "$SANDBOX/raw"
check_eq "$RC" 1 'an interrupted task fails the collection'
assert_out_contains 'the run was interrupted' 'the platform reason is kept'

iso_case wait_ends_a_task_past_its_deadline
seed_state
result_of m1 | task_done 1 ts-api first
iso_env CG_BENCH_TTL_S=0 bash "$ISO" wait "$SANDBOX/st" > "$SANDBOX/out" 2>>"$STDERR_LOG"; RC=$?
check_eq "$RC" 0 'a task past the deadline ends'
check_eq "$(grep -c "^run cancel $(sub 2) sess-2" "$DAM_DIR/log"):$(grep -c "^agent delete $(sub 2) " "$DAM_DIR/log")" 1:1 'its run is cancelled and its sub-agent deleted'
check_eq "$(head -c 8 "$SANDBOX/st/ts-api-rereview.failed")" deadline 'the reason is the deadline'

iso_case collect_lists_an_undeleted_sub_agent
seed_state
result_of m1 | task_done 1 ts-api first; result_of m1 | task_done 2 ts-api rereview
printf 'error: the server is busy\n' > "$DAM_DIR/delete.err"
iso wait "$SANDBOX/st"
check_eq "$RC" 0 'a failed delete does not hold the run'
assert_out_contains "sub-agent $(sub 1) not deleted (error: the server is busy) — benchmark-isolate.sh cleanup" 'the line names the retry'
iso collect "$SANDBOX/st" "$SANDBOX/raw"
check_eq "$RC:$(printf '%s' "$OUT" | jq -c '.undeleted')" "0:[\"$(sub 1)\",\"$(sub 2)\"]" 'the collection names what stays, and still records'
rm -f "$DAM_DIR/delete.err"
iso cleanup "$SANDBOX/st"
check_eq "$RC:$(ls "$SANDBOX/st" | grep -c '\.deleted$')" 0:2 'cleanup deletes them'

iso_case cleanup_cancels_a_running_task
seed_state
iso cleanup "$SANDBOX/st"
check_eq "$RC:$(grep -c '^run cancel ' "$DAM_DIR/log"):$(deletes)" 0:2:2 'cleanup cancels the runs that still run, then deletes'

# --- queue, shared snapshot, frozen core memory, adaptive fixtures ---------------
more_fixtures() { for s in "$@"; do cp -a "$F" "$WORK/benchmark/fixture/$s"; done; }
# a result whose provenance is the state dir's expected one
ok_result() { jq -n --slurpfile e "$1/expect.json" '{review:"r\n", measure:{seconds:1, tokens:null},
  suppressed:0, model:"claude-sonnet-5-5", skills:{}, provenance:$e[0]}'; }

iso_case queue_caps_running_tasks
more_fixtures b-api c-api
iso start --model "$M" --max-parallel 2 "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api b-api c-api
check_eq "$RC" 0 'start with a cap builds every task'
check_eq "$(creates)" 2 'start spawns no more than the cap'
check_eq "$(ls "$SANDBOX/st" | grep -c '\.queued$')" 4 'the rest wait in the queue'
assert_out_contains 'queued 4 task' 'start says how many wait'
iso collect "$SANDBOX/st" "$SANDBOX/raw"
check_eq "$RC" 1 'a queued task fails a collection'
check_eq "$(printf '%s' "$OUT" | jq -r '[.failed[] | select(.reason == "queued, never spawned")] | length')" 4 'the queued tasks are named'
ok_result "$SANDBOX/st" | task_done 1 ts-api first
printf '{"status":"pending"}\n' > "$DAM_DIR/run-$(sub 2).1.json"
done_view > "$DAM_DIR/run-$(sub 2).2.json"
mkdir -p "$SSH_DIR/$(sub 2)/home/work/benchmark"; ok_result "$SANDBOX/st" > "$SSH_DIR/$(sub 2)/home/work/benchmark/.result-ts-api-rereview.json"
iso_env CG_BENCH_WAIT_S=0 bash "$ISO" wait "$SANDBOX/st" > "$SANDBOX/out" 2>>"$STDERR_LOG"; RC=$?; OUT="$(cat "$SANDBOX/out")"
check_eq "$RC" 3 'wait keeps asking while tasks wait in the queue'
check_eq "$(creates)" 3 'one ended task frees one slot'
check_eq "$(cat "$SANDBOX/st/b-api-first.id")" "$(sub 3)" 'the queue spawns in start order'
assert_out_contains '2 of 6 task(s) still running, 3 queued' 'the line counts running and queued tasks'
ok_result "$SANDBOX/st" | task_done 3 b-api first
ok_result "$SANDBOX/st" | task_done 4 b-api rereview
ok_result "$SANDBOX/st" | task_done 5 c-api first
ok_result "$SANDBOX/st" | task_done 6 c-api rereview
iso wait "$SANDBOX/st"
check_eq "$RC" 0 'wait ends when every queued task ran'
check_eq "$(creates):$(ls "$SANDBOX/st" | grep -c '\.queued$'):$(deletes)" 6:0:6 'every task spawned exactly once, and every sub-agent is deleted'
assert_out_contains 'all 6 task(s) ended: 6 done' 'wait counts them all'
iso collect "$SANDBOX/st" "$SANDBOX/raw"
check_eq "$RC:$(printf '%s' "$OUT" | jq -c '.tasks | keys')" '0:["b-api","c-api","ts-api"]' 'tasks spawned from the queue collect like the others'

iso_case queue_cap_from_config '- benchmark_max_parallel: 1'
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$(creates):$(cat "$SANDBOX/st/max_parallel")" 1:1 'CONFIG benchmark_max_parallel sets the cap'
iso start --model "$M" --only ts-api-rereview "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$(creates):$(ls "$SANDBOX/st" | grep -c '\.queued$')" 1:1 'a retry queues while the cap is taken'

iso_case queue_cap_invalid_config '- benchmark_max_parallel: many'
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC:$(cat "$SANDBOX/st/max_parallel")" 0:8 'an invalid CONFIG value falls back to 8'

iso_case snapshot_reused_across_models
iso start --model "$M" "$SANDBOX/st1" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$(jq -r '.memory_source' "$SANDBOX/st1/expect.json")" live 'without CORE.json the live memory travels'
printf '# Memory changed\n' > "$WORK/MEMORY.md"; printf 'def456' > "$FAKE_HOME/.claude/skills/.cache/sec-check.sha"
iso start --model claude/ibm/aws/claude-opus-5-5 --snapshot "$SANDBOX/st1" "$SANDBOX/st2" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 0 'a second model starts from the first snapshot'
check_eq "$(cmp -s "$SANDBOX/st1/expect.json" "$SANDBOX/st2/expect.json" && echo same)" same 'the expected provenance is identical'
check_eq "$(bundle_file 3 ./work/MEMORY.md)" '# Memory' 'the second model gets the first snapshot memory'
check_eq "$(cat "$SANDBOX/st2/model"):$(cat "$SANDBOX/st2/dam_model")" claude/ibm/aws/claude-opus-5-5:ibm/aws/claude-opus-5-5 'the model stays per state dir'
check_eq "$([ "$(cat "$SANDBOX/st1/tag")" != "$(cat "$SANDBOX/st2/tag")" ] && echo distinct)" distinct 'each state dir names its sub-agents apart'
iso start --model "$M" --snapshot "$SANDBOX/nothing" "$SANDBOX/st3" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'a --snapshot dir with no snapshot is refused'
assert_out_contains 'holds no snapshot' 'the refusal says so'

iso_case frozen_core_memory
mkdir -p "$WORK/benchmark/fixture/core-memory"
printf '{"version":1,"fixtures":["ts-api"]}' > "$WORK/benchmark/fixture/CORE.json"
printf '# Frozen memory\n' > "$WORK/benchmark/fixture/core-memory/MEMORY.md"
printf '# Frozen lessons\n' > "$WORK/benchmark/fixture/core-memory/LESSONS.md"
printf '%s\n' '- frozen-config-marker: x' >> "$WORK/CONFIG.md"
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 0 'a core run starts'
check_eq "$(jq -r '.memory_source' "$SANDBOX/st/expect.json")" core-frozen 'the expected provenance names the frozen memory'
check_eq "$(jq -r '.memory_sha' "$SANDBOX/st/expect.json")" "$(git hash-object "$WORK/benchmark/fixture/core-memory/MEMORY.md")" 'memory_sha is the frozen copy'
check_eq "$(bundle_file 1 ./work/MEMORY.md)|$(bundle_file 1 ./work/LESSONS.md)" '# Frozen memory|# Frozen lessons' 'the bundle carries the frozen files at the live paths'
check_eq "$(bundle_file 1 ./work/CONFIG.md | grep -c frozen-config-marker)" 1 'CONFIG.md stays the live one'

iso_case frozen_core_memory_of_a_retired_core
# the old core of a bridge run carries its own frozen memory, not the current one
mkdir -p "$WORK/benchmark/fixture/core-memory" "$WORK/benchmark/fixture/retired/core-v1/core-memory"
printf '{"version":2,"fixtures":[]}' > "$WORK/benchmark/fixture/CORE.json"
printf '# New memory\n' > "$WORK/benchmark/fixture/core-memory/MEMORY.md"
printf '# New lessons\n' > "$WORK/benchmark/fixture/core-memory/LESSONS.md"
mv "$WORK/benchmark/fixture/ts-api" "$WORK/benchmark/fixture/retired/core-v1/ts-api"
printf '{"version":1,"fixtures":["ts-api"]}' > "$WORK/benchmark/fixture/retired/core-v1/CORE.json"
printf '# Old memory\n' > "$WORK/benchmark/fixture/retired/core-v1/core-memory/MEMORY.md"
printf '# Old lessons\n' > "$WORK/benchmark/fixture/retired/core-v1/core-memory/LESSONS.md"
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture/retired/core-v1" ts-api
check_eq "$RC" 0 'a bridge run starts on the retired core'
check_eq "$(bundle_file 1 ./work/MEMORY.md)|$(bundle_file 1 ./work/LESSONS.md)" '# Old memory|# Old lessons' 'the retired core bundles its own frozen memory'

iso_case frozen_core_memory_missing
printf '{"version":1}' > "$WORK/benchmark/fixture/CORE.json"
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'CORE.json without the frozen memory is refused'
assert_out_contains 'lacks MEMORY.md or LESSONS.md' 'the refusal names the files'
check_eq "$(creates)" 0 'nothing is spawned'

iso_case frozen_core_memory_leak
mkdir -p "$WORK/benchmark/fixture/core-memory"
printf '{"version":1}' > "$WORK/benchmark/fixture/CORE.json"
printf '# Frozen\n' > "$WORK/benchmark/fixture/core-memory/MEMORY.md"
printf -- '- %s\n' "$SUMMARY" > "$WORK/benchmark/fixture/core-memory/LESSONS.md"
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'a frozen memory file with a defect summary is refused'
assert_out_contains 'ground truth .* in ./work/LESSONS.md' 'the refusal names the file'

iso_case adaptive_fixture_bundled
mkdir -p "$WORK/benchmark/adaptive"; cp -a "$F" "$WORK/benchmark/adaptive/ad-x"
jq -n '{fixture:"ad-x", defects:[{id:"D01", file:"a.ts", summary:"adaptive defect summary that must not leak"}]}' > "$WORK/benchmark/adaptive/ad-x/manifest.json"
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api adaptive/ad-x
check_eq "$RC" 0 'core and adaptive fixtures start in one state dir'
check_eq "$(ls "$SANDBOX/st" | grep -c '\.id$'):$(cat "$SANDBOX/st/ad-x-first.id")" "4:$(sub 3)" 'the adaptive tasks have <slug>-<phase> ids'
check_eq "$(bundle_file 3 ./work/benchmark/fixture/ad-x/head-v1/a.ts)" b 'the adaptive fixture sits at the production path'
check_eq "$(grep -c 'fixture `ad-x`, phase `first`' "$DAM_DIR/prompt-$(sub 3)")" 1 'the prompt names the bare slug'
iso_case adaptive_fixture_collision
mkdir -p "$WORK/benchmark/adaptive"; cp -a "$F" "$WORK/benchmark/adaptive/ts-api"
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" adaptive/ts-api
check_eq "$RC" 1 'an adaptive slug equal to a core slug is refused'
assert_out_contains 'collides with core fixture ts-api' 'the refusal names it'
iso_case adaptive_truth_guards_core_bundles
mkdir -p "$WORK/benchmark/adaptive"; cp -a "$F" "$WORK/benchmark/adaptive/ad-x"
jq -n '{defects:[{summary:"adaptive defect summary that must not leak"}]}' > "$WORK/benchmark/adaptive/ad-x/manifest.json"
printf -- '- adaptive defect summary that must not leak\n' >> "$WORK/LESSONS.md"
iso start --model "$M" "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api
check_eq "$RC" 1 'an adaptive defect summary refuses a core bundle too'

# --- the sub-agent side ----------------------------------------------------------------
# the seed and the setup as a sub-agent runs them: the definition at its commit,
# the scripts included, checked out into an empty home over the stubbed link
iso_case seed_over_the_link_end_to_end
mkdir -p "$FAKE_HOME/scripts/harness/claude-code"
cp -a "$REPO_ROOT/scripts/benchmark-child.sh" "$REPO_ROOT/scripts/lib" "$FAKE_HOME/scripts/"
printf '#!/usr/bin/env bash\n: > "$HOME/adapter-installed"\n' > "$FAKE_HOME/scripts/harness/claude-code/install.sh"
git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t add scripts
git -C "$FAKE_HOME" -c user.email=t@t -c user.name=t commit -qm scripts
HEAD_SHA="$(git -C "$FAKE_HOME" rev-parse HEAD)"
iso_env SSH_EXEC=1 bash "$ISO" start --model "$M" --only ts-api-first "$SANDBOX/st" 20261101T060000Z "$WORK/benchmark/fixture" ts-api > "$SANDBOX/out" 2>&1; RC=$?; OUT="$(cat "$SANDBOX/out")"
CH="$SSH_DIR/$(sub 1)/home"
check_eq "$RC" 0 'the setup runs clean in the sub-agent'
check_eq "$(git -C "$CH" rev-parse HEAD 2>/dev/null)" "$HEAD_SHA" 'the home is the seeded commit'
check_eq "$(cat "$CH/work/benchmark/fixture/ts-api/head-v1/a.ts")" b 'the fixture lands at its production path'
check_eq "$(test -e "$CH/work/benchmark/fixture/ts-api/manifest.json" && echo yes || echo no)" no 'no manifest in the sub-agent'
check_eq "$(cat "$CH/.cg-benchmark-child")" "$(sub 1)" 'the marker names the sub-agent itself'
check_eq "$(test -e "$CH/adapter-installed" && echo yes)" yes 'the harness adapter is installed before the prompt'
check_eq "$(test -e "$SSH_DIR/$(sub 1)/cg-bench" && echo left || echo gone)" gone 'the shipped files are removed'
OUT="$(env -u CG_BENCHMARK_CHILD HOME="$CH" PLATFORM_AGENT_ID="$(sub 1)" bash -c '. "$1"; cg_bench_child && echo child' _ "$CH/scripts/lib/bench-child.sh")"
check_eq "$OUT" child 'the sub-agent sessions know their role from the marker'
OUT="$(env -u CG_BENCHMARK_CHILD HOME="$CH" PLATFORM_AGENT_ID="$SELF_ID" bash -c '. "$1"; cg_bench_child && echo child || echo parent' _ "$CH/scripts/lib/bench-child.sh")"
check_eq "$OUT" parent 'a marker of another agent is inert'

iso_case child_unpack_and_report
iso bundle "$F" first "$SANDBOX/b.tgz"
CH="$SANDBOX/child"; mkdir -p "$CH"; cp -a "$REPO_ROOT/scripts" "$CH/"
SUM="$(sha256sum < "$SANDBOX/b.tgz" | cut -d' ' -f1)"
OUT="$(env -u CLAUDECODE HOME="$CH" TMPDIR="$SANDBOX" PATH="$T_DIR/bin:$PATH" CG_BENCHMARK_CHILD=1 CG_BENCH_AGENT_ID=agent-00000000000000aa \
  bash "$CH/scripts/benchmark-child.sh" unpack "$SANDBOX/b.tgz" "$SUM" 2>&1)"; RC=$?
check_eq "$RC" 0 'the setup step unpacks'
check_eq "$(cat "$CH/work/benchmark/fixture/ts-api/head-v1/a.ts")" b 'the fixture lands at its production path'
check_eq "$(cat "$CH/.claude/skills/.cache/sec-check.sha")" abc123 'the skill cache SHA arrives'
check_eq "$(cat "$CH/.cg-benchmark-child")" agent-00000000000000aa 'the marker is written'
mkdir -p "$CH/work/benchmark/results/raw/20261101T060000Z-ts-api-first-skills"
printf 'the review\n' > "$CH/work/benchmark/results/raw/20261101T060000Z-ts-api-first.md"
printf 'skill out\n' > "$CH/work/benchmark/results/raw/20261101T060000Z-ts-api-first-skills/sec-check.md"
printf '{"seconds":12,"tokens":null}' > "$CH/work/benchmark/.measure-ts-api-first.json"
# the session that reports has no CG_BENCHMARK_CHILD: the marker of its own id lets it
OUT="$(env -u CG_BENCHMARK_CHILD HOME="$CH" TMPDIR="$SANDBOX" PATH="$T_DIR/bin:$PATH" PLATFORM_AGENT_ID=agent-00000000000000aa \
  bash "$CH/scripts/benchmark-child.sh" report ts-api first 20261101T060000Z claude-opus-5-5 2 2>&1)"; RC=$?
check_eq "$RC" 0 'the result is written'
R="$CH/work/benchmark/.result-ts-api-first.json"
check_eq "$(jq -r '[.review, (.measure.seconds | tostring), (.suppressed | tostring), .model, .skills["sec-check.md"]] | join("|")' "$R")" \
  "$(printf 'the review\n|12|2|claude-opus-5-5|skill out\n')" 'review, measurement, count, model and skill archive travel from files'
check_eq "$(jq -r '.provenance | has("memory_sha") and has("skill_sources")' "$R")" true 'the sub-agent provenance travels'
check_eq "$(ls -A "$CH/work/benchmark" | grep -c '^\.result-ts-api-first\.json\.')" 0 'no temp file stays'

iso_case child_unpack_refuses_a_bad_bundle
iso bundle "$F" first "$SANDBOX/b.tgz"
CH="$SANDBOX/child"; mkdir -p "$CH"; cp -a "$REPO_ROOT/scripts" "$CH/"
OUT="$(env -u CLAUDECODE HOME="$CH" CG_BENCHMARK_CHILD=1 CG_BENCH_AGENT_ID=agent-00000000000000aa \
  bash "$CH/scripts/benchmark-child.sh" unpack "$SANDBOX/b.tgz" 0000 2>&1)"; RC=$?
check_eq "$RC" 1 'a bundle that does not match its checksum is refused'
assert_out_contains 'bundle checksum mismatch' 'the refusal says so'
OUT="$(env -u CLAUDECODE HOME="$CH" CG_BENCHMARK_CHILD=1 \
  bash "$CH/scripts/benchmark-child.sh" unpack "$SANDBOX/b.tgz" "$(sha256sum < "$SANDBOX/b.tgz" | cut -d' ' -f1)" 2>&1)"; RC=$?
check_eq "$RC:$(test -e "$CH/work" && echo unpacked || echo none)" 1:none 'no sub-agent id, no unpack'

iso_case child_unpack_fails_on_a_failed_adapter_install
iso bundle "$F" first "$SANDBOX/b.tgz"
CH="$SANDBOX/child"; mkdir -p "$CH"; cp -a "$REPO_ROOT/scripts" "$CH/"
printf '#!/usr/bin/env bash\nexit 1\n' > "$CH/scripts/harness/claude-code/install.sh"
OUT="$(env HOME="$CH" TMPDIR="$SANDBOX" PATH="$T_DIR/bin:$PATH" CG_BENCHMARK_CHILD=1 CG_BENCH_HARNESS=claude-code CG_BENCH_AGENT_ID=agent-00000000000000aa \
  bash "$CH/scripts/benchmark-child.sh" unpack "$SANDBOX/b.tgz" "$(sha256sum < "$SANDBOX/b.tgz" | cut -d' ' -f1)" 2>&1)"; RC=$?
check_eq "$RC" 1 'a failed adapter install fails the setup step, so the sub-agent never runs without its hooks'
assert_out_contains 'harness adapter install failed' 'the failure is named'
check_eq "$(test -e "$CH/.cg-benchmark-child" && echo marked || echo none)" none 'no marker without the adapter'

iso_case child_refuses_outside_a_sub_agent
OUT="$(env -u CG_BENCHMARK_CHILD HOME="$FAKE_HOME" PLATFORM_AGENT_ID="$SELF_ID" bash "$CHILD" unpack x y 2>&1)"; RC=$?
check_eq "$RC" 2 'unpack runs only in a benchmark sub-agent'
printf 'agent-00000000000000aa\n' > "$FAKE_HOME/.cg-benchmark-child"
OUT="$(env -u CG_BENCHMARK_CHILD HOME="$FAKE_HOME" PLATFORM_AGENT_ID="$SELF_ID" bash "$CHILD" report ts-api first x m 0 2>&1)"; RC=$?
check_eq "$RC" 2 'a marker naming another agent is no sub-agent'

iso_case child_guards_preflight_and_backup
OUT="$(env CG_BENCHMARK_CHILD=1 WORK_DIR="$WORK" HOME="$FAKE_HOME" PATH="$T_DIR/bin:$PATH" bash "$REPO_ROOT/scripts/preflight.sh" review 2>/dev/null)"
assert_jq '.nothing_to_do == true and (.logs | any(contains("benchmark sub-agent")))' 'preflight does nothing in a sub-agent'
OUT="$(env CG_BENCHMARK_CHILD=1 WORK_DIR="$WORK" HOME="$FAKE_HOME" PATH="$T_DIR/bin:$PATH" bash "$REPO_ROOT/scripts/work-backup.sh" persist 2>&1)"
assert_out_contains 'benchmark sub-agent — nothing to back up' 'the backup does nothing in a sub-agent'
printf 'agent-00000000000000aa\n' > "$FAKE_HOME/.cg-benchmark-child"
OUT="$(env -u CG_BENCHMARK_CHILD PLATFORM_AGENT_ID=agent-00000000000000aa WORK_DIR="$WORK" HOME="$FAKE_HOME" PATH="$T_DIR/bin:$PATH" bash "$REPO_ROOT/scripts/preflight.sh" review 2>/dev/null)"
assert_jq '.nothing_to_do == true and (.logs | any(contains("benchmark sub-agent")))' 'the marker of the session own id guards preflight'
OUT="$(env -u CG_BENCHMARK_CHILD PLATFORM_AGENT_ID=agent-00000000000000aa WORK_DIR="$WORK" HOME="$FAKE_HOME" PATH="$T_DIR/bin:$PATH" bash "$REPO_ROOT/scripts/work-backup.sh" persist 2>&1)"
assert_out_contains 'benchmark sub-agent — nothing to back up' 'the marker guards the backup'

finish
