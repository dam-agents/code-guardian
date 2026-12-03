#!/usr/bin/env bash
# verify-onboarding.sh — one-shot structure verification of an onboarded agent.
#
# Runs once at the end of ONBOARDING (Step 7, after the sentinel is written)
# and checks that onboarding produced what it promises: the definition
# checkout at $HOME and the work/ state files, with the STRUCTURE the
# templates define (ONBOARDING Steps 3b/4, docs/review-mechanics.md → Review tracking state).
# Shape only — required files, required keys, enum values, table headers,
# row formats; the data inside is never judged. The goal: every deployed
# instance looks the same apart from its configuration values.
#
# Detects, never repairs (same contract as preflight.sh): no GitHub writes, no
# local writes beyond one structured log event. Every FAIL line carries a
# `fix:` instruction for the agent to apply; re-run after fixing until the
# script prints PASS.
#
#   ok   <check> — <detail>                      passed
#   warn <check> — <detail>                      informational, never blocks
#   FAIL <check> — <problem> — fix: <instruction>
#
# Default run is offline (structure only). `--live` adds the "does it actually
# work" pass on top: GitHub authentication per configured host, bot identity,
# target/definition/work-repo access, the re-review label, every skill source,
# and one read-only `preflight.sh review` as the end-to-end proof (which writes
# its own log lines and warms the skill cache — no GitHub writes).
#
# Exit 0 iff nothing FAILed.
#
# Requires: bash, git, jq, sed/grep/cut/tr (no awk — not available in the pod);
# `--live` additionally needs an authenticated `gh`.

set -u
export LC_ALL=C

LIVE=0
case "${1:-}" in
  (--live) LIVE=1;;
  ('') ;;
  (*) printf 'usage: %s [--live]\n' "$0" >&2; exit 2;;
esac

HOME_DIR="${HOME:-/home/agent}"
WORK="${WORK_DIR:-$HOME_DIR/work}"
CONFIG="$WORK/CONFIG.md"

# structured events log (docs/logging.md); no-op fallback keeps set -u safe
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if ! . "$SCRIPT_DIR/log.sh" 2>/dev/null; then logev() { :; }; fi

CHECKS=0; FAILS=0; WARNS=0
ok()   { CHECKS=$((CHECKS+1)); printf 'ok   %s — %s\n' "$1" "$2"; }
fail() { CHECKS=$((CHECKS+1)); FAILS=$((FAILS+1)); printf 'FAIL %s — %s — fix: %s\n' "$1" "$2" "$3"; }
warn() { WARNS=$((WARNS+1)); printf 'warn %s — %s\n' "$1" "$2"; }

# the runtime's own reader (cfg, trim, refhost/refslug)
. "$SCRIPT_DIR/lib/common.sh"

# ---------------------------------------------------------------- definition
if [ -d "$HOME_DIR/.git" ]; then
  ok def-git "definition checkout present at \$HOME"

  if grep -q '^/\*$' "$HOME_DIR/.gitignore" 2>/dev/null; then
    ok def-gitignore "allowlist .gitignore in place ('/*' rule)"
  else
    fail def-gitignore "the allowlist rule '/*' is missing from .gitignore" \
      "restore the repo's own file: git -C \"\$HOME\" checkout -- .gitignore (ONBOARDING Step 1)"
  fi

  DIRTY="$(git -C "$HOME_DIR" status --porcelain 2>/dev/null)"
  if [ -z "$DIRTY" ]; then
    ok def-clean "git status clean — no leaks, no modified or missing definition files"
  else
    fail def-clean "git status not clean: $(printf '%s' "$DIRTY" | head -5 | tr '\n' ';' )" \
      "untracked paths (work/, .ssh, …) mean a broken allowlist — fix .gitignore per ONBOARDING Step 2; a modified/deleted definition file is restored with git -C \"\$HOME\" checkout -- <file> (never git clean)"
  fi

  # definition_repo is `[<host>/]<owner>/<repo>`; a bare slug means the ambient
  # default host, so origin must still name that host and not just any
  DEF_REF="$(cfg definition_repo)"
  if [ -n "$DEF_REF" ]; then
    DEF_HOST="$(refhost "$DEF_REF")"; DEF_REPO="$(refslug "$DEF_REF")"
    ORIGIN="$(git -C "$HOME_DIR" remote get-url origin 2>/dev/null)"
    case "$ORIGIN" in
      *"$DEF_HOST"[:/]"$DEF_REPO".git|*"$DEF_HOST"[:/]"$DEF_REPO")
        ok def-origin "origin matches definition_repo" ;;
      *)
        fail def-origin "origin is '$ORIGIN' but definition_repo is '$DEF_REF'" \
          "git -C \"\$HOME\" remote set-url origin \"https://<host>/<owner/repo>.git\" — or correct the definition_repo key" ;;
    esac
  fi

  DEF_BRANCH="$(cfg definition_branch)"; DEF_BRANCH="${DEF_BRANCH:-main}"
  CUR_BRANCH="$(git -C "$HOME_DIR" symbolic-ref --short -q HEAD 2>/dev/null)"
  if [ "$CUR_BRANCH" = "$DEF_BRANCH" ]; then
    ok def-branch "checkout on '$DEF_BRANCH'"
  else
    fail def-branch "checkout is on '${CUR_BRANCH:-<detached>}' but definition_branch is '$DEF_BRANCH'" \
      "switch back per docs/persistence.md → Tracked branch"
  fi
