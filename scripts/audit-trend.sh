#!/usr/bin/env bash
# audit-trend.sh — the weekly trend artifact: append one week of measured
# facts, then render the accumulated report (docs/trends.md).
#
#   audit-trend.sh append   <dir> [<extras.json>] [<worklist.json>]
#   audit-trend.sh backfill <dir> <reviews dir> [<ledger>]
#   audit-trend.sh index    <dir>
#   audit-trend.sh report   <dir>            # HTML on stdout (default mode)
#
# `dir` is work/audit/. `append` reads the audit worklist preflight left at
# <dir>/last-worklist.json (or the path given), so the week's numbers never
# pass through the agent, and merges the small `extras.json` only the session
# knows (time-to-first-review, the production model id, the attributed spend,
# check counts).
#
# Every mode is deterministic and offline: no API calls, no model calls. The
# append-only history and the render-time pricing (lib/prices.sh):
# docs/trends.md → Layout, Cost.
set -u
export LC_ALL=C

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
[ -f "$SCRIPT_DIR/lib/toolpath.sh" ] && . "$SCRIPT_DIR/lib/toolpath.sh" 2>/dev/null

MODE="report"
case "${1:-}" in
  (append|backfill|index|report) MODE="$1"; shift;;
esac
DIR="${1:-}"; shift 2>/dev/null || true
[ -n "$DIR" ] || { printf 'usage: audit-trend.sh [append|backfill|index|report] <work/audit dir> [args]\n' >&2; exit 2; }

CONFIG_MD="${TREND_CONFIG:-${HOME:-/home/agent}/work/CONFIG.md}"
CONFIG="$CONFIG_MD"; . "$SCRIPT_DIR/lib/common.sh"   # cfg, iso2epoch, epoch2iso
NOW_ISO="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# ISO week label (2026-W37) of an epoch — the row key, so a week has one row
# whatever hour the audit fires. GNU and BSD date both accept %G/%V; empty when
# date(1) supports neither invocation, which makes the caller skip the row
# instead of filing it under a wrong week.
iso_week() { # <epoch>
  epoch2iso "$1" '%G-W%V'
}

