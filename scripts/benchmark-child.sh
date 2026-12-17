#!/usr/bin/env bash
# benchmark-child.sh — the benchmark sub-agent's side of an isolated Phase 1
# (docs/benchmark.md → Isolated review). Runs only in a benchmark sub-agent
# (lib/bench-child.sh → cg_bench_child).
#
#   benchmark-child.sh unpack <bundle.tgz> <sha256>   # the setup step, over the link
#   benchmark-child.sh report <slug> <first|rereview> <ts> <model> <suppressed>
#
# `unpack` runs from benchmark-isolate.sh's setup over the machine link, with
# CG_BENCHMARK_CHILD=1, CG_BENCH_HARNESS and CG_BENCH_AGENT_ID (the
# sub-agent's own id): it checks the bundle against the checksum, extracts it
# into $HOME, installs the harness adapter of CG_BENCH_HARNESS, as onboarding
# Step 1b does, so the session that opens next runs with the production hooks,
# deny list and subagent type, and writes the sub-agent marker. `report` writes
# the task's result to work/benchmark/.result-<slug>-<phase>.json from files —
# the raw review, its skill archive, the phase helper's measurement and this
# checkout's provenance — so the model never repeats them in a tool call; the
# parent reads that file back over the link.
set -u
export LC_ALL=C

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HOME_DIR="${HOME:-/home/agent}"
BENCH="$HOME_DIR/work/benchmark"
. "$SCRIPT_DIR/lib/bench-child.sh"

cg_bench_child || { printf 'not a benchmark sub-agent (no CG_BENCHMARK_CHILD=1, no marker of this agent)\n' >&2; exit 2; }

sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -d' ' -f1; else shasum -a 256 | cut -d' ' -f1; fi; }

case "${1:-}" in
  (unpack)
    [ "$#" -eq 3 ] || { printf 'usage: benchmark-child.sh unpack <bundle.tgz> <sha256>\n' >&2; exit 2; }
    tgz="$2"
    [ -s "$tgz" ] || { printf 'no bundle at %s\n' "$tgz" >&2; exit 1; }
    [ "$(sha256 < "$tgz")" = "$3" ] || { printf 'bundle checksum mismatch\n' >&2; exit 1; }
    case "${CG_BENCH_AGENT_ID:-}" in
      (agent-*) ;;
      (*) printf 'CG_BENCH_AGENT_ID names no agent id — the marker needs it\n' >&2; exit 1;;
    esac
    tar -xzf "$tgz" -C "$HOME_DIR" || { printf 'bundle does not extract\n' >&2; exit 1; }
    rm -f "$tgz"
    case "${CG_BENCH_HARNESS:-}" in
      (claude-code) CLAUDECODE=1 bash "$SCRIPT_DIR/harness/claude-code/install.sh" \
        || { printf 'harness adapter install failed\n' >&2; exit 1; };;
      (pi) PI_CODING_AGENT=true bash "$SCRIPT_DIR/harness/pi/install.sh" \
        || { printf 'harness adapter install failed\n' >&2; exit 1; };;
    esac
    printf '%s\n' "$CG_BENCH_AGENT_ID" > "$HOME_DIR/.cg-benchmark-child" \
      || { printf 'the sub-agent marker could not be written\n' >&2; exit 1; }
    printf 'benchmark bundle unpacked into %s\n' "$HOME_DIR"
    ;;
  (report)
    [ "$#" -eq 6 ] || { printf 'usage: benchmark-child.sh report <slug> <first|rereview> <ts> <model> <suppressed>\n' >&2; exit 2; }
    slug="$2" ph="$3" ts="$4" model="$5" sup="$6"
    case "$sup" in (''|*[!0-9]*) printf 'suppressed must be a number\n' >&2; exit 2;; esac
    raw="$BENCH/results/raw/$ts-$slug-$ph.md"
    meas="$BENCH/.measure-$slug-$ph.json"
    out="$BENCH/.result-$slug-$ph.json"
    [ -s "$raw" ] || { printf 'no raw review at %s\n' "$raw" >&2; exit 1; }
    jq -e '(.seconds | type) == "number"' "$meas" >/dev/null 2>&1 \
      || { printf 'no phase measurement at %s — save the phase helper end output there\n' "$meas" >&2; exit 1; }
    sk="${raw%.md}-skills"
    # the skill archive and the provenance travel in files: an archive passes one argv entry's cap
    printf '{}' > "$out.skills"
    if [ -d "$sk" ]; then
      (cd "$sk" && find . -type f | sed 's#^\./##' | sort | while IFS= read -r p; do
          jq -Rs --arg p "$p" '{($p): .}' < "$p"
        done | jq -s 'add // {}') > "$out.skills" || printf '{}' > "$out.skills"
    fi
    bash "$SCRIPT_DIR/benchmark-provenance.sh" "$BENCH" > "$out.prov" 2>/dev/null \
      && jq -e 'type == "object"' "$out.prov" >/dev/null 2>&1 || printf '{}' > "$out.prov"
    jq -n --rawfile review "$raw" --slurpfile m "$meas" --argjson sup "$sup" --arg model "$model" \
      --slurpfile prov "$out.prov" --slurpfile skills "$out.skills" \
      '{review: $review, measure: $m[0], suppressed: $sup, model: $model,
        provenance: $prov[0], skills: $skills[0]}' > "$out.tmp" && mv "$out.tmp" "$out"; rc=$?
    rm -f "$out.tmp" "$out.skills" "$out.prov"
    [ "$rc" -eq 0 ] || { printf 'the result could not be written to %s\n' "$out" >&2; exit 1; }
    printf 'result written to %s — end the turn now\n' "$out"
    ;;
  (*) printf 'usage: benchmark-child.sh unpack <bundle.tgz> <sha256> | report <slug> <phase> <ts> <model> <suppressed>\n' >&2; exit 2;;
esac