else
  fail def-git "no git repository at \$HOME" "run ONBOARDING Step 1 (init + fetch + hard reset — never git clone into \$HOME)"
fi

# The schedule gate — every scheduled run but the audit starts with it, so a
# missing or unparsable file sends the whole cadence through its "gate broke"
# path (docs/worklist.md → **The schedule gate**). Structure only: the gate is
# never executed here, because one fire is one gate pass and the live
# section below already runs preflight once.
GATE="$SCRIPT_DIR/precheck.sh"
if [ ! -f "$GATE" ]; then
  fail precheck "scripts/precheck.sh missing" \
    "git -C \"\$HOME\" checkout -- scripts/precheck.sh (definition file, ONBOARDING Step 1)"
elif ! bash -n "$GATE" 2>/dev/null; then
  fail precheck "scripts/precheck.sh does not parse" \
    "bash -n \"\$HOME/scripts/precheck.sh\" and fix what it reports"
else
  ok precheck "schedule gate present and parses"
fi
# the monitor's detector, which the gate runs for the monitor schedule — never
# executed here either: a pass claims the alerts it finds (docs/monitor.md)
if bash -n "$SCRIPT_DIR/monitor.sh" 2>/dev/null && [ -f "$SCRIPT_DIR/monitor.sh" ]; then
  ok monitor "scripts/monitor.sh present and parses"
else
  fail monitor "scripts/monitor.sh missing or does not parse" \
    "git -C \"\$HOME\" checkout -- scripts/monitor.sh (definition file, ONBOARDING Step 1)"
fi

SENTINEL="$HOME_DIR/.code-guardian-onboarded"
if [ ! -f "$SENTINEL" ]; then
  fail sentinel "\$HOME/.code-guardian-onboarded missing" \
    "finish ONBOARDING Step 7 (it writes the sentinel), then re-run this script"
elif head -1 "$SENTINEL" | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z'; then
  ok sentinel "present with a UTC timestamp"
else
  fail sentinel "content is not a UTC timestamp" \
    'date -u +%Y-%m-%dT%H:%M:%SZ > "$HOME/.code-guardian-onboarded"'
fi

# Harness adapter (ONBOARDING Step 1b) — the adapter of the harness this runs on.
. "$SCRIPT_DIR/lib/harness.sh"
if [ "$(cg_harness)" = pi ]; then
  if [ -z "$(HOME="$HOME_DIR" bash "$SCRIPT_DIR/harness/pi/install.sh" --check 2>/dev/null)" ]; then
    ok hooks "pi extension linked"
  else
    fail hooks "pi adapter not current: pi-extension" \
      "bash \"\$HOME/scripts/harness/pi/install.sh\" (ONBOARDING Step 1b, idempotent)"
  fi
elif [ "$(cg_harness)" != claude-code ]; then
  ok hooks "harness without an adapter — adapter hooks not applicable"
else
  SETTINGS="$HOME_DIR/.claude/settings.json"
  MISSING_HOOKS=""
  for h in log-tool-event.sh log-session-tokens.sh log-review-step.sh enforce-review-completion.sh guard-definition-issue.sh \
           log-permission-denied.sh log-api-failure.sh; do
    grep -q "$h" "$SETTINGS" 2>/dev/null || MISSING_HOOKS="$MISSING_HOOKS $h"
  done
  grep -qF '[code-guardian]' "$SETTINGS" 2>/dev/null || MISSING_HOOKS="$MISSING_HOOKS automode-rules"
  # the parts install.sh --check names, each once
  for p in $(HOME="$HOME_DIR" bash "$SCRIPT_DIR/harness/claude-code/install.sh" --check 2>/dev/null); do
    case " $MISSING_HOOKS " in (*" $p "*) ;; (*) MISSING_HOOKS="$MISSING_HOOKS $p";; esac
  done
  if [ -z "$MISSING_HOOKS" ]; then
    ok hooks "all adapter hooks, auto-mode rules, the tool deny list and the review-skill agent installed"
  else
    fail hooks "adapter not current:$MISSING_HOOKS" \
      "bash \"\$HOME/scripts/harness/claude-code/install.sh\" (ONBOARDING Step 1b, idempotent)"
  fi
fi

# --------------------------------------------------------------------- work/
if [ ! -d "$WORK" ]; then
  fail work-dir "work/ does not exist" "run ONBOARDING Step 3 (provision work/)"
