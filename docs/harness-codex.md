# Harness: Codex

What is specific to the Codex harness (OpenAI Codex CLI behind `codex-acp` on
DAM). The contract all harnesses share is [logging.md](logging.md) →
**Harness adapters**.

- **Detected by** `PLATFORM_HARNESS=codex` (`scripts/lib/harness.sh`).
  Version: `codex --version`, the CLI the image links onto `PATH`, recorded by
  the benchmark as `codex <version>`.
- **Instructions:** Codex reads `~/AGENTS.md` through the `~/.codex/AGENTS.md`
  link the DAM image makes; `AGENTS.md` points to `CLAUDE.md`, which every run
  reads first.
- **Run id:** `scripts/log.sh` and `scripts/review-pr.sh` read no Codex
  session id, so every shell command carries `export CG_RUN_ID=<id>;`
  ([logging.md](logging.md) → **The events log**).
- **Config** `~/.codex/config.toml`: DAM writes its `[mcp_servers.*]` entries
  and the effort (`model_reasoning_effort`); the definition reads none of it.
- **Subagents:** Codex's own; DAM routes their calls to the session's subagent
  model. The skill fan-out and the benchmark's reviewer subagents use them.
  Where a subagent cannot start, review inline
  ([benchmark.md](benchmark.md) → **Segmented run**).
- **Skills:** repo-sourced skills install into `~/.claude/skills/`, which the
  DAM image links to `~/.agents/skills/`, the user skills directory Codex
  reads. To run a skill, read its `SKILL.md` and follow it.
- **Platform tools:** the definition names them
  `mcp__platform-outbound__<tool>`; on Codex, call the platform-outbound
  server's `<tool>` as the session's tool list names it.
- **Tokens:** no usage snapshot (`scripts/harness/codex/`) — the benchmark
  records `tokens: null`, and the rest reports them as not measured
  ([logging.md](logging.md) → **Harness adapters**).
- **Effort:** no reasoning-effort variable — the benchmark records
  `effort: "unknown"` (no delta).
- **Adapter:** none. The agent logs tool failures itself
  ([logging.md](logging.md) → **Who writes what**, duty 4); a stopped run's
  holds expire by the **Live holder** windows
  ([review-mechanics.md](review-mechanics.md)).