# ---------------------------------------------------------------- append -----
if [ "$MODE" = "append" ]; then
  EXTRAS_FILE="${1:-}"; WORKLIST="${2:-$DIR/last-worklist.json}"
  [ -f "$WORKLIST" ] || { printf 'audit-trend: no worklist at %s — nothing appended\n' "$WORKLIST" >&2; exit 3; }
  mkdir -p "$DIR/weeks" || exit 3

  EXTRAS='{}'
  if [ -n "$EXTRAS_FILE" ] && [ -f "$EXTRAS_FILE" ]; then
    # an unusable extras file leaves the week measured, with its session-only
    # values absent — the report then says "—" instead of a wrong number
    parsed="$(jq -c 'select(type=="object")' "$EXTRAS_FILE" 2>/dev/null)"
    [ -n "$parsed" ] && EXTRAS="$parsed" \
      || printf 'audit-trend: extras at %s unreadable — the week is appended without them\n' "$EXTRAS_FILE" >&2
  fi
  VERSION_NOW="$(cat "${HOME:-/home/agent}/VERSION" 2>/dev/null | tr -d ' \n')"

  SINCE="$(jq -r '.stats.since // empty' "$WORKLIST" 2>/dev/null)"
  WEEK="$(iso_week "$(date -u +%s)")"
  TS="$NOW_ISO"
  ROW="$(jq -n --slurpfile w "$WORKLIST" --argjson x "$EXTRAS" \
    --arg ts "$TS" --arg week "$WEEK" --arg since "$SINCE" --arg ver "${VERSION_NOW:-unknown}" '
    ($w[0] // {}) as $wl
    | {ts:$ts, week:$week, since:(if $since=="" then null else $since end),
       source:"audit", definition_version:$ver,
       stats:($wl.stats // {}),
       checks:(($wl.checks // []) | {ok:([.[]|select(.status=="ok")]|length),
                                     warn:([.[]|select(.status=="warn")]|length),
                                     fail:([.[]|select(.status=="fail")]|length)}),
       extras:$x}' 2>/dev/null)"
  [ -n "$ROW" ] || { printf 'audit-trend: could not build the week row from %s\n' "$WORKLIST" >&2; exit 3; }

  # append-only, so a second audit in the same ISO week writes its own file
  # rather than replacing one. Every reader goes through the `$ALL` load below,
  # which keeps the newest `audit` row per week — that is what makes the extra
  # file harmless, and what makes the printed `weeks=N` a week count, not a
  # file count. Never change one without the other.
  OUT="$DIR/weeks/$(printf '%s' "$TS" | tr -d ':-').json"
  printf '%s\n' "$ROW" > "$OUT" || exit 3
  printf '%s\n' "$ROW" | jq -e '.stats | type == "object"' >/dev/null 2>&1 \
    || { printf 'audit-trend: week file has no stats object (%s)\n' "$OUT" >&2; exit 3; }
fi

# -------------------------------------------------------------- backfill -----
# One-time reconstruction of the weeks the review record still covers: counts,
# verdicts, raised findings and the acceptance bullets are all kept per review,
# so they rebuild exactly. Everything measured from the event log (time,
# tokens, cost, heartbeats, stalls) has a 14-day retention and is left absent —
# the report renders it "—" rather than inventing it.
if [ "$MODE" = "backfill" ]; then
  RDIR="${1:-}"; LEDGER="${2:-}"
  [ -n "$RDIR" ] && [ -d "$RDIR" ] || { printf 'usage: audit-trend.sh backfill <dir> <reviews dir> [<ledger>]\n' >&2; exit 2; }
  [ -n "$LEDGER" ] || LEDGER="$(dirname "$RDIR")/REVIEW-LEDGER.jsonl"
  . "$SCRIPT_DIR/lib/review-records.sh" 2>/dev/null \
    || { printf 'audit-trend: lib/review-records.sh is missing — nothing backfilled\n' >&2; exit 3; }
  mkdir -p "$DIR/weeks" || exit 3
  TMP="$(mktemp "${TMPDIR:-/tmp}/audit-trend-bf.XXXXXX")" || exit 3
  trap 'rm -f "$TMP" "$TMP.jsonl" "$TMP.weeks"' EXIT
  review_records "$RDIR" "$LEDGER" "" > "$TMP.jsonl"
  # ISO week per distinct day: date(1) is the only dependable %G-%V source, so
  # it runs once per day on record, not once per review
  : > "$TMP.weeks"
  while IFS= read -r day; do
    [ -n "$day" ] || continue
    e="$(iso2epoch "${day}T00:00:00Z")"; [ "$e" -gt 0 ] || continue
    w="$(iso_week "$e")"; [ -n "$w" ] || continue
    printf '{"day":"%s","week":"%s"}\n' "$day" "$w" >> "$TMP.weeks"
  done < <(jq -r 'select(.ts != null) | .ts[0:10]' "$TMP.jsonl" 2>/dev/null | sort -u)

  written=0; skipped=0
  while IFS= read -r wk; do
    [ -n "$wk" ] || continue
    # never overwrite: a week already on record (audit or backfill) stays
    if ls "$DIR"/weeks/*.json >/dev/null 2>&1 \
       && jq -sre --arg w "$wk" 'any(.[]; .week == $w)' "$DIR"/weeks/*.json >/dev/null 2>&1; then
      skipped=$((skipped+1)); continue
    fi
    row="$(jq -sc --slurpfile wm "$TMP.weeks" --arg w "$wk" --arg ts "$NOW_ISO" "
      (\$wm | map({key: .day, value: .week}) | from_entries) as \$M
      | [ .[] | select((\$M[.ts[0:10]] // \"\") == \$w) ]
      | ($RR_AGG_JQ) as \$agg
      | {ts: \$ts, week: \$w, since: null, source: \"backfill\", definition_version: null,
         stats: \$agg, checks: null, extras: {}}" "$TMP.jsonl" 2>/dev/null)"
    [ -n "$row" ] || continue
    printf '%s\n' "$row" > "$DIR/weeks/${wk}-backfill.json" && written=$((written+1))
  done < <(jq -r '.week' "$TMP.weeks" 2>/dev/null | sort -u)
  printf 'backfill: %s week(s) written, %s already on record\n' "$written" "$skipped"
fi

# ------------------------------------------------- history & derivation ------
# Load every week file. One row per ISO week: the newest `audit` row wins over
# a `backfill` row, so a reconstructed week is replaced by the measured one as
# soon as an audit covers it — both files stay on disk forever.
ALL="$(for f in "$DIR"/weeks/*.json; do
         [ -f "$f" ] || continue
         jq -c 'select(type == "object") | select(.week != null)' "$f" 2>/dev/null || true
       done | jq -sc 'sort_by(.week, (.source == "audit"), (.ts // ""))
                      | group_by(.week) | map(.[-1]) | sort_by(.week)')"
ALL="${ALL:-[]}"
WEEKS="$(printf '%s' "$ALL" | jq 'length')"

. "$SCRIPT_DIR/lib/prices.sh"
. "$SCRIPT_DIR/lib/report-tip.sh"   # REPORT_TIP_CSS, REPORT_TIP_JS
PRICES="$(prices_json "$CONFIG_MD")"

# THE single home of every derived metric: the table, the charts, the index
# output and the append delta all read these fields, so no two views of a week
# can disagree.
JQ_DERIVE="$PRICES_JQ"'
  def r1: if . == null then null else (. * 10 | round) / 10 end;
  def r2: if . == null then null else (. * 100 | round) / 100 end;
  def sev($o; $k): ($o // {}) | (.[$k] // 0);
  # week cost in USD: each recorded model priced by its own table row. Tokens
  # under a model with no row are excluded and flagged, so the figure is a
  # floor, never a guess. `extras.model` names the production model of the week
  # for events written before the hook recorded one. The audit checks the
  # estimate this produces against `extras.actual_cost_usd` — the spend the
  # platform itself attributed (docs/audit.md task 27).
  def cost:
    (.extras.model // null) as $fallback
    | [ ((.stats.tokens.by_model // {}) | to_entries[])
        | { m: (if (.key == "unknown" and $fallback != null) then $fallback else .key end),
            t: .value } ] as $used
    | if ($used | length) == 0 then {usd: null, floor: false}
      else ([ $used[]
              | . as $u
              | price_row($u.m) as $p
              | if $p == null then null else ($u.t | token_usd($p)) end ]) as $c
        | { usd: ([$c[] | select(. != null)] | if length == 0 then null else (add | r2) end),
            floor: ([$c[] | select(. == null)] | length > 0) }
      end;
  def med: sort | if length == 0 then null elif (length % 2) == 1 then .[(length / 2) | floor]
                   else ((.[length / 2 - 1] + .[length / 2]) / 2) end;
  def avg: if length == 0 then null else (add / length) end;
  def p90: sort | if length == 0 then null else .[((length - 1) * 0.9) | ceil] end;
  # one week of session records (docs/trends.md → Runs), each priced by its own
  # model; an unpriced session keeps usd null and leaves the cost figures
  def sessions_priced($fallback):
    [ (.stats.sessions // [])[]
      | . as $r
      | price_row(if ($r.model // "unknown") == "unknown" and $fallback != null then $fallback
                  else ($r.model // "unknown") end) as $p
      | $r + { usd: (if $p == null then null else ($r | token_usd($p)) end) } ];
  def run_figures:
    { runs: length,
      min_median: ([.[].min | numbers] | med | r1), min_mean: ([.[].min | numbers] | avg | r1),
      min_p90: ([.[].min | numbers] | p90 | r1),
      usd_median: ([.[].usd | numbers] | med | if . == null then null else (. * 1000 | round) / 1000 end),
      usd_mean: ([.[].usd | numbers] | avg | if . == null then null else (. * 1000 | round) / 1000 end),
      usd_total: ([.[].usd | numbers] | if length == 0 then null else (add | r2) end),
      unpriced: ([.[] | select(.usd == null)] | length),
      reviews: ([.[].reviews // 0] | add // 0) };
  def derive:
    . as $w
    | (.stats // {}) as $s
    | ((.stats.sessions | type) == "array") as $has_ses
    | sessions_priced(.extras.model // null) as $ses
    | ($ses | run_figures) as $rf
    | ($s.reviews // {}) as $rv
    | ($s.findings // {}) as $fd
    | (cost) as $cost
    | ($rv.total // 0) as $rvn
    | (($fd.fixed // 0) + ($fd.still_present // 0)) as $accd
    | { week: .week, ts: .ts, source: (.source // "audit"), version: .definition_version,
        reviews: $rvn, first: ($rv.first // 0), re_review: ($rv.re_review // 0),
        approve: ($rv.approve // 0), comment: ($rv.comment // 0), request_changes: ($rv.request_changes // 0),
        # verdict shares (docs/audit.md task 24): the first-review counts are
        # absent in every week recorded before they existed
        first_approve: ($rv.first_approve // null), first_request_changes: ($rv.first_request_changes // null),
        defs: ($rv.defs // null),
        approve_share: (if $rvn == 0 then null else (($rv.approve // 0) / $rvn | r2) end),
        first_approve_share: (if $rv.first_approve == null or ($rv.first // 0) == 0 then null
                              else ($rv.first_approve / $rv.first | r2) end),
        request_changes_share: (if $rvn == 0 then null else (($rv.request_changes // 0) / $rvn | r2) end),
        findings_new: $fd.new,
        f_critical: (if $fd.new == null then null else sev($fd.new_by_severity; "critical") end),
        f_warning:  (if $fd.new == null then null else sev($fd.new_by_severity; "warning") end),
        f_suggestion: (if $fd.new == null then null else sev($fd.new_by_severity; "suggestion") end),
        findings_per_review: (if $fd.new == null or $rvn == 0 then null else ($fd.new / $rvn | r2) end),
        # review-quality signals (docs/audit.md tasks 24, 28): the counts behind
        # them stay in the row, so the audit pools a baseline from them
        late: ($fd.late // null),
        late_share: (if $fd.late == null or ($fd.new // 0) == 0 then null else ($fd.late / $fd.new | r2) end),
        density_reviews: ($fd.density.reviews // null),
        density_findings: ($fd.density.findings // null),
        density_lines: ($fd.density.lines // null),
        findings_per_100_lines: (if ($fd.density.lines // 0) == 0 then null
                                 else ($fd.density.findings / $fd.density.lines * 100 | r2) end),
        approved_prs: ($s.overruled.approved_prs // null),
        overruled: (if ($s.overruled | type) != "object" then null
                    else ([$s.overruled.changes_requested[]?.pr, $s.overruled.reverted[]?.pr] | unique | length) end),
        overruled_share: (if ($s.overruled | type) != "object" or ($s.overruled.approved_prs // 0) == 0 then null
                          else (([$s.overruled.changes_requested[]?.pr, $s.overruled.reverted[]?.pr] | unique | length)
                                / $s.overruled.approved_prs | r2) end),
        acceptance: (if $accd == 0 then null else (($fd.fixed // 0) / $accd | r2) end),
        up: ($s.reactions.up // null), down: ($s.reactions.down // null),
        ttfr_min: (.extras.ttfr_median_min // null),
        duration_min: ($rv.duration.median_min // null),
        top_phase: (($rv.phases // {}) | [to_entries[] | select(.value.median_min != null)]
                    | if length == 0 then null
                      else (max_by(.value.median_min) | "\(.key) \(.value.median_min)m") end),
        open_prs: ($s.open_prs // null),
        awaiting: ($s.awaiting_label.n // null),
        guides: ($s.guides.published // null),
        heartbeats: ($s.heartbeats.total // null),
        idle_ratio: (if ($s.heartbeats.total // 0) == 0 then null
                     else (($s.heartbeats.idle // 0) / $s.heartbeats.total | r2) end),
        # wake-ups (docs/audit.md task 26): runs that found work, and
        # the runs that carried each kind of work
        wakeups: ($s.wakeups.runs // null),
        wake_reviews: ($s.wakeups.by_work.reviews.runs // null),
        wake_mentions: ($s.wakeups.by_work.mentions.runs // null),
        out_tokens: ($s.tokens.output // null),
        cost_usd: $cost.usd, cost_floor: $cost.floor,
        cost_per_review: (if $cost.usd == null or $rvn == 0 then null else ($cost.usd / $rvn | r2) end),
        actual_cost_usd: (.extras.actual_cost_usd // null),
        stalled: ($s.stalls.stalled // null), locked_runs: ($s.stalls.total // null),
        stalled_ratio: (if ($s.stalls.total // 0) == 0 then null
                        else (($s.stalls.stalled // 0) / $s.stalls.total | r2) end),
        wasted_out_tokens: ($s.stalls.wasted_output_tokens // null),
        errors: ($s.log_events.errors // null), warns: ($s.log_events.warns // null),
        c_ok: (.checks.ok // null), c_warn: (.checks.warn // null), c_fail: (.checks.fail // null),
        memory_lines: (.extras.memory_lines // null),
        # project health (docs/audit.md task 33): absent in every week recorded
        # before these metrics existed, which renders as a dash
        merged: ($s.project.coverage.merged // null),
        coverage: ($s.project.coverage.share // null),
        pr_files: ($s.project.pr_size.median_files // null),
        pr_lines: ($s.project.pr_size.median_lines // null),
        human_ttfr_h: ($s.project.human_latency.median_hours // null),
        human_ttfr_n: ($s.project.human_latency.n // null),
        conflicts: ($s.project.conflicts // null),
        rounds: ($s.project.rounds.median // null),
        rounds_n: ($s.project.rounds.n // null),
        abandoned: ($s.project.abandoned // null),
        hot_areas: ($s.project.hot_areas // null),
        # disk (docs/audit.md task 4): the fullest volume a run writes to
        disk_used_pct: ([($s.disk.volumes // [])[] | .used_pct | numbers] | max),
        disk_inode_pct: ([($s.disk.volumes // [])[] | .inode_pct | numbers] | max),
        work_mb: (if ($s.disk.work_kb | type) == "number" then ($s.disk.work_kb / 1024 | round) else null end),
        # runs (docs/trends.md → Runs): length and cost per finished session,
        # for the week and per day; absent before session records existed
        runs: (if $has_ses then $rf.runs else null end),
        run_min_median: (if $has_ses then $rf.min_median else null end),
        run_min_mean: (if $has_ses then $rf.min_mean else null end),
        run_min_p90: (if $has_ses then $rf.min_p90 else null end),
        run_usd_median: (if $has_ses then $rf.usd_median else null end),
        run_usd_mean: (if $has_ses then $rf.usd_mean else null end),
        review_run_min_median: (if $has_ses then ([$ses[] | select(.reviews > 0) | .min | numbers] | med | r1) else null end),
        cache_hit: (if $has_ses then
                      ([$ses[] | (.input // 0) + (.cache_read // 0) + (.cache_creation // 0)] | add // 0) as $in
                      | if $in == 0 then null else (([$ses[].cache_read // 0] | add) / $in | r2) end
                    else null end),
        days: (if $has_ses then
                 ($ses | group_by(.day)
                  | map(. as $d | ($d | run_figures)
                        + { day: $d[0].day,
                            by_job: ($d | group_by(.job) | map({key: .[0].job, value: length}) | from_entries) }))
               else null end) };
'
DERIVED="$(printf '%s' "$ALL" | jq -c --argjson prices "$PRICES" "$JQ_DERIVE"'map(derive)' 2>/dev/null)"
DERIVED="${DERIVED:-[]}"

if [ "$MODE" = "index" ]; then
  printf '%s' "$DERIVED" | jq '.'
  exit 0
fi

# ------------------------------------------------------------- TRENDS.md -----
# Regenerated from the append-only week files (a repricing or a new column
# therefore reaches every past week), preserving the publish-id markers.
write_trends() {
  local markers=""
  [ -f "$DIR/TRENDS.md" ] && markers="$(grep -E '^<!-- audit-trend-dam: ' "$DIR/TRENDS.md" 2>/dev/null || true)"
  {
    printf '# Weekly trends\n'
    [ -n "$markers" ] && printf '%s\n' "$markers"
    printf '\n_Derived view of `weeks/*.json` (append-only), regenerated by `scripts/audit-trend.sh`._\n'
    printf '_Semantics: `docs/trends.md`. "—" = not measured that week._\n\n'
    printf '| week | src | reviews (1st/re) | ✅/⚠️/❌ | ✅ 1st | ovr | new 🔴/🟡/🟢 | f/rev | f/100L | late | acc | cov | PR size | human | confl | rounds | aband | ttfr | dur | idle | wake (r/m) | out-tok | est $ | act $ | $/rev | stalled | err/warn | disk |\n'
    printf '|------|-----|------------------|---------|--------|-----|--------------|-------|--------|------|-----|-----|---------|-------|-------|--------|-------|------|-----|------|------------|---------|-------|-------|-------|---------|----------|------|\n'
    printf '%s' "$DERIVED" | jq -r '
      def f: if . == null then "—" else tostring end;
      def pc: if . == null then "—" else ((. * 100 | round) | tostring + "%") end;
      .[] | "| \(.week) | \(if .source == "audit" then "audit" else "bf" end)"
        + " | \(.reviews|f) (\(.first|f)/\(.re_review|f))"
        + " | \(.approve|f)/\(.comment|f)/\(.request_changes|f)"
        + " | \(.first_approve_share|pc)"
        + " | \(if .overruled == null then "—" else "\(.overruled)/\(.approved_prs)" end)"
        + " | \(if .findings_new == null then "—" else "\(.findings_new) (\(.f_critical)/\(.f_warning)/\(.f_suggestion))" end)"
        + " | \(.findings_per_review|f) | \(.findings_per_100_lines|f) | \(.late_share|pc) | \(.acceptance|pc)"
        + " | \(if .coverage == null then "—" else "\(.coverage)% of \(.merged)" end)"
        + " | \(if .pr_files == null then "—" else "\(.pr_files)f/\(.pr_lines|f)L" end)"
        + " | \(if .human_ttfr_h == null then "—" else "\(.human_ttfr_h)h" end)"
        + " | \(.conflicts|f) | \(.rounds|f) | \(.abandoned|f)"
        + " | \(.ttfr_min|f) | \(.duration_min|f)"
        + " | \(.idle_ratio|pc)"
        + " | \(if .wakeups == null then "—" else "\(.wakeups) (\(.wake_reviews|f)/\(.wake_mentions|f))" end)"
        + " | \(.out_tokens|f)"
        + " | \(if .cost_usd == null then "—" else (if .cost_floor then "≥" else "" end) + (.cost_usd|tostring) end)"
        + " | \(.actual_cost_usd|f)"
        + " | \(.cost_per_review|f)"
        + " | \(if .stalled == null then "—" else "\(.stalled)/\(.locked_runs)" end)"
        + " | \(.errors|f)/\(.warns|f)"
        + " | \(if .disk_used_pct == null then "—" else "\(.disk_used_pct)%" end) |"'
  } > "$DIR/TRENDS.md.tmp" && mv "$DIR/TRENDS.md.tmp" "$DIR/TRENDS.md"
}

if [ "$MODE" = "append" ] || [ "$MODE" = "backfill" ]; then
  write_trends
  # week-over-week delta for the report line — the two newest rows only
  printf '%s' "$DERIVED" | jq -r '
    def f: if . == null then "—" else tostring end;
    def pc: if . == null then "—" else ((. * 100 | round) | tostring + "%") end;
    def d(cur; prev; unit): if cur == null or prev == null then ""
      else ((cur - prev) | (. * 100 | round) / 100) as $x
        | if $x == 0 then " (=)"
          elif $x > 0 then " (▲\($x)\(unit))" else " (▼\($x * -1)\(unit))" end end;
    if length == 0 then "trend: nothing on record yet"
    else (.[-1]) as $c | (if length > 1 then .[-2] else null end) as $p
    | "trend \($c.week): reviews \($c.reviews)\(d($c.reviews; $p.reviews; ""))"
      + " · new findings \($c.findings_new|f)\(d($c.findings_new; $p.findings_new; ""))"
      + " · acceptance \($c.acceptance|pc)\(d((if $c.acceptance == null then null else $c.acceptance * 100 end);
                                              (if $p.acceptance == null then null else $p.acceptance * 100 end); "pp"))"
      + " · est $ \($c.cost_usd|f)\(d($c.cost_usd; $p.cost_usd; ""))"
      + " · $/review \($c.cost_per_review|f)\(d($c.cost_per_review; $p.cost_per_review; ""))"
      + " · ttfr \($c.ttfr_min|f)m\(d($c.ttfr_min; $p.ttfr_min; "m"))"
      + " · coverage \(if $c.coverage == null then "—" else "\($c.coverage)%" end)\(d($c.coverage; $p.coverage; "pp"))"
      + " · human review \(if $c.human_ttfr_h == null then "—" else "\($c.human_ttfr_h)h" end)\(d($c.human_ttfr_h; $p.human_ttfr_h; "h"))"
      + " · stalled \($c.stalled|f)/\($c.locked_runs|f)"
    end'
  # the trend page's visibility (docs/artifact.md → Visibility)
  surfaces="$(pub_vis audit_trend public)"
  printf 'weeks=%s surfaces=%s report=%s\n' "$WEEKS" "$surfaces" "$DIR/report.html"
  exit 0
fi

# ---------------------------------------------------------------- report -----
# Self-contained HTML: no external assets, because the artifact viewer allows
# no network. Charts are inline SVG polylines over the same derived rows the
# table shows — a missing week breaks the line instead of interpolating across
# it.
#
# Every column header carries plain-language help — what the value measures and
# which direction is better — from the TIPS dictionary below, the single home
# of that text. It is rendered as the header `title`, so the help survives with
# JavaScript off; the page script moves it into a styled bubble.
TIPS='{
"metric": "The measured value. One row is one metric of the review agent or of the project.",
"latest": "The value of the latest recorded week.",
"prev": "The value of the week before the latest week.",
"w/w": "Change of the latest week against the previous week. Green means the value moved the good way for this metric. Ratios change in percentage points (pp).",
"4-week avg": "Mean of the four weeks before the latest week. One week can be noise; this average is the baseline.",
"vs avg": "Change of the latest week against the 4-week average. A change here that stays for more weeks is a real trend.",
"week": "ISO week of the row. One row is one week. The newest week is at the top.",
"src": "Where the row comes from: audit (the weekly audit measured it) or backfill (reconstructed from the review history, with fewer metrics).",
"version": "The agent definition version at the time of the audit. If a number moves between two versions, the changelog shows what changed.",
"reviews": "Count of reviews posted this week, first reviews and re-reviews together.",
"1st/re": "Reviews of a PR for the first time / re-reviews after new commits.",
"✅/⚠️/❌": "Verdict split: approve / comment / request changes.",
"found": "Count of new findings the reviews raised this week.",
"🔴/🟡/🟢": "New findings by severity: critical / warning / suggestion.",
"f/rev": "New findings per review. A sudden change means the review became stricter or looser, or the PRs changed.",
"acc": "Findings acceptance: the share of flagged findings that the next re-review found fixed. Higher is better. A low value means authors ignore the findings, or the findings are wrong.",
"coverage": "The share of the PRs merged this week that the agent reviewed, and the count of merged PRs. Higher is better. When the value is below 80 %, some changes merge without a review.",
"PR size": "Median size of the first-reviewed PRs, in files and changed lines. Larger PRs make slower and weaker reviews.",
"human ttfr": "Median hours from a PR becoming ready to its first review by a person. Lower is better.",
"conflicts": "Count of PRs whose first merge conflict was seen this week. A PR counts one time in its life: a later conflict of the same PR is not counted. The shepherd sweep sees a conflict only while it lasts, so a conflict that is resolved between two sweeps is not counted. Lower is better.",
"rounds": "Median count of agent reviews per PR merged this week, over the whole life of the PR. Lower is better. A rise means that findings take more rounds to settle.",
"aband": "Count of PRs closed without a merge this week whose last agent review did not approve. A rise means that authors give up after review feedback.",
"👍/👎": "Reactions of people on the reviews: thumbs up / thumbs down.",
"ttfr": "Time to first review: median minutes from a PR becoming ready to the agent review. Lower is better. Above 60 minutes, examine the heartbeat gaps.",
"dur": "Median minutes of one review, from the lock to the posted review. Lower is better, but only at equal quality.",
"slowest phase": "The review phase with the longest median time, and that time in minutes.",
"open": "Count of open PRs at the time of the audit.",
"awaiting": "Count of reviewed PRs that wait for a re-review request. A large backlog means the team does not ask for re-reviews.",
"guides": "Count of PRs whose review guide was published this week.",
"heartbeats": "Count of scheduled runs this week, and in brackets the idle share (runs that found nothing to do). A share near 0 with no reviews means something starts work on every run.",
"wake-ups": "Count of runs that found work this week, and in brackets the runs that carried reviews / mention replies. One run can carry more than one kind of work.",
"out-tok": "Output tokens the model wrote this week. At equal work, lower is better: output tokens are the most expensive part of a run.",
"est $": "Estimated spend of the week in US dollars: the counted tokens priced with the table in CONFIG.md. Lower is better. ≥ means that some tokens have no price row, so the value is a minimum.",
"act $": "Actual spend of the week in US dollars, as the platform reports it. A dash means that the platform gave no data for this week.",
"$/rev": "Estimated spend per review in US dollars. Lower is better at equal quality.",
"stalled": "Runs that stopped before the end and were done again / all locked runs. Lower is better: each stalled run is wasted spend.",
"err/warn": "Count of error / warning events in the agent logs this week. Lower is better.",
"🔴/🟡/🟢 checks": "Audit checks of the week: fail / warn / ok. Each fail and warn is in the audit report.",
"Reviews posted": "Count of reviews posted in the week, first reviews and re-reviews together. More reviews is more work done, not better work.",
"Findings raised": "Count of new findings the reviews raised in the week. Read it with the acceptance: many findings that nobody fixes are noise.",
"Findings per review": "New findings divided by reviews. A sudden change means the review became stricter or looser, or the PRs changed.",
"Findings acceptance": "The share of flagged findings that the next re-review found fixed. Higher is better. A low value means authors ignore the findings, or the findings are wrong.",
"Review coverage of merged PRs": "The share (%) of the PRs merged in the week that the agent reviewed. Higher is better. When the value is below 80 %, some changes merge without a review.",
"Review rounds per merged PR": "Median count of agent reviews per PR merged this week. Lower is better: a rise means that findings take more rounds to settle.",
"PRs abandoned after review": "Count of PRs closed without a merge this week whose last agent review did not approve. Lower is better.",
"Median PR size (files)": "Median count of changed files of the first-reviewed PRs. Lower is better: larger PRs make slower and weaker reviews.",
"Time to first human review (h)": "Median hours from a PR becoming ready to its first review by a person. Lower is better.",
"PRs that hit a merge conflict": "Count of PRs whose first merge conflict was seen this week. A PR counts one time in its life: a later conflict of the same PR is not counted. The shepherd sweep sees a conflict only while it lasts, so a conflict that is resolved between two sweeps is not counted. Lower is better.",
"Time to first review (min)": "Median minutes from a PR becoming ready to the agent review: queue wait plus the review itself. Lower is better. Above 60 minutes, examine the heartbeat gaps.",
"Review duration (min)": "Median minutes of one review, from the lock to the posted review. Lower is better, but only at equal quality.",
"Spend per week (est)": "Estimated spend of the week in US dollars: the counted tokens priced with the table in CONFIG.md. Lower is better at equal work.",
"Spend per week (actual)": "Actual spend of the week in US dollars, as the platform reports it. A dash means that the platform gave no data for this week.",
"Spend per review (est)": "Estimated spend divided by reviews. Lower is better at equal quality. This is the efficiency signal.",
"Output tokens": "Output tokens the model wrote in the week. At equal work, lower is better: output tokens are the most expensive part of a run.",
"Idle heartbeats": "The share of scheduled runs that found nothing to do. Higher is better: the gate stops idle runs before they cost tokens. A share near 0 with no reviews means something starts work on every run.",
"Wake-ups": "Count of runs that found work. Each wake-up costs tokens. At equal work, lower is better: many wake-ups for few items means runs start for too little work.",
"Stalled runs": "Count of runs that stopped before the end and were done again. Lower is better: each stalled run is wasted spend.",
"Error events": "Count of error events in the agent logs. Lower is better.",
"APPROVE share": "The share of all reviews of the week that approved. A sudden change against the 4-week average means the review became looser or stricter, or the PRs changed. The audit alerts on a large change.",
"APPROVE share, first reviews": "The share of first reviews that approved. Re-reviews approve more often after fixes, so this share is the cleaner quality signal.",
"REQUEST_CHANGES share": "The share of all reviews of the week that requested changes.",
"Disk used (fullest volume)": "Used space of the fullest volume the agent writes to: work/, the review clones, the backup clone. The audit warns at 85 % and fails at 95 %.",
"work/ size (MB)": "Size of the work/ data directory. The backup clones it into memory, so a fast growth needs attention.",
"disk": "Used space of the fullest volume the agent writes to, and the size of work/.",
"Findings per 100 changed lines": "New findings of first reviews per 100 changed lines of those PRs (a PR counts up to 1000 lines). It removes the PR size from the findings count. Half or double the 4-week value is a change of review depth; the audit alerts on it.",
"Missed earlier": "The share of raised findings that an earlier review round of the same PR had missed. Lower is better. A rise means that the rounds read too narrowly.",
"APPROVE overruled": "The share of PRs this agent approved that a person then overruled: changes requested on the approved commit, or a revert. Lower is better. Each case is a defect the review let through.",
"Runs": "Count of finished agent sessions in the week: every gated fire that found work, the audit and the direct sessions. A crashed session has no record.",
"Run length, median (min)": "Median wall time of one session, from the first to the last transcript line. Lower is better at equal work.",
"Run length, mean (min)": "Mean wall time of one session. A mean far above the median means a few very long runs.",
"Run length, p90 (min)": "Nine of ten sessions were this long or shorter. A rise here, with a flat median, means that some runs got stuck or slow.",
"Review run length, median (min)": "Median wall time of the sessions that posted a review.",
"Cost per run, median": "Median estimated spend of one session in US dollars, priced with the CONFIG table.",
"Cost per run, mean": "Mean estimated spend of one session in US dollars. A mean far above the median means a few very expensive runs.",
"Cache hit ratio": "The share of input tokens read from the prompt cache. Higher is better: cache reads cost a tenth of fresh input.",
"day": "UTC day of the runs.",
"runs": "Finished sessions of the day, and in brackets the count per job.",
"length med/avg": "Median / mean minutes of one session that day.",
"$ med/avg": "Median / mean estimated spend of one session that day, in US dollars.",
"$ day": "Estimated spend of all sessions of the day, in US dollars. ≥ means that some sessions have no price row.",
"awaiting_label backlog": "Count of reviewed PRs that wait for a re-review request. Lower is better. A large backlog means the team does not ask for re-reviews."
}'

# renders one header cell with its help text from $tips; $cls "n" aligns a
# numeric column's header with its right-aligned cells, $dir "a"/"d" marks the
# column the rows arrive sorted by
JQ_TH='
  def th($l; $key; $cls; $dir): ($tips[$key] // "") as $t
    | "<th" + (if $cls == "" then "" else " class=\"\($cls)\"" end)
      + (if $dir == "" then "" else " data-d=\"\($dir)\"" end)
      + (if $t == "" then "" else " title=\"\($t | @html)\"" end)
      + ">\($l | @html)</th>";
  def th($l; $key; $cls): th($l; $key; $cls; "");
  def th($l; $cls): th($l; $l; $cls);
'
JQ_VIEW='
  def f: if . == null then "—" else tostring end;
  def pc: if . == null then "—" else ((. * 100 | round) | tostring + "%") end;
  def cell: if . == null then "<td class=\"n dash\">—</td>" else "<td class=\"n\">\(.)</td>" end;
  # delta against the previous week; the arrow duplicates the sign, so color is
  # never the only signal. $good = "up" when a rising value is the good news,
  # "flat" when neither direction is (a verdict share), which stays neutral.
  def delta($cur; $prev; $good; $unit):
    if $cur == null or $prev == null then ""
    else (((($cur - $prev) * 100 | round) / 100)) as $x
      | if $x == 0 then " <span class=\"d z\">=</span>"
        else (if $good == "flat" then "z" elif ($x > 0) == ($good == "up") then "up" else "down" end) as $cls
          | " <span class=\"d \($cls)\">\(if $x > 0 then "▲" else "▼" end)\((if $x < 0 then -$x else $x end))\($unit)</span>"
        end
    end;
  # relative week-over-week change, the reading most metrics are judged by
  # ("+20%"); ratio columns use percentage points instead, because a percent
  # of a percent is unreadable. A zero or absent baseline yields no delta.
  def rel($cur; $prev; $good):
    if $cur == null or $prev == null then ""
    elif $cur == $prev then " <span class=\"d z\">=</span>"
    elif $prev == 0 then
      (if $good == "flat" then "z" elif ($cur > 0) == ($good == "up") then "up" else "down" end) as $cls
      | " <span class=\"d \($cls)\">\(if $cur > 0 then "▲" else "▼" end) from 0</span>"
    else ((((($cur - $prev) / (if $prev < 0 then -$prev else $prev end)) * 1000 | round) / 10)) as $x
      | if $x == 0 then " <span class=\"d z\">=</span>"
        else (if $good == "flat" then "z" elif ($x > 0) == ($good == "up") then "up" else "down" end) as $cls
          | " <span class=\"d \($cls)\">\(if $x > 0 then "▲" else "▼" end)\((if $x < 0 then -$x else $x end))%</span>"
        end
    end;
  # one summary row: latest week, previous week, w/w change, the mean of the
  # four weeks before the latest, and the change against that mean — the noise
  # filter a single week cannot give.
  def srow($rows; $label; $key; $good; $kind):
    ($rows[-1] // {}) as $c
    | (if ($rows | length) > 1 then $rows[-2] else {} end) as $p
    | [ $rows[:-1][-4:][] | .[$key] | select(. != null) ] as $base
    | (if ($base | length) == 0 then null
       else (($base | add) / ($base | length) * 100 | round) / 100 end) as $avg
    | ($c[$key]) as $cur
    | (if $kind == "pct" then ($cur | if . == null then "—" else ((. * 100 | round) | tostring) + "%" end)
       elif $kind == "usd" then ($cur | if . == null then "—" else "$" + (. | tostring) end)
       else ($cur | if . == null then "—" else tostring end) end) as $curs
    | (if $kind == "pct" then ($p[$key] | if . == null then "—" else ((. * 100 | round) | tostring) + "%" end)
       elif $kind == "usd" then ($p[$key] | if . == null then "—" else "$" + (. | tostring) end)
       else ($p[$key] | if . == null then "—" else tostring end) end) as $prevs
    | (if $kind == "pct" then ($avg | if . == null then "—" else ((. * 100 | round) | tostring) + "%" end)
       elif $kind == "usd" then ($avg | if . == null then "—" else "$" + (. | tostring) end)
       else ($avg | if . == null then "—" else tostring end) end) as $avgs
    | (if $kind == "pct" then delta((if $cur == null then null else $cur * 100 end);
                                    (if $p[$key] == null then null else $p[$key] * 100 end); $good; "pp")
       else rel($cur; $p[$key]; $good) end) as $dww
    | (if $kind == "pct" then delta((if $cur == null then null else $cur * 100 end);
                                    (if $avg == null then null else $avg * 100 end); $good; "pp")
       else rel($cur; $avg; $good) end) as $davg
    | ($tips[$label] // "") as $tip
    | "<tr><td\(if $tip == "" then "" else " title=\"\($tip | @html)\"" end)>\($label)</td><td class=\"n\"><b>\($curs)</b></td><td class=\"n\">\($prevs)</td>"
      + "<td class=\"n\">\(if $dww == "" then "—" else $dww end)</td>"
      + "<td class=\"n\">\($avgs)</td>"
      + "<td class=\"n\">\(if $davg == "" then "—" else $davg end)</td></tr>";
  # one SVG line chart: $series = [{key, scale, color}] over $rows
  def svg($rows; $series):
    ($rows | length) as $n
    | [ $series[] | .key as $k | .scale as $sc | [$rows[] | .[$k] | select(. != null) | . * $sc] ]
    | flatten as $vals
    | (if ($vals | length) == 0 then null else ($vals | max) end) as $peak
    | if $peak == null then "<p class=\"nodata\">not measured yet</p>"
      else (if $peak <= 0 then 1 else $peak end) as $ymax
      | (if $n <= 1 then 0 else 282 / ($n - 1) end) as $step
      | ([ $series[]
           | .key as $k | .scale as $sc | .color as $col
           | [ $rows | to_entries[] | {x: (34 + (.key * $step)),
                                       v: (if (.value[$k]) == null then null else (.value[$k] * $sc) end)} ]
           | reduce .[] as $p ([[]];
               if $p.v == null then . + [[]]
               else (.[0:-1] + [ (.[-1] + [{x: $p.x, y: (80 - ($p.v / $ymax) * 66)}]) ]) end)
           | [ .[] | select(length > 0) ] as $segs
           | ([ $segs[] | select(length > 1)
                | "<polyline points=\"" + ([.[] | "\(.x | . * 10 | round / 10),\(.y | . * 10 | round / 10)"] | join(" ")) + "\" stroke=\"\($col)\"/>" ]
              + [ $segs[] | .[] | "<circle cx=\"\(.x | . * 10 | round / 10)\" cy=\"\(.y | . * 10 | round / 10)\" r=\"1.9\" fill=\"\($col)\"/>" ])
           | join("") ] | join("")) as $paths
      | "<svg viewBox=\"0 0 320 100\" role=\"img\">"
        + "<line class=\"ax\" x1=\"34\" y1=\"80\" x2=\"316\" y2=\"80\"/>"
        + "<line class=\"gr\" x1=\"34\" y1=\"47\" x2=\"316\" y2=\"47\"/>"
        + "<text class=\"lb\" x=\"31\" y=\"17\" text-anchor=\"end\">\((($ymax * 10 | round) / 10))</text>"
        + "<text class=\"lb\" x=\"31\" y=\"83\" text-anchor=\"end\">0</text>"
        + "<text class=\"lb\" x=\"34\" y=\"95\">\($rows[0].week)</text>"
        + (if $n > 1 then "<text class=\"lb\" x=\"316\" y=\"95\" text-anchor=\"end\">\($rows[-1].week)</text>" else "" end)
        + $paths
        # one transparent band per week: pointing to it shows every series of that week
        + ([ $rows | to_entries[]
             | .value as $r
             | (if $n <= 1 then 564 else $step end) as $w
             | ([ $series[] | .name as $nm | .scale as $sc
                  | ($r[.key] | if . == null then "—"
                                else ((. * $sc * 100 | round) / 100 | tostring)
                                     + (if $sc == 100 then "%" else "" end) end) as $v
                  | "\($nm): \($v)" ] | join("\n")) as $txt
             | ([34, 34 + .key * $step - $w / 2] | max) as $x0
             | ([316, 34 + .key * $step + $w / 2] | min) as $x1
             | "<rect class=\"hit\" x=\"\($x0 * 10 | round / 10)\" y=\"10\""
               + " width=\"\(($x1 - $x0) * 10 | round / 10)\" height=\"72\" data-label=\"\($r.week)\">"
               + "<title>\($r.week)\n\($txt | @html)</title></rect>" ] | join(""))
        + "</svg>"
      end;
  def figure($rows; $title; $note; $series):
    "<figure><figcaption>\($title)</figcaption>"
    + "<p class=\"legend\">" + ([$series[] | "<span style=\"color:\(.color)\">●</span> \(.name)"] | join(" · ")) + "</p>"
    + svg($rows; $series)
    + "<p class=\"note\">\($note)</p></figure>";
'
SUMMARY="$(printf '%s' "$DERIVED" | jq -r --argjson tips "$TIPS" "$JQ_VIEW$JQ_TH"'
  . as $rows
  | if length == 0 then "" else
    "<h2>Where it is heading</h2><div class=\"scroll\"><table><thead><tr>"
    + th("metric"; "") + th($rows[-1].week; "latest"; "n")
    + th(if length > 1 then $rows[-2].week else "prev" end; "prev"; "n")
    + th("w/w"; "n") + th("4-week avg"; "n") + th("vs avg"; "n")
    + "</tr></thead><tbody>"
    + ([ srow($rows; "Reviews posted"; "reviews"; "up"; "num"),
         srow($rows; "Findings raised"; "findings_new"; "up"; "num"),
         srow($rows; "Findings per review"; "findings_per_review"; "up"; "num"),
         srow($rows; "Findings acceptance"; "acceptance"; "up"; "pct"),
         srow($rows; "APPROVE share"; "approve_share"; "flat"; "pct"),
         srow($rows; "APPROVE share, first reviews"; "first_approve_share"; "flat"; "pct"),
         srow($rows; "REQUEST_CHANGES share"; "request_changes_share"; "flat"; "pct"),
         srow($rows; "Findings per 100 changed lines"; "findings_per_100_lines"; "flat"; "num"),
         srow($rows; "Missed earlier"; "late_share"; "down"; "pct"),
         srow($rows; "APPROVE overruled"; "overruled_share"; "down"; "pct"),
         srow($rows; "Review coverage of merged PRs"; "coverage"; "up"; "num"),
         srow($rows; "Median PR size (files)"; "pr_files"; "down"; "num"),
         srow($rows; "Time to first human review (h)"; "human_ttfr_h"; "down"; "num"),
         srow($rows; "PRs that hit a merge conflict"; "conflicts"; "down"; "num"),
         srow($rows; "Review rounds per merged PR"; "rounds"; "down"; "num"),
         srow($rows; "PRs abandoned after review"; "abandoned"; "down"; "num"),
         srow($rows; "Time to first review (min)"; "ttfr_min"; "down"; "num"),
         srow($rows; "Review duration (min)"; "duration_min"; "down"; "num"),
         srow($rows; "Spend per week (est)"; "cost_usd"; "down"; "usd"),
         srow($rows; "Spend per week (actual)"; "actual_cost_usd"; "down"; "usd"),
         srow($rows; "Spend per review (est)"; "cost_per_review"; "down"; "usd"),
         srow($rows; "Output tokens"; "out_tokens"; "down"; "num"),
         srow($rows; "Runs"; "runs"; "down"; "num"),
         srow($rows; "Run length, median (min)"; "run_min_median"; "down"; "num"),
         srow($rows; "Run length, mean (min)"; "run_min_mean"; "down"; "num"),
         srow($rows; "Run length, p90 (min)"; "run_min_p90"; "down"; "num"),
         srow($rows; "Review run length, median (min)"; "review_run_min_median"; "down"; "num"),
         srow($rows; "Cost per run, median"; "run_usd_median"; "down"; "usd"),
         srow($rows; "Cost per run, mean"; "run_usd_mean"; "down"; "usd"),
         srow($rows; "Cache hit ratio"; "cache_hit"; "up"; "pct"),
         srow($rows; "Idle heartbeats"; "idle_ratio"; "up"; "pct"),
         srow($rows; "Wake-ups"; "wakeups"; "down"; "num"),
         srow($rows; "Stalled runs"; "stalled"; "down"; "num"),
         srow($rows; "Error events"; "errors"; "down"; "num"),
         srow($rows; "awaiting_label backlog"; "awaiting"; "down"; "num"),
         srow($rows; "Disk used (fullest volume)"; "disk_used_pct"; "down"; "num"),
         srow($rows; "work/ size (MB)"; "work_mb"; "down"; "num") ] | join(""))
    + "</tbody></table></div>"
    + "<p class=\"note\">▲▼ are relative changes; a ratio row changes in percentage points."
    + " Green is the good direction for that row. The 4-week average covers the four weeks"
    + " before the latest one, skipping weeks a metric was not measured.</p>"
  end' 2>/dev/null)"

CHARTS="$(printf '%s' "$DERIVED" | jq -r --argjson tips "$TIPS" "$JQ_VIEW"'
  . as $rows
  | if length == 0 then "" else
    "<div class=\"grid\">"
    + figure($rows; "Reviews & findings raised"; "How much work the agent did and how much it found.";
             [{key:"reviews", scale:1, color:"var(--c1)", name:"reviews posted"},
              {key:"findings_new", scale:1, color:"var(--c2)", name:"findings raised"}])
    + figure($rows; "Spend per week (USD)"; "Estimate: tokens priced by the CONFIG table, a floor when a model is unpriced. Actual: what the platform attributed, where telemetry covers the week.";
             [{key:"cost_usd", scale:1, color:"var(--c1)", name:"est $ / week"},
              {key:"actual_cost_usd", scale:1, color:"var(--c2)", name:"actual $ / week"}])
    + figure($rows; "Spend per review (USD)"; "The efficiency signal: total spend divided by reviews posted.";
             [{key:"cost_per_review", scale:1, color:"var(--c1)", name:"est $ / review"}])
    + figure($rows; "Latency (minutes)"; "Queue wait plus review time, and the review itself.";
             [{key:"ttfr_min", scale:1, color:"var(--c1)", name:"time to first review"},
              {key:"duration_min", scale:1, color:"var(--c2)", name:"review duration"}])
    + figure($rows; "Findings acceptance (%)"; "Share of flagged findings fixed by the next re-review.";
             [{key:"acceptance", scale:100, color:"var(--c1)", name:"fixed / (fixed + still)"}])
    + figure($rows; "Run length (minutes)"; "Wall time of one session: median, mean and the 90th percentile.";
             [{key:"run_min_median", scale:1, color:"var(--c1)", name:"median"},
              {key:"run_min_mean", scale:1, color:"var(--c2)", name:"mean"},
              {key:"run_min_p90", scale:1, color:"var(--c3)", name:"p90"}])
    + figure($rows; "Cost per run (USD)"; "Estimated spend of one session, priced with the CONFIG table.";
             [{key:"run_usd_median", scale:1, color:"var(--c1)", name:"median"},
              {key:"run_usd_mean", scale:1, color:"var(--c2)", name:"mean"}])
    + figure($rows; "Verdicts (%)"; "Approve and request-changes shares. A step that stays after a definition or model change is a change of review quality.";
             [{key:"approve_share", scale:100, color:"var(--c1)", name:"approve, all reviews"},
              {key:"first_approve_share", scale:100, color:"var(--c2)", name:"approve, first reviews"},
              {key:"request_changes_share", scale:100, color:"var(--c3)", name:"request changes"}])
    + figure($rows; "Findings per 100 changed lines"; "New findings of first reviews against the size of those PRs. A step down at equal PR size is a shallower review.";
             [{key:"findings_per_100_lines", scale:1, color:"var(--c1)", name:"findings / 100 lines"}])
    + figure($rows; "Missed earlier & APPROVE overruled (%)"; "Findings an earlier round missed, and approvals a person overruled. Both are review misses; lower is better.";
             [{key:"late_share", scale:100, color:"var(--c1)", name:"missed earlier"},
              {key:"overruled_share", scale:100, color:"var(--c2)", name:"APPROVE overruled"}])
    + figure($rows; "Disk (%)"; "The fullest volume the agent writes to: used space and used inodes.";
             [{key:"disk_used_pct", scale:1, color:"var(--c1)", name:"space used %"},
              {key:"disk_inode_pct", scale:1, color:"var(--c2)", name:"inodes used %"}])
    + figure($rows; "Wasted reviews & idle heartbeats (%)"; "Runs redone after a stall, and the idle share of heartbeats.";
             [{key:"stalled_ratio", scale:100, color:"var(--c2)", name:"stalled runs"},
              {key:"idle_ratio", scale:100, color:"var(--c1)", name:"idle heartbeats"}])
    + figure($rows; "Wake-ups by work"; "Runs that found work, and the runs that carried each kind of work. One run can carry more than one kind.";
             [{key:"wakeups", scale:1, color:"var(--c1)", name:"all wake-ups"},
              {key:"wake_reviews", scale:1, color:"var(--c2)", name:"reviews"},
              {key:"wake_mentions", scale:1, color:"var(--c3)", name:"mention replies"}])
    + "</div>"
  end' 2>/dev/null)"

ROWS_HTML="$(printf '%s' "$DERIVED" | jq -r --argjson tips "$TIPS" "$JQ_VIEW"'
  . as $rows
  | [ to_entries[]
      | .value as $c | (if .key == 0 then null else $rows[.key - 1] end) as $p
      | "<tr><td>\($c.week)</td><td>\(if $c.source == "audit" then "audit" else "backfill" end)</td>"
        + "<td>\($c.version // "—")</td>"
        + "<td class=\"n\"><b>\($c.reviews)</b>\(rel($c.reviews; $p.reviews; "up"))</td>"
        + "<td class=\"n\">\($c.first)/\($c.re_review)</td>"
        + "<td class=\"n\">\($c.approve)/\($c.comment)/\($c.request_changes)</td>"
        + (if $c.findings_new == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.findings_new)\(rel($c.findings_new; $p.findings_new; "up"))</td>" end)
        + (if $c.findings_new == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.f_critical)/\($c.f_warning)/\($c.f_suggestion)</td>" end)
        + ($c.findings_per_review | cell)
        + (if $c.acceptance == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.acceptance | pc)\(delta($c.acceptance * 100;
                    (if $p.acceptance == null then null else $p.acceptance * 100 end); "up"; "pp"))</td>" end)
        + (if $c.coverage == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.coverage)% of \($c.merged)\(delta($c.coverage; $p.coverage; "up"; "pp"))</td>" end)
        + (if $c.pr_files == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.pr_files) files / \($c.pr_lines // "—") lines</td>" end)
        + (if $c.human_ttfr_h == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.human_ttfr_h)h\(rel($c.human_ttfr_h; $p.human_ttfr_h; "down"))</td>" end)
        + ($c.conflicts | cell) + ($c.rounds | cell) + ($c.abandoned | cell)
        + (if $c.up == null then "<td class=\"n dash\">—</td>" else "<td class=\"n\">\($c.up)/\($c.down)</td>" end)
        + (if $c.ttfr_min == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.ttfr_min)\(rel($c.ttfr_min; $p.ttfr_min; "down"))</td>" end)
        + ($c.duration_min | cell)
        + "<td>\($c.top_phase // "—")</td>"
        + ($c.open_prs | cell) + ($c.awaiting | cell) + ($c.guides | cell)
        + (if $c.heartbeats == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.heartbeats) (\($c.idle_ratio | pc))</td>" end)
        + (if $c.wakeups == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.wakeups)\(rel($c.wakeups; $p.wakeups; "down")) (\($c.wake_reviews // "—")/\($c.wake_mentions // "—"))</td>" end)
        + ($c.out_tokens | cell)
        + (if $c.cost_usd == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\(if $c.cost_floor then "≥" else "" end)\($c.cost_usd)\(rel($c.cost_usd; $p.cost_usd; "down"))</td>" end)
        + (if $c.actual_cost_usd == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.actual_cost_usd)\(rel($c.actual_cost_usd; $p.actual_cost_usd; "down"))</td>" end)
        + (if $c.cost_per_review == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.cost_per_review)\(rel($c.cost_per_review; $p.cost_per_review; "down"))</td>" end)
        + (if $c.stalled == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.stalled)/\($c.locked_runs)</td>" end)
        + (if $c.errors == null then "<td class=\"n dash\">—</td>" else "<td class=\"n\">\($c.errors)/\($c.warns)</td>" end)
        + (if $c.c_fail == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.c_fail)/\($c.c_warn)/\($c.c_ok)</td>" end)
        + (if $c.disk_used_pct == null then "<td class=\"n dash\">—</td>"
           else "<td class=\"n\">\($c.disk_used_pct)%\(if $c.work_mb == null then "" else " · \($c.work_mb) MB" end)</td>" end)
        + "</tr>" ] | reverse | join("\n")' 2>/dev/null)"

# the header of the table above, in its column order; "n" marks the columns
# whose cells are right-aligned numbers. The rows arrive newest first, so the
# week column starts sorted descending.
HEAD_WEEKS="$(jq -rn --argjson tips "$TIPS" "$JQ_TH"'
  [ ["week","","d"], ["src",""], ["version",""], ["reviews","n"], ["1st/re","n"],
    ["✅/⚠️/❌","n"], ["found","n"], ["🔴/🟡/🟢","n"], ["f/rev","n"], ["acc","n"],
    ["coverage","n"], ["PR size","n"], ["human ttfr","n"], ["conflicts","n"], ["rounds","n"], ["aband","n"],
    ["👍/👎","n"], ["ttfr","n"], ["dur","n"], ["slowest phase",""], ["open","n"],
    ["awaiting","n"], ["guides","n"], ["heartbeats","n"], ["wake-ups","n"], ["out-tok","n"],
    ["est $","n"], ["act $","n"], ["$/rev","n"], ["stalled","n"], ["err/warn","n"],
    ["🔴/🟡/🟢 checks","n"], ["disk","n"] ]
  | map(th(.[0]; .[0]; .[1]; .[2] // "")) | join("")')"

# runs per day over the latest four recorded weeks (docs/trends.md → Runs),
# newest day first, plus one chart of the same days
DAYS_HTML="$(printf '%s' "$DERIVED" | jq -r --argjson tips "$TIPS" "$JQ_VIEW$JQ_TH"'
  [ .[-4:][] | (.days // [])[] ] | sort_by(.day) as $d
  | if ($d | length) == 0 then "" else
    "<h2>Runs by day</h2>"
    + figure([ $d[] | . + {week: .day} ]; "Run length and cost per day"; "Median minutes of one session, and the median spend of one session in cents.";
             [{key:"min_median", scale:1, color:"var(--c1)", name:"median minutes"},
              {key:"usd_median", scale:100, color:"var(--c2)", name:"median cents"}])
    + "<div class=\"scroll\"><table><thead><tr>"
    + ([ ["day",""], ["runs","n"], ["reviews","n"], ["length med/avg","n"], ["$ med/avg","n"], ["$ day","n"] ]
       | map(th(.[0]; .[0]; .[1])) | join(""))
    + "</tr></thead><tbody>"
    + ([ $d | reverse[]
         | "<tr><td>\(.day)</td>"
           + "<td class=\"n\">\(.runs) (\(.by_job | to_entries | map("\(.key) \(.value)") | join(", ")))</td>"
           + "<td class=\"n\">\(.reviews)</td>"
           + "<td class=\"n\">\(.min_median | f) / \(.min_mean | f)</td>"
           + "<td class=\"n\">\(.usd_median | f) / \(.usd_mean | f)</td>"
           + "<td class=\"n\">\(if .unpriced > 0 then "≥" else "" end)\(.usd_total | f)</td></tr>" ] | join(""))
    + "</tbody></table></div>"
  end' 2>/dev/null)"

LATEST="$(printf '%s' "$DERIVED" | jq -r '(last // {}) | .week // "no weeks yet"')"
PRICED="$(printf '%s' "$PRICES" | jq 'length')"
BOT_H="$(cfg bot_display_name)"; BOT_H="$(printf '%s' "${BOT_H:-Code Guardian}" | jq -Rr '@html')"

cat <<EOF
<!doctype html>
<meta charset="utf-8">
<title>Weekly trends</title>
<style>
/* Role tokens, both modes selected explicitly; values shared with the
   benchmark report so the two artifacts read as one system. */
:root{
  color-scheme:light dark;
  --surface:#fcfcfb;--plane:#f9f9f7;--head:#f2f2f0;
  --ink:#0b0b0b;--ink-2:#52514e;--ink-muted:#898781;
  --rule:#e1e0d9;--rule-strong:#c3c2b7;
  --seq:#2a78d6;--good:#006300;--bad:#d03b3b;
  --c1:#2a78d6;--c2:#b8641f;--c3:#7c4dbf;
}
@media (prefers-color-scheme:dark){:root{
  --surface:#1a1a19;--plane:#0d0d0d;--head:#232322;
  --ink:#fff;--ink-2:#c3c2b7;--ink-muted:#898781;
  --rule:#2c2c2a;--rule-strong:#383835;
  --seq:#3987e5;--good:#0ca30c;--bad:#e66767;
  --c1:#3987e5;--c2:#e0a03c;--c3:#a883e6;
}}
body{font-family:system-ui,-apple-system,'Segoe UI',sans-serif;margin:0 auto;
  padding:2rem 1rem;max-width:84rem;color:var(--ink);background:var(--plane);
  line-height:1.5;-webkit-text-size-adjust:100%}
h1{font-size:1.35rem;letter-spacing:-.01em;margin:0 0 .4rem}
h2{font-size:1.05rem;margin:2.2rem 0 .3rem;padding-bottom:.25rem;
  border-bottom:1px solid var(--rule-strong)}
p.meta{color:var(--ink-2);font-size:.82rem;max-width:60rem;margin:.3rem 0 1.4rem}
.grid{display:grid;gap:1rem;grid-template-columns:repeat(auto-fit,minmax(min(100%,30rem),1fr))}
figure{margin:0;padding:.7rem .8rem .5rem;background:var(--surface);
  border:1px solid var(--rule);border-radius:6px}
figcaption{font-size:.85rem;font-weight:600;margin-bottom:.1rem}
.legend{font-size:.75rem;color:var(--ink-2);margin:.1rem 0 .3rem}
.note{font-size:.72rem;color:var(--ink-muted);margin:.25rem 0 0}
.nodata{font-size:.78rem;color:var(--ink-muted);margin:.6rem 0 1.4rem}
svg{width:100%;height:auto;display:block;overflow:visible}
svg polyline{fill:none;stroke-width:1.6}
svg .ax{stroke:var(--rule-strong);stroke-width:.8}
svg .gr{stroke:var(--rule);stroke-width:.6;stroke-dasharray:2 2}
svg .lb{font-size:5.5px;fill:var(--ink-muted);font-family:system-ui,sans-serif}
svg .hit{fill:transparent}
svg .hit:hover,svg .hit:focus{fill:color-mix(in srgb,var(--seq) 10%,transparent);outline:none}
.scroll{overflow-x:auto;background:var(--surface);border:1px solid var(--rule);
  border-radius:6px}
table{border-collapse:collapse;width:100%;font-size:.82rem;margin:0}
th,td{padding:.36rem .6rem;text-align:left;border-bottom:1px solid var(--rule);
  white-space:nowrap}
th{background:var(--head);cursor:pointer;user-select:none;font-weight:600;
  color:var(--ink-2)}
th:hover{color:var(--ink)}
th.n{text-align:right}
${REPORT_TIP_CSS}
th[data-d="a"]::after{content:" ▲";color:var(--seq)}
th[data-d="d"]::after{content:" ▼";color:var(--seq)}
tbody tr:last-child td{border-bottom:0}
td.n{text-align:right;font-variant-numeric:tabular-nums}
tr:hover td{background:color-mix(in srgb,var(--seq) 8%,transparent)}
.d{font-size:.75rem;font-variant-numeric:tabular-nums;white-space:nowrap}
.d.up{color:var(--good)}.d.down{color:var(--bad)}.d.z{color:var(--ink-muted)}
td.dash{color:var(--ink-muted)}
</style>
<h1>${BOT_H} — weekly trends</h1>
<p class="meta">Latest week: ${LATEST} · ${WEEKS} week(s) on record · ${PRICED}
price row(s) loaded. One row per ISO week, appended by the weekly audit; rows
marked <b>backfill</b> were reconstructed from the review history and carry
only what that history records. "—" means not measured that week, never zero.
Deltas (▲▼) are the relative change against the previous week — green when the
value moved the good way for its column, so ▼ is green on cost, latency and
stalls; ratio columns change in percentage points (pp).
Spend is a token estimate from the CONFIG price table, and "≥" marks a week
whose tokens include a model the table does not price. Point to a header for
its meaning; click it to sort. Newest week first.
Semantics: docs/trends.md.</p>
${SUMMARY}
<h2>Week over week</h2>
${CHARTS}
${DAYS_HTML}
<h2>Every week</h2>
<div class=scroll>
<table>
<thead>
<tr>${HEAD_WEEKS}</tr>
</thead>
<tbody>
${ROWS_HTML}
</tbody>
</table>
</div>
<script>
// Sort only — no external assets (the artifact viewer allows no network).
// Numeric when every cell parses as a number, else text.
document.querySelectorAll('th').forEach(function(th){
  th.addEventListener('click',function(){
    var i=th.cellIndex, tb=th.closest('table').tBodies[0], rows=[].slice.call(tb.rows);
    var dir=th.dataset.d==='a'?'d':'a';
    th.closest('tr').querySelectorAll('th').forEach(function(o){delete o.dataset.d});
    th.dataset.d=dir;
    var val=function(r){var t=(r.cells[i]?r.cells[i].textContent:'').trim()
      .replace(/[▲▼=]/g,'').replace(/[≥%,]/g,'').trim();
      if(/^\d{4}-W\d{2}$/.test(t))return null; // an ISO week sorts as text
      var n=parseFloat(t); return isNaN(n)?null:n;};
    var numeric=rows.every(function(r){var t=(r.cells[i]?r.cells[i].textContent:'').trim();
      return t==='—'||val(r)!==null;});
    rows.sort(function(a,b){
      if(numeric){var x=val(a),y=val(b);
        if(x===null)return 1; if(y===null)return -1; return dir==='a'?x-y:y-x;}
      var s=(a.cells[i]?a.cells[i].textContent:''),t=(b.cells[i]?b.cells[i].textContent:'');
      return dir==='a'?s.localeCompare(t):t.localeCompare(s);});
    rows.forEach(function(r){tb.appendChild(r)});
  });
});
${REPORT_TIP_JS}
</script>
EOF