else
  ok work-dir "work/ present"

  if [ -e "$WORK/.git" ]; then
    fail work-plain "work/.git exists — work/ must stay a plain data directory (docs/persistence.md)" \
      "delete the stray work/.git directory (state files stay in place; backup history lives on the work_repo remote)"
  else
    ok work-plain "plain data directory (no .git)"
  fi

  # --- CONFIG.md: required keys, slug shapes, enum values
  if [ ! -f "$CONFIG" ]; then
    fail config "work/CONFIG.md missing" "create it with the operator per ONBOARDING Step 4"
  else
    ok config "work/CONFIG.md present"

    for k in definition_repo bot_login review_marker; do
      if [ -n "$(cfg "$k")" ]; then
        ok "config-$k" "set"
      else
        fail "config-$k" "required key missing or empty" \
          "add '- $k: …' per ONBOARDING Step 4 (semantics: docs/config.md)"
      fi
    done

    for k in definition_repo github_repo work_repo; do
      v="$(cfg "$k")"
      if [ -n "$v" ] && ! printf '%s' "$v" | grep -Eq '^([A-Za-z0-9._-]+/)?[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$'; then
        fail "config-$k-shape" "'$v' is not a [host/]owner/repo reference" "correct the '- $k:' value"
      fi
      # a bare reference resolves through the shell's GH_HOST, which a fresh
      # volume does not carry; under a non-github.com default it must name its host
      case "$v" in (*/*/*|'') ;; (*)
        [ "$DEFAULT_HOST" = github.com ] || fail "config-$k-host" \
          "'$v' names no host while the default host is $DEFAULT_HOST — a restore onto a fresh volume would resolve it to github.com" \
          "write the host explicitly: '- $k: <host>/$v' (github.com/$v for github.com) — docs/config.md";;
      esac
    done

    # CONFIG.md is the only place the target repo comes from, so a missing key
    # stops every scheduled run at pre-flight.
    if [ -n "$(cfg github_repo)" ]; then
      ok config-github_repo "stored — the target resolves in every fresh run"
    else
      fail config-github_repo "target repo unresolvable — no '- github_repo:' key" \
        "add '- github_repo: <[host/]owner/repo>' (ONBOARDING Step 4 item 1); preflight fails every run without it"
    fi

    # A renamed/prosified key is invisible to cfg(), so the runtime silently
    # uses defaults — list what the reader will never see.
    KNOWN_KEYS="github_repo work_repo definition_repo definition_branch bot_login bot_display_name review_marker rereview_label rereview_delta_label rereview_trigger urgent_label review_progress ci_triage review_dispatch session_awareness mention_replies mention_authors project_profile guide_label approve_after_rounds github_verdict skip_human_reviewed rereview_requires_commits slack_notifications merge_ready_nudge audit_report audit_trend audit_infographic definition_issues channel_definition_prs survey survey_report survey_report_findings survey_interval_days daily_brief brief_language benchmark benchmark_judge benchmark_report benchmark_reference_model benchmark_max_parallel benchmark_decision_rule escalation_owner monitor_owner stall_alert_threshold review_anomaly_factor model_alert_threshold github_alert_threshold classifier_alert_threshold monitor_slack_direct health_dashboard log_level active_hours active_days shepherd_scope human_review_paths auto_merge auto_merge_label auto_merge_max_lines auto_merge_method agent_fixes agent_fix_label review_interval_active review_interval_quiet agent_manifest review_guide review_guide_viewers audit_trend_viewers agent_manifest_viewers health_dashboard_viewers survey_report_viewers benchmark_report_viewers"
    UNKNOWN_KEYS=""
    while IFS= read -r k; do
      [ -z "$k" ] && continue
      case " $KNOWN_KEYS " in *" $k "*) ;; *) UNKNOWN_KEYS="$UNKNOWN_KEYS '$k'" ;; esac
    done <<EOF
$(sed -n 's/^-[[:space:]]*\([A-Za-z0-9 _-]*\):.*$/\1/p' "$CONFIG")
EOF
    if [ -n "$UNKNOWN_KEYS" ]; then
      warn config-keys "bullet(s) the runtime never reads:$UNKNOWN_KEYS — CONFIG.md is parsed as '- <key>: <value>' with the key names of docs/config.md (example: ONBOARDING Step 4 → Final shape)"
    else
      ok config-keys "every '- key:' bullet is a known configuration key"
    fi

    chk_enum() { # <key> <allowed-regex> <allowed-list-for-humans>
      local v; v="$(cfg "$1")"
      [ -z "$v" ] && return 0
      if printf '%s' "$v" | grep -Eq "^($2)\$"; then
        ok "config-$1" "'$v'"
      else
        fail "config-$1" "invalid value '$v'" "set one of: $3 (docs/config.md)"
      fi
    }
    chk_enum slack_notifications 'enabled|disabled' 'enabled | disabled'
    chk_enum rereview_trigger 'label|review-request|both' 'label | review-request | both'
    chk_enum mention_replies 'enabled|disabled' 'enabled | disabled'
    chk_enum mention_authors 'collaborators|anyone' 'collaborators | anyone'
    chk_enum review_progress 'enabled|disabled' 'enabled | disabled'
    chk_enum ci_triage 'enabled|disabled' 'enabled | disabled'
    chk_enum review_dispatch 'enabled|disabled' 'enabled | disabled'
    chk_enum session_awareness 'enabled|disabled' 'enabled | disabled'
    chk_enum merge_ready_nudge 'enabled|disabled' 'enabled | disabled'
    chk_enum audit_infographic 'enabled|disabled' 'enabled | disabled'
    chk_enum monitor_slack_direct 'enabled|disabled' 'enabled | disabled'
    chk_enum shepherd_scope 'all|needs_human' 'all | needs_human'
    chk_enum auto_merge 'enabled|disabled' 'enabled | disabled'
    chk_enum auto_merge_method 'squash|merge|rebase' 'squash | merge | rebase'
    chk_enum auto_merge_max_lines '[0-9]+' 'an integer'
    chk_enum approve_after_rounds '[1-9][0-9]*' 'a positive integer'
    chk_enum skip_human_reviewed 'enabled|disabled' 'enabled | disabled'
    chk_enum rereview_requires_commits 'enabled|disabled' 'enabled | disabled'
    chk_enum github_verdict 'enabled|disabled' 'enabled | disabled'
    if [ "$(cfg github_verdict)" = disabled ]; then
      [ -n "$(cfg approve_after_rounds)" ] \
        && warn config-github_verdict "approve_after_rounds has no effect on GitHub while github_verdict is disabled — every review posts as a COMMENT"
      [ "$(cfg auto_merge)" = enabled ] \
        && warn config-github_verdict "auto_merge still merges on the agent's own APPROVE verdict while github_verdict is disabled — GitHub's required reviews then come from people"
    fi
    if [ "$(cfg auto_merge)" = "enabled" ]; then
      if [ -n "$(cfg auto_merge_label)" ]; then
        ok config-auto_merge_label "'$(cfg auto_merge_label)'"
      else
        fail config-auto_merge_label "auto_merge is enabled without a label" \
          "set auto_merge_label to the human-managed consent label (docs/config.md)"
      fi
    fi
    chk_enum agent_fixes 'enabled|disabled' 'enabled | disabled'
    if [ "$(cfg agent_fixes)" = "enabled" ]; then
      if [ -n "$(cfg agent_fix_label)" ]; then
        ok config-agent_fix_label "'$(cfg agent_fix_label)'"
      else
        fail config-agent_fix_label "agent_fixes is enabled without a label" \
          "set agent_fix_label to the human-managed label that asks for a fix round (docs/config.md)"
      fi
    fi
    chk_enum survey 'enabled|disabled' 'enabled | disabled'
    chk_enum daily_brief 'enabled|disabled' 'enabled | disabled'
    chk_enum survey_interval_days '[0-9]+' 'an integer of days'
    chk_enum benchmark 'enabled|disabled' 'enabled | disabled'
    chk_enum project_profile 'enabled|disabled' 'enabled | disabled'
    chk_enum audit_report 'enabled|disabled' 'enabled | disabled'
    chk_enum definition_issues 'enabled|disabled' 'enabled | disabled'
    chk_enum channel_definition_prs 'enabled|disabled' 'enabled | disabled'
    # publish keys (docs/artifact.md → Visibility); `dam` is the earlier name of public
    for k in review_guide audit_trend agent_manifest health_dashboard survey_report benchmark_report; do
      chk_enum "$k" "public|restricted|private|off|dam" "public | restricted | private | off"
      chk_enum "${k}_viewers" '(desk|[^@, ]+@[^@, ]+[.][^@, ]+)( *, *(desk|[^@, ]+@[^@, ]+[.][^@, ]+))*' 'comma-separated emails, desk for everyone on the Desk'
    done
    chk_enum survey_report_findings 'enabled|disabled' 'enabled | disabled'
    chk_enum benchmark_max_parallel '[1-9][0-9]*' 'a positive integer'
    chk_enum benchmark_decision_rule 'cheapest_not_worse|best_quality|cost_cap:[0-9]+(\.[0-9]+)?' 'cheapest_not_worse | best_quality | cost_cap:<N>'
    chk_enum log_level 'info|debug' 'info | debug'
    chk_enum stall_alert_threshold '[0-9]+|off' 'an integer | 0 | off'
    chk_enum review_anomaly_factor '0+(\.0+)?|0*[1-9][0-9]*(\.[0-9]+)?|off' 'a number of 1 or more | 0 | off'
    chk_enum model_alert_threshold '[0-9]+|off' 'an integer | 0 | off'
    chk_enum github_alert_threshold '[0-9]+|off' 'an integer | 0 | off'
    chk_enum classifier_alert_threshold '[0-9]+|off' 'an integer | 0 | off'
    # Review cadence (docs/config.md). Both intervals must
    # divide 60 or `*/N` fires unevenly across the hour boundary, and an active
    # window that wraps midnight is not expressible as a single cron.
    chk_enum review_interval_active '1|2|3|4|5|6|10|12|15|20|30|60' 'a divisor of 60: 1 2 3 4 5 6 10 12 15 20 30 60'
    chk_enum review_interval_quiet  '1|2|3|4|5|6|10|12|15|20|30|60' 'a divisor of 60: 1 2 3 4 5 6 10 12 15 20 30 60'
    chk_enum active_days 'Mon-Fri|Mon-Sun|(Mon|Tue|Wed|Thu|Fri|Sat|Sun)(,(Mon|Tue|Wed|Thu|Fri|Sat|Sun))*' \
      'Mon-Fri | Mon-Sun | a comma list of day abbreviations (Mon,Tue,...)'
    AH="$(cfg active_hours)"
    if [ -n "$AH" ]; then
      if printf '%s' "$AH" | grep -Eq '^([01][0-9]|2[0-3])-([01][0-9]|2[0-3])$'; then
        if [ "${AH%-*}" -le "${AH#*-}" ]; then
          ok config-active_hours "'$AH'"
        else
          fail config-active_hours "'$AH' spans midnight" \
            "use an ascending HH-HH range — one cron cannot wrap midnight (ONBOARDING Step 6a)"
        fi
      else
        fail config-active_hours "invalid value '$AH'" \
          "use an ascending 'HH-HH' range of platform-timezone hours, both ends inclusive (e.g. 08-21)"
      fi
    fi

    # --- ## Review skills table shape (rows: docs/skills.md)
    if grep -q '^## Review skills' "$CONFIG"; then
      SKILL_ROWS="$(cfg_table 'Review skills' | grep -v '^|[ :-]*|' || true)"
      HEADER="$(printf '%s\n' "$SKILL_ROWS" | head -1)"
      if printf '%s' "$HEADER" | grep -Eq '^\|[[:space:]]*skill[[:space:]]*\|[[:space:]]*source[[:space:]]*\|[[:space:]]*trigger[[:space:]]*\|[[:space:]]*section[[:space:]]*\|$'; then
        ok skills-header "review-skills table header matches"
      elif [ -n "$HEADER" ]; then
        fail skills-header "unexpected header '$HEADER'" \
          "use '| skill | source | trigger | section |' (ONBOARDING Step 4 item 7, docs/skills.md)"
      fi
      BAD_SKILL=""; BAD_TRIGGER=""
      while IFS= read -r row; do
        [ -z "$row" ] && continue
        cells=$(printf '%s' "$row" | tr -cd '|' | wc -c | tr -d ' ')
        src="$(trim "$(printf '%s' "$row" | cut -d'|' -f3)")"
        if [ "$cells" -ne 5 ] \
           || [ -z "$(trim "$(printf '%s' "$row" | cut -d'|' -f2)")" ] \
           || [ -z "$(trim "$(printf '%s' "$row" | cut -d'|' -f4)")" ] \
           || [ -z "$(trim "$(printf '%s' "$row" | cut -d'|' -f5)")" ] \
           || { [ "$src" != "harness" ] && ! printf '%s' "$src" | grep -Eq '^([A-Za-z0-9._-]+/)?[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$'; }; then
          BAD_SKILL="$BAD_SKILL | $row"
        fi
        # trigger: always | issue | a comma list of extensions — an unknown
        # value reads as an extension list and the skill silently never runs
        # (docs/skills.md → Triggers & file routing)
        trig="$(trim "$(printf '%s' "$row" | cut -d'|' -f4)")"
        case "$trig" in
          (''|always|issue) ;;
          (*) printf '%s' "$trig" | grep -Eq '^\.[A-Za-z0-9]+(,[[:space:]]*\.[A-Za-z0-9]+)*$' || BAD_TRIGGER="$BAD_TRIGGER | $row";;
        esac
      done <<EOF
$(printf '%s\n' "$SKILL_ROWS" | tail -n +2)
EOF
      if [ -z "$BAD_SKILL" ]; then
        ok skills-rows "review-skills rows well-formed"
      else
        fail skills-rows "malformed row(s):$BAD_SKILL" \
          "each row needs 4 non-empty cells and source = 'harness' or a [host/]owner/repo reference (docs/skills.md)"
      fi
      if [ -z "$BAD_TRIGGER" ]; then
        ok skills-trigger "review-skills triggers valid"
      else
        fail skills-trigger "unknown trigger(s):$BAD_TRIGGER" \
          "a trigger is 'always', 'issue', or a comma list of extensions such as '.ts,.js' (docs/skills.md → Triggers & file routing)"
      fi
    fi

    # --- Slack coupling: roster + escalation owner
    if [ "$(cfg slack_notifications)" = "enabled" ]; then
      if [ ! -f "$WORK/DEVELOPERS.md" ]; then
        fail roster "slack_notifications enabled but work/DEVELOPERS.md missing" \
          "build the roster per ONBOARDING Step 4 → Build the developer roster"
      else
        # login -> slack_id, preflight's own parser (lib/common.sh → roster_tsv)
        ROSTER="$(roster_tsv "$WORK/DEVELOPERS.md")"
        if [ -n "$ROSTER" ]; then
          ok roster "DEVELOPERS.md has $(printf '%s\n' "$ROSTER" | grep -c .) parseable member(s)"
        else
          fail roster "no parseable member entries in DEVELOPERS.md" \
            "use the table format from ONBOARDING Step 4 → Build the developer roster ('| login | slack_id | … |'), or 'login:' + 'slack_id:' bullet pairs"
        fi
        EO="$(cfg escalation_owner)"
        if [ -z "$EO" ]; then
          fail escalation-owner "slack_notifications enabled but escalation_owner missing" \
            "pick one roster login with a slack_id (ONBOARDING Step 4 item 9)"
        else
          EO_SLACK="$(printf '%s\n' "$ROSTER" | while IFS="$(printf '\t')" read -r l sid; do
              [ "$l" = "$EO" ] && { printf '%s' "$sid"; break; }; done)"
          if printf '%s' "${EO_SLACK:-}" | grep -Eq "$SLACK_ID_RE"; then
            ok escalation-owner "'$EO' is a roster member with a slack_id"
          else
            fail escalation-owner "'$EO' is not a roster login with a valid slack_id" \
              "add the member (or their 'U…' Slack id) to work/DEVELOPERS.md, or pick another owner (ONBOARDING Step 4 item 9)"
          fi
        fi
        MO="$(cfg monitor_owner)"
        if [ -z "$MO" ]; then
          ok monitor-owner "unset — the monitor's alerts DM the escalation owner"
        else
          MO_SLACK="$(printf '%s\n' "$ROSTER" | while IFS="$(printf '\t')" read -r l sid; do
              [ "$l" = "$MO" ] && { printf '%s' "$sid"; break; }; done)"
          if printf '%s' "${MO_SLACK:-}" | grep -Eq "$SLACK_ID_RE"; then
            ok monitor-owner "'$MO' is a roster member with a slack_id"
          else
            fail monitor-owner "'$MO' is not a roster login with a valid slack_id" \
              "add the member (or their 'U…' Slack id) to work/DEVELOPERS.md, or clear the key (ONBOARDING Step 4 item 9)"
          fi
        fi
      fi
    fi
  fi

  # --- AGENTS.md: entry pointer for a harness whose cwd is work/
  if [ -f "$WORK/AGENTS.md" ]; then
    ok work-pointer "work/AGENTS.md present"
  else
    fail work-pointer "work/AGENTS.md missing" "create it from the ONBOARDING Step 3c template"
  fi

  # --- MEMORY.md: template sections
  if [ ! -f "$WORK/MEMORY.md" ]; then
    fail memory "work/MEMORY.md missing" "create it from the ONBOARDING Step 3b template (never overwrite an existing one)"
  else
    MISSING_S=""
    for s in 'Review Style' 'Focus Areas' 'Ignore List' 'Custom Rules' 'Observed Insights' 'Feedback Log'; do
      grep -q "^## $s" "$WORK/MEMORY.md" || MISSING_S="$MISSING_S '## $s'"
    done
    if [ -z "$MISSING_S" ]; then
      ok memory "all template sections present"
    else
      fail memory "section(s) missing:$MISSING_S" \
        "re-add the missing section header(s) from the ONBOARDING Step 3b template — keep all existing content"
    fi
  fi

  # --- REVIEWS.md: header + row format (docs/review-mechanics.md → Review tracking state)
  if [ ! -f "$WORK/REVIEWS.md" ]; then
    fail reviews "work/REVIEWS.md missing" "create the header from the ONBOARDING Step 3b template, then reconstruct rows per Step 5"
  else
    if grep -q '^| PR | Commit | Timestamp | Verdict | Status |$' "$WORK/REVIEWS.md"; then
      ok reviews-header "tracking table header matches"
    else
      fail reviews-header "tracking table header missing/altered" \
        "restore '| PR | Commit | Timestamp | Verdict | Status |' (+ separator) from the ONBOARDING Step 3b template — keep the data rows"
    fi
    BAD_ROWS=""
    while IFS= read -r row; do
      [ -z "$row" ] && continue
      case "$row" in '| PR |'*) continue ;; esac
      printf '%s' "$row" | grep -Eq '^\|[[:space:]]*[0-9]+[[:space:]]*\|[[:space:]]*[0-9a-f]{40}[[:space:]]*\|[[:space:]]*[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z[[:space:]]*\|[^|]+\|[[:space:]]*(done|awaiting_label|in_progress)[[:space:]]*\|$' \
        || BAD_ROWS="$BAD_ROWS $row"
    done <<EOF
$(grep '^|' "$WORK/REVIEWS.md" | grep -v '^|[ :-]*|')
EOF
    if [ -z "$BAD_ROWS" ]; then
      ok reviews-rows "all rows match the tracking format"
    else
      fail reviews-rows "malformed row(s):$BAD_ROWS" \
        "rewrite each as '| <number> | <full 40-hex sha> | <YYYY-MM-DDTHH:MM:SSZ> | <verdict> | done|awaiting_label|in_progress |' (docs/review-mechanics.md → Review tracking state)"
    fi
  fi

  # --- LESSONS.md
  if grep -q '^# Operational Lessons' "$WORK/LESSONS.md" 2>/dev/null; then
    ok lessons "work/LESSONS.md present"
  else
    fail lessons "work/LESSONS.md missing or lacking its '# Operational Lessons' header" \
      "create/fix it from the ONBOARDING Step 3b template (never overwrite existing entries)"
  fi

  # --- work/VERSION vs the checked-out definition
  DEFV="$(head -1 "$HOME_DIR/VERSION" 2>/dev/null)"
  WV="$(head -1 "$WORK/VERSION" 2>/dev/null)"
  if [ -z "$WV" ]; then
    fail work-version "work/VERSION missing" 'head -1 "$HOME/VERSION" > "$HOME/work/VERSION" (ONBOARDING Step 7)'
  elif [ "$WV" = "$DEFV" ]; then
    ok work-version "adopted version matches the checkout ($WV)"
  else
    fail work-version "adopted '$WV' ≠ checked-out '${DEFV:-<no VERSION>}'" \
      "run the version check & migration (docs/persistence.md → Definition version & upgrade)"
  fi

  # --- reviews/ directory + naming
  if [ ! -d "$WORK/reviews" ]; then
    fail reviews-dir "work/reviews/ missing" "mkdir -p \"\$HOME/work/reviews\" (ONBOARDING Step 3b)"
  else
    ok reviews-dir "work/reviews/ present"
    STRAY=""
    for f in "$WORK/reviews"/* "$WORK/reviews"/.[!.]*; do
      [ -e "$f" ] || continue
      b="$(basename "$f")"
      [ "$b" = ".gitkeep" ] && continue
      # pr-artifacts/ holds the stored review guide pages (docs/artifact.md)
      [ "$b" = "pr-artifacts" ] && [ -d "$f" ] && continue
      printf '%s' "$b" | grep -Eq '^pr-[0-9]+\.md$' || STRAY="$STRAY $b"
    done
    [ -n "$STRAY" ] && warn reviews-naming "entries not matching pr-<number>.md:$STRAY — verify they are intentional"
  fi

  # --- logs/ naming (created lazily by the first logged event)
  if [ -d "$WORK/logs" ]; then
    STRAY_L=""
    for f in "$WORK/logs"/*; do
      [ -e "$f" ] || continue
      b="$(basename "$f")"
      printf '%s' "$b" | grep -Eq '^events-[0-9]{4}-[0-9]{2}-[0-9]{2}\.jsonl$' || STRAY_L="$STRAY_L $b"
    done
    [ -n "$STRAY_L" ] && warn logs-naming "entries not matching events-YYYY-MM-DD.jsonl:$STRAY_L — verify they are intentional"
  fi

  # --- unexpected top-level entries (known = templates + runtime bookkeeping;
  #     .gitignore may arrive via restore from the work backup repo)
  KNOWN="AGENTS.md CONFIG.md MEMORY.md REVIEWS.md LESSONS.md DEVELOPERS.md SHEPHERD.md MENTIONS.md PROFILE.md PROFILE.json PROFILE-NOTES.md diagrams VERSION AUDIT.log BRIEF.log HEARTBEAT.log SHEPHERD.log REVIEW-LEDGER.jsonl REVIEW-USAGE.jsonl PR-EVENTS.jsonl ESCAPES.jsonl ESCAPES.jsonl.lock logs reviews memory benchmark audit survey health .cache .gitignore .stall-alert-day .stall-alert.lock .review-anomaly-seen .review-anomaly.lock MONITOR.json MONITOR.json.lock MONITOR.json.break.lock GITHUB.json .housekeeping-since .mention-scan-since .holds.lock .gate-error-review .gate-error-shepherd .gate-error-survey .gate-error-brief"
  UNKNOWN=""
  for e in "$WORK"/* "$WORK"/.[!.]*; do
    [ -e "$e" ] || continue
    b="$(basename "$e")"
    case " $KNOWN " in *" $b "*) ;; *) UNKNOWN="$UNKNOWN $b" ;; esac
  done
  if [ -z "$UNKNOWN" ]; then
    ok work-layout "no unexpected top-level entries in work/"
  else
    warn work-layout "unexpected top-level entries:$UNKNOWN — not part of the standard layout; verify they are intentional"
  fi
fi

# ---------------------------------------------------------------------- live
# Read-only "does it actually work" pass: every external surface a run depends
# on is reached once, with the same references the runtime resolves.
if [ "$LIVE" = 1 ]; then
  if [ ! -f "$CONFIG" ]; then
    fail live-config "no work/CONFIG.md to verify against" "run ONBOARDING Step 4, then re-run with --live"
  elif ! command -v gh >/dev/null 2>&1; then
    fail live-gh "the gh CLI is not installed" "install it (README → runtime requirements), then re-run with --live"
  else
    ghq() { gh api --hostname "$1" "$2" --jq "$3" 2>/dev/null; }   # read-only

    TARGET_REF="$(cfg github_repo)"
    T_HOST="$(refhost "$TARGET_REF")"; T_REPO="$(refslug "$TARGET_REF")"

    if [ -z "$T_REPO" ]; then
      fail live-target "target repo unresolved — every run would stop at pre-flight" \
        "apply the config-github_repo fix above, then re-run with --live"
    else
      WHOAMI="$(gh_login "$T_HOST")"   # GraphQL viewer, else REST user — an App token cannot read GET /user
      BOT="$(cfg bot_login)"
      if [ -z "$WHOAMI" ]; then
        fail live-auth "no authenticated gh session on $T_HOST" "gh auth login --hostname $T_HOST (operator-only)"
      else
        ok live-auth "authenticated on $T_HOST as '$WHOAMI'"
        if [ -z "$BOT" ]; then
          : # required key — the config-bot_login check above already FAILed
        elif [ "$BOT" = "$WHOAMI" ]; then
          ok live-identity "acting as '$BOT'"
        elif [ "$(login_kind "$WHOAMI")" = app ]; then
          # an App token posts as the App; bot_login is the account people use (docs/github-access.md)
          ok live-identity "a GitHub App token posts as '$WHOAMI'; people use bot_login '$BOT'"
        else
          fail live-identity "the $T_HOST token belongs to '$WHOAMI' but bot_login is '$BOT' — reviews would be posted as '$WHOAMI'" \
            "authenticate as '$BOT' (operator-only) or correct the '- bot_login:' key"
        fi
      fi

      if [ "$(ghq "$T_HOST" "repos/$T_REPO" .full_name)" = "$T_REPO" ]; then
        ok live-target "target repo readable on $T_HOST"
        if [ "$(login_kind "$WHOAMI")" = app ]; then
          ok live-target-write "a GitHub App token shows no repository permissions here — scripts/github-access.sh probes them"
        else
          [ "$(ghq "$T_HOST" "repos/$T_REPO" .permissions.push)" = "true" ] \
            || warn live-target-write "no push permission — label writes will fail; reviews still post"
        fi
      else
        fail live-target "target repo not readable on $T_HOST" \
          "grant the account access to the repo, or correct the '- github_repo:' reference"
      fi

      RRL="$(cfg rereview_label)"; RRL="${RRL:-code-guardian:rereview}"
      URG="$(cfg urgent_label)"
      LABELS="$(gh api --hostname "$T_HOST" "repos/$T_REPO/labels?per_page=100" --paginate --jq '.[].name' 2>/dev/null)"
      has_label() { printf '%s\n' "$LABELS" | grep -Fxq "$1"; }
      if has_label "$RRL"; then
        ok live-rereview-label "'$RRL' exists on the target repo"
      else
        fail live-rereview-label "the re-review label '$RRL' does not exist — no one could request a re-review" \
          "create it on the target repo: gh label create \"$RRL\" --repo <target> --description \"Request a code-guardian re-review\" --color FBCA04"
      fi
      if [ -n "$URG" ] && ! has_label "$URG"; then
        warn live-urgent-label "the configured urgent label '$URG' does not exist — urgent handling can never trigger (create it, or drop the key)"
      fi
      DRL="$(cfg rereview_delta_label)"; GL="$(cfg guide_label)"
      if [ -n "$DRL" ] && ! has_label "$DRL"; then
        warn live-delta-label "the configured delta re-review label '$DRL' does not exist — no one can request a delta re-review with it (create it, or drop the key)"
      fi
      if [ -n "$GL" ] && ! has_label "$GL"; then
        warn live-guide-label "the configured guide label '$GL' does not exist — no one can ask for a review guide with it (create it, or drop the key)"
      fi

      # skill sources: every configured skill must exist where it installs from
      SK_ROWS="$(cfg_table 'Review skills' | grep -v '^|[ :-]*|' | tail -n +2)"
      SK_BAD=""; SK_OK=0
      while IFS= read -r row; do
        [ -z "$row" ] && continue
        s="$(trim "$(printf '%s' "$row" | cut -d'|' -f2)" | tr -d '`')"
        src="$(trim "$(printf '%s' "$row" | cut -d'|' -f3)" | tr -d '`')"
        [ -z "$s" ] && continue
        [ "$src" = "harness" ] && continue      # provided by the harness, not fetchable
        got="$(ghq "$(refhost "$src")" "repos/$(refslug "$src")/contents/.agents/skills/$s" \
                   'if type == "array" then (.[0].name // empty) else (.name // empty) end')"
        if [ -n "$got" ]; then SK_OK=$((SK_OK+1)); else SK_BAD="$SK_BAD $s@$src"; fi
      done <<EOF
$SK_ROWS
EOF
      if [ -n "$SK_BAD" ]; then
        fail live-skills "skill path(s) not found:$SK_BAD" \
          "each source must hold .agents/skills/<skill> — correct the row's skill/source, or drop the row (docs/skills.md)"
      else
        ok live-skills "$SK_OK repo-sourced skill(s) resolve at their source"
      fi
    fi

    DEF_REF2="$(cfg definition_repo)"
    if [ -n "$DEF_REF2" ]; then
      DB="$(cfg definition_branch)"; DB="${DB:-main}"
      GOT_B="$(ghq "$(refhost "$DEF_REF2")" "repos/$(refslug "$DEF_REF2")/branches/$DB" .name)"
      if [ "$GOT_B" = "$DB" ]; then
        ok live-definition "definition repo reachable, branch '$DB' exists"
      else
        fail live-definition "cannot read branch '$DB' of the definition repo" \
          "check the account's access and the '- definition_repo:' / '- definition_branch:' values (docs/persistence.md → Tracked branch)"
      fi
    fi

    WORK_REF="$(cfg work_repo)"
    if [ -n "$WORK_REF" ]; then
      W_HOST="$(refhost "$WORK_REF")"; W_SLUG="$(refslug "$WORK_REF")"
      if [ "$(ghq "$W_HOST" "repos/$W_SLUG" .full_name)" != "$W_SLUG" ]; then
        fail live-work-repo "the work backup repo is not readable — every run's state backup would fail" \
          "create/grant access to the repo, or drop the '- work_repo:' key for local-only persistence (docs/persistence.md)"
      elif [ "$(login_kind "${WHOAMI:-}")" = app ]; then
        ok live-work-repo "work backup repo readable — a GitHub App token's push is probed by scripts/github-access.sh"
      elif [ "$(ghq "$W_HOST" "repos/$W_SLUG" .permissions.push)" != "true" ]; then
        fail live-work-repo "no push permission on the work backup repo" \
          "grant write access to the account, or drop the '- work_repo:' key (docs/persistence.md)"
      else
        ok live-work-repo "work backup repo writable"
      fi
    else
      ok live-work-repo "local-only persistence (no work_repo)"
    fi

    # end-to-end proof: the entry command of every scheduled run, read-only
    PF="$(WORK_DIR="$WORK" bash "$SCRIPT_DIR/preflight.sh" review 2>/dev/null)"
    PF_ERR="$(printf '%s' "$PF" | jq -r '.error // empty' 2>/dev/null)"
    if ! printf '%s' "$PF" | jq -e 'has("nothing_to_do")' >/dev/null 2>&1; then
      fail live-preflight "preflight.sh review produced no valid worklist JSON" \
        "run 'bash \"\$HOME/scripts/preflight.sh\" review' and fix what it reports (docs/worklist.md → The pre-flight contract)"
    elif [ -n "$PF_ERR" ]; then
      fail live-preflight "preflight.sh review reported: $PF_ERR" \
        "resolve the reported cause, then re-run with --live"
    else
      ok live-preflight "preflight.sh review returns a valid worklist ($(printf '%s' "$PF" | jq -r '.reviews_due // [] | length') review(s) due)"
    fi
  fi
fi

# ------------------------------------------------------------------- summary
[ "$LIVE" = 1 ] && SCOPE="structure+live" || SCOPE="structure"
if [ "$FAILS" -eq 0 ]; then
  printf 'PASS (%s) — %d checks passed, %d warning(s)\n' "$SCOPE" "$CHECKS" "$WARNS"
  logev info onboarding_verify "PASS $SCOPE ($CHECKS checks, $WARNS warnings)"
  exit 0
else
  printf 'RESULT (%s): %d of %d checks FAILED — apply each fix above (file templates: ONBOARDING.md Steps 3b/4; key semantics: docs/config.md), then re-run this script until it prints PASS.\n' "$SCOPE" "$FAILS" "$CHECKS"
  logev error onboarding_verify "FAILED $SCOPE ($FAILS of $CHECKS checks) — agent must repair and re-run"
  exit 1
fi
