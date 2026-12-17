#!/usr/bin/env bash
# bench-child.sh — is this shell inside a benchmark sub-agent?
# (docs/benchmark.md → Isolated review)
#
#   . scripts/lib/bench-child.sh
#   cg_bench_child   # rc 0 in a benchmark sub-agent
#
# The platform hands a sub-agent's sessions no environment of the parent's
# choosing, so the setup step (benchmark-child.sh unpack, run over the machine
# link with CG_BENCHMARK_CHILD=1) writes $HOME/.cg-benchmark-child holding the
# sub-agent's own agent id. The marker counts only where PLATFORM_AGENT_ID
# names that id: a copy in another agent's home is inert.

cg_bench_child() {
  [ "${CG_BENCHMARK_CHILD:-}" = 1 ] && return 0
  local m="${HOME:-/home/agent}/.cg-benchmark-child"
  [ -n "${PLATFORM_AGENT_ID:-}" ] && [ -f "$m" ] || return 1
  [ "$(head -1 "$m" 2>/dev/null)" = "$PLATFORM_AGENT_ID" ]
}
