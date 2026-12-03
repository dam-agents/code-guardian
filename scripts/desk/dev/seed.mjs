#!/usr/bin/env node
// Development only: writes a made-up work/ for the Desk (docs/desk.md → Development), so the page can be
// tuned on realistic amounts of data: about 26 pull requests, 60 reviews, 14 days of runs, health, the
// published pages. Dates are relative to now. Nothing here is real: the repository "acme/tasklane",
// its pull requests and people are invented.
//   node scripts/desk/dev/seed.mjs /tmp/cg-desk-work
//   WORK_DIR=/tmp/cg-desk-work node scripts/desk/dev/harness.mjs 5700 5699   → http://localhost:5700/
import { mkdirSync, rmSync, writeFileSync, appendFileSync } from 'node:fs';
import { join } from 'node:path';

const W = process.argv[2];
if (!W) { console.error('usage: seed.mjs <work dir>'); process.exit(2); }
rmSync(W, { recursive: true, force: true });
for (const d of ['reviews/pr-artifacts', 'logs', 'health', 'audit/weeks', 'survey', 'benchmark', 'desk', 'memory/archive']) mkdirSync(join(W, d), { recursive: true });
// a private target repository: the Settings show their warning at a public page (docs/artifact.md → Visibility)
writeFileSync(join(W, 'desk', 'repo.json'), JSON.stringify({ at: new Date().toISOString(), repo: 'acme/widgets', visibility: 'private' }));

let seed = 11;
const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
const pick = (a) => a[Math.floor(rnd() * a.length)];
const NOW = Date.now(), MIN = 60e3, H = 60 * MIN, DAY = 24 * H;
const iso = (t) => new Date(t).toISOString().replace(/\.\d+Z$/, 'Z');
const hex = (n) => Array.from({ length: n }, () => '0123456789abcdef'[Math.floor(rnd() * 16)]).join('');
const put = (f, t) => writeFileSync(join(W, f), t);
const add = (f, t) => appendFileSync(join(W, f), t);

put('VERSION', '15.1.0\n');
put('CONFIG.md', `# Code Guardian configuration

- github_repo: acme/tasklane
- bot_display_name: Code Guardian
- definition_branch: main
- rereview_trigger: label
- rereview_label: code-guardian:rereview
- guide_label: code-guardian:guide
- approve_after_rounds: 3
- active_hours: 07-19
- active_days: 1-5
- review_interval_active: 5
- review_interval_quiet: 60
- log_level: info
- audit_trend: dam
- survey_report: restricted
- survey_report_viewers: dana@example.com, desk
- benchmark_report: off
- health_dashboard: private
- agent_manifest: public
- review_guide: public
- shepherd_enabled: true
- slack_notifications: enabled

## Benchmark model prices

| model substring | input | output | cache_read | cache_write |
|---|---|---|---|---|
| claude-opus-5-5 | 5 | 25 | 0.5 | 6.25 |
| claude-sonnet-5-5 | 3 | 15 | 0.3 | 3.75 |
`);


// ------------------------------------------------ pull requests
const TITLES = ['Add due dates to tasks', 'Fix board drag on Safari', 'Invite members by link', 'Paginate the project list', 'Rename a project keeps its tasks',
  'Store files in object storage', 'Archive finished projects', 'Billing: show the plan in settings', 'Speed up the inbox query', 'Two-factor sign-in',
  'Export a board as CSV', 'Comment mentions notify people', 'Drop the legacy avatar column', 'Dark mode for the board', 'Retry failed webhooks',
  'Search tasks by label', 'Limit uploads to 25 MB', 'Members page shows pending invites', 'Recurring tasks', 'Audit log for admin actions',
  'Fix timezone of due dates', 'Bulk move tasks', 'Rate limit the public API', 'Keyboard shortcuts on the board', 'Remove unused feature flags', 'Upgrade the date library'];
const FILES = ['api/projects/handlers.ts', 'api/tasks/service.ts', 'web/board/Board.tsx', 'api/auth/session.ts', 'api/files/upload.ts', 'web/settings/Billing.tsx',
  'db/migrations/0042_drop_avatar.sql', 'api/inbox/query.ts', 'web/members/Invites.tsx', 'api/webhooks/retry.ts', 'api/search/labels.ts', 'lib/dates.ts'];
const FIND = [
  ['critical', 'token compared with == instead of a constant-time check', 'compare tokens with a constant-time equality helper'],
  ['critical', 'handler does not check the member role before it deletes a project', 'call requireRole(member, "admin") before the delete'],
  ['warning', 'list endpoint has no page size limit', 'cap the page size at 100 and validate the query parameter'],
  ['warning', 'due date is stored in local time', 'convert the date to UTC before the insert'],
  ['warning', 'retry loop has no backoff', 'add an exponential backoff with a cap of 5 tries'],
  ['warning', 'upload size is checked after the file is read into memory', 'check Content-Length before the body is read'],
  ['warning', 'migration drops a column that the old release still reads', 'split the change: stop the reads first, drop the column in the next deploy'],
  ['suggestion', 'the new query is not covered by a test', null],
  ['suggestion', 'the error message does not tell the user what to do', null],
  ['suggestion', 'duplicate date formatting helper', null],
];
const PEOPLE = ['jnovak', 'pkral', 'eva-s', 'mdvorak', 'tomas-b'];
const prs = TITLES.map((title, k) => ({ n: 1180 + k * 3 + Math.floor(rnd() * 3), title, author: pick(PEOPLE), open: k >= 10, opened: NOW - (25 - k) * 0.55 * DAY - rnd() * 6 * H }));
const reviewsRows = [], ledger = [], prEvents = [], shepherd = [], guides = [];
let rcount = 0;
for (const pr of prs) {
  const roundsN = pr.open ? 1 + Math.floor(rnd() * 3) : 1 + Math.floor(rnd() * 3);
  let t = pr.opened + (8 + rnd() * 50) * MIN;
  prEvents.push({ pr: pr.n, kind: 'first_review', ts: iso(t), latency_hours: +((t - pr.opened) / H).toFixed(2), eligible_since: iso(pr.opened) });
  const open = [];
  const pool = FIND.slice().sort(() => rnd() - 0.5).slice(0, Math.floor(rnd() * 4));
  const fileOf = new Map(pool.map((f) => [f, pick(FILES)]));
  let history = `# PR #${pr.n}: ${pr.title}\n`;
  const sections = [];
  let verdict = 'COMMENT', sha = hex(40);
  for (let r = 0; r < roundsN; r++) {
    if (t > NOW - 20 * MIN) break;
    const last = r === roundsN - 1;
    const fs = [];
    for (const f of pool) {
      const was = open.includes(f);
      const fixed = r > 0 && (last ? rnd() < 0.75 : rnd() < 0.4);
      if (r === 0) { fs.push({ status: 'new', f }); open.push(f); }
      else if (was && fixed) { fs.push({ status: 'fixed', f }); open.splice(open.indexOf(f), 1); }
      else if (was) fs.push({ status: 'still', f });
    }
    if (r > 0 && rnd() < 0.25) { const f = pick(FIND.filter((x) => !pool.includes(x))); pool.push(f); fileOf.set(f, pick(FILES)); open.push(f); fs.push({ status: 'new', f, late: rnd() < 0.5 }); }
    const blocking = open.filter((f) => f[0] !== 'suggestion').length;
    verdict = blocking ? 'REQUEST_CHANGES' : open.length ? 'COMMENT' : 'APPROVE';
    if (r + 1 >= 3 && !blocking) verdict = 'APPROVE';
    sha = hex(40);
    const fj = fs.map(({ status, f, late }) => ({ status, severity: f[0], file: fileOf.get(f), line: 10 + Math.floor(rnd() * 200), inline: status !== 'fixed', summary: f[1], fix: status === 'fixed' || f[0] === 'suggestion' ? null : f[2], ...(late ? { late: true } : {}) }));
    const triage = { class: blocking || rnd() < 0.4 ? 'needs-human' : 'quick-check', why: blocking ? 'whether the new token check fits the auth design' : 'small change with tests', verified: 'the diff, the tests it adds, and the callers of the changed code', minutes: 5 + Math.floor(rnd() * 25) };
    const body = `## PR #${pr.n}: ${pr.title}\n**Author:** ${pr.author} | **Branch:** feature → main | **Changes:** +120 −30 (4 files)\n\n### Summary\n\nThe change ${pr.title.toLowerCase()}. ${blocking ? `${blocking} finding${blocking === 1 ? '' : 's'} must be fixed before merge.` : 'No blocking finding is open.'}\n\n`
      + (r ? `### Changes since last review\n\n- ${fs.filter((x) => x.status === 'fixed').length} fixed, ${fs.filter((x) => x.status === 'still').length} still open\n\n` : '')
      + `### Findings\n\n${fs.length ? fs.map(({ status, f }) => `- ${status === 'fixed' ? '✅ Fixed' : f[0] === 'critical' ? '🔴' : f[0] === 'warning' ? '🟡' : '🟢'} **${f[1]}** — \`${fileOf.get(f)}\`${f[2] && status !== 'fixed' ? `\n  Fix: ${f[2]}.` : ''}`).join('\n') : 'No findings.'}\n\n### Verdict\n\n${verdict}\n\n### For the human reviewer\n\nLook at the error paths in \`${pick(FILES)}\`.\n\n`
      + `<!-- findings-json: ${JSON.stringify(fj)} -->\n<!-- review-meta: ${JSON.stringify({ diff_digest: hex(12), checks: fj.slice(0, 2).map((x) => ({ for: x.summary, run: `git grep -n ${x.file.split('/').pop()}`, clean: 'no hits' })), deferred: [], triage })} -->\n<!-- code-guardian headRefOid=${sha} -->`;
    sections.push(`## Review at ${sha.slice(0, 7)} — ${iso(t)} — ${verdict}\n\n${body}\n\n---\n`);
    ledger.push({ src: 'ledger', pr: pr.n, ts: iso(t), sha: sha.slice(0, 7), kind: r ? 're-review' : 'first', verdict, size: { files: 2 + Math.floor(rnd() * 12), additions: 20 + Math.floor(rnd() * 400), deletions: Math.floor(rnd() * 120) }, def: '15.1.0',
      bullets: { fixed: fs.filter((x) => x.status === 'fixed').length, still: fs.filter((x) => x.status === 'still').length }, suppressed: { overrides: 0, context: 0, decisions: 0, total: 0 },
      ste: { sentences: 9, avg_sentence_words: 12.4, sentences_over_20: 0, v: 2 }, findings: fj.map(({ status, severity, file, line, summary, late }) => ({ status, severity, file, line, summary, ...(late ? { late } : {}) })) });
    pr.last = { t, verdict, sha, triage }; rcount++; pr.fs = [...fileOf].map(([f, file]) => ({ summary: f[1], file }));
    t += (3 + rnd() * 20) * H;
  }
  if (rnd() < 0.55) { const s = pr.last.sha.slice(0, 7); guides.push(pr); history += `<!-- artifact-guide: dam-${hex(8)} ${s} https://dam.example.com/a/${hex(10)} -->\n`;
    put(`reviews/pr-artifacts/pr-${pr.n}.guide.html`, `<!doctype html><html><head><meta charset="utf-8"><title>Guide #${pr.n}</title><style>body{font:15px/1.5 system-ui;margin:32px;max-width:760px;color:#222}h1{font-size:22px}.c{padding:12px 16px;border-left:4px solid #4a47b8;background:#f3f2fd;border-radius:6px;margin:12px 0}</style></head><body><h1>Review guide — #${pr.n} ${pr.title}</h1><p>Where to start and what matters in this change.</p><div class="c"><b>1. The entry point</b><br>Start in <code>${pick(FILES)}</code>: it decides who may do the action.</div><div class="c"><b>2. The data</b><br>The new column and its migration.</div><div class="c"><b>3. The tests</b><br>What they prove, and the path they miss.</div></body></html>`); }
  history += `\n## PR-local overrides\n\n${rnd() < 0.15 ? `- [2026-11-10 from user] Ignore: ${pool[0] ? `\`${fileOf.get(pool[0])}:12\`` : 'nothing'} — confirmed intentional\n` : ''}\n` + sections.join('\n');
  if (pr.open) put(`reviews/pr-${pr.n}.md`, history);
  if (pr.open) reviewsRows.push(`| ${pr.n} | ${pr.last.sha} | ${iso(pr.last.t)} | ${pr.last.verdict} | ${pr.n % 7 === 0 ? 'awaiting_label' : 'done'} |`);
  if (pr.open && pr.last.verdict !== 'APPROVE') {
    const nudges = Math.floor(rnd() * 3);
    shepherd.push(`| ${pr.n} | ${iso(pr.opened)} | ${pick(PEOPLE)},${pick(PEOPLE)} | ${pick(['awaiting_review', 'awaiting_review', 'approved', 'changes_requested'])} | ${nudges} | ${nudges ? iso(NOW - rnd() * DAY) : '-'} | ${nudges ? 'reminder' : '-'} | open |`);
    for (let k = 0; k < nudges; k++) prEvents.push({ pr: pr.n, kind: "nudged", ts: iso(NOW - rnd() * Math.min(2 * DAY, NOW - pr.opened - H)), level: "reminder" });
  }
}
// One PR the agent reviews right now.
const busy = prs.at(-1);
reviewsRows.push(`| ${busy.n + 40} | ${hex(40)} | ${iso(NOW - 6 * MIN)} | - | in_progress |`);
put(`reviews/pr-${busy.n + 40}.md`, `# PR #${busy.n + 40}: Show task count on the project card\n\n## PR-local overrides\n\n`);
{ const u = prs.filter((x) => x.open).at(-3); if (u) add(`reviews/pr-${u.n}.md`, `\n<!-- urgent-announced: ${iso(NOW - 3 * H)} -->\n`); }
put('REVIEWS.md', `| PR | Commit | Timestamp | Verdict | Status |\n| --- | --- | --- | --- | --- |\n${reviewsRows.join('\n')}\n`);
put('REVIEW-LEDGER.jsonl', ledger.map((r) => JSON.stringify(r)).join('\n') + '\n');
put('PR-EVENTS.jsonl', prEvents.sort((a, b) => a.ts.localeCompare(b.ts)).map((r) => JSON.stringify(r)).join('\n') + '\n');
put('SHEPHERD.md', `| PR | eligible_since | reviewers | review_state | nudges | last_nudge_at | level | status |\n| --- | --- | --- | --- | --- | --- | --- | --- |\n${shepherd.join('\n')}\n`);

// ------------------------------------------------ the event log: 14 days of runs
const ev = (t, run, job, level, event, msg) => add(`logs/events-${iso(t).slice(0, 10)}.jsonl`, JSON.stringify({ ts: iso(t), run, job, level, event, msg }) + '\n');
const tok = (t, run, job, k) => ev(t, run, job, 'info', 'tokens', `input=${Math.round(k * 40000)} output=${Math.round(k * 6000)} cache_read=${Math.round(k * 900000)} cache_creation=${Math.round(k * 30000)} msgs=${Math.round(k * 40)} model=claude-opus-5-5 subagents=${Math.round(k * 3)} secs=${Math.round(k * 400)}`);
let hb = '';
const SKILLS = ['code-guardian-checks', 'issue-fit', 'security-review', 'typescript-react'];
for (const r of ledger) {
  const t = Date.parse(r.ts) - (6 + rnd() * 10) * MIN; if (t < NOW - 14 * DAY) continue;
  const stamp = iso(t).replace(/[-:]/g, '').replace(/Z$/, 'Z'), gate = `review-${stamp}-${1000 + Math.floor(rnd() * 9000)}`, sess = `sess-${hex(12)}`;
  ev(t, gate, 'review', 'info', 'preflight', 'PR #999: MERGED — prune due');
  ev(t + 2e3, gate, 'review', 'info', 'precheck', `review gate: 1 PR to review (#${r.pr})`);
  ev(t + 20e3, sess, 'review', 'info', 'review_step', `PR #${r.pr} ${r.sha} locked`);
  ev(t + 60e3, sess, 'review', 'info', 'review_step', `PR #${r.pr} ${r.sha} cloned`);
  const fan = t + (2 + rnd() * 2) * MIN, posted = Date.parse(r.ts), room = Math.max(4 * MIN, posted - fan - 2 * MIN);
  ev(fan, sess, 'review', 'info', 'review_step', `PR #${r.pr} ${r.sha} fanned out (n=${SKILLS.length})`);
  if (rnd() < 0.08) ev(t + 5 * MIN, sess, 'review', 'warn', 'tool_failure', 'gh api returned 502 once; retried');
  const ends = SKILLS.map((s, k) => fan + room * (0.35 + 0.6 * ((k * 0.27 + rnd() * 0.5) % 1)));
  const verified = Math.max(...ends) + 20e3, composed = verified + Math.min(90e3, (posted - verified) * 0.7);
  ev(verified, sess, 'review', 'info', 'skill_timing', `PR #${r.pr} ${SKILLS.map((s, k) => `${s}.txt=${Math.floor(ends[k] / 1000)}`).join(' ')}`);
  ev(verified, sess, 'review', 'info', 'review_step', `PR #${r.pr} ${r.sha} verified`);
  ev(composed, sess, 'review', 'info', 'review_step', `PR #${r.pr} ${r.sha} composed`);
  ev(posted, sess, 'review', 'info', 'review_step', `PR #${r.pr} ${r.sha} posted ${r.verdict}`);
  ev(Date.parse(r.ts) + 20e3, sess, 'review', 'info', 'review_step', `PR #${r.pr} ${r.sha} done`);
  tok(Date.parse(r.ts) + 30e3, sess, 'review', 0.6 + rnd());
  hb += `${iso(t)} review nothing_to_do=false prs=${r.pr}\n`;
}
for (let d = 13; d >= 0; d--) {
  for (let q = 0; q < 96; q++) { const t = NOW - d * DAY - q * 15 * MIN; if (t > NOW) continue;
    hb += `${iso(t)} monitor nothing_to_do=${rnd() < 0.93}\n`; hb += `${iso(t + 5 * MIN)} review nothing_to_do=true\n`; }
  for (let k = 0; k < 4; k++) { const t = NOW - d * DAY - k * 6 * H - 2 * H; if (t > NOW) continue; const run = `sess-${hex(12)}`;
    ev(t, run, 'monitor', 'info', 'health', 'tick: services ok');
    if (d === 2 && k === 1) { ev(t + 30e3, run, 'monitor', 'error', 'api_failure', 'model provider answered 529 three times'); ev(t + 40e3, run, 'monitor', 'warn', 'monitor_direct', 'alert model_down sent to the owner'); }
    tok(t + 60e3, run, 'monitor', 0.05); }
  if (d % 7 === 3) { const t = NOW - d * DAY - 5 * H, run = `sess-${hex(12)}`; ev(t, run, 'audit', 'info', 'heartbeat', 'audit start'); ev(t + 30 * MIN, run, 'audit', 'warn', 'audit', 'check 23 warn: fan-out took 41 min'); ev(t + 40 * MIN, run, 'audit', 'info', 'audit', 'weekly report posted to Slack'); tok(t + 41 * MIN, run, 'audit', 2.4); }
  if (d < 12 && d % 1 === 0 && new Date(NOW - d * DAY).getUTCDay() % 6 !== 0) { const t = NOW - d * DAY - 9 * H, run = `sess-${hex(12)}`; ev(t, run, 'shepherd', 'info', 'heartbeat', 'shepherd sweep: 6 open PRs, 2 nudges due'); ev(t + 3 * MIN, run, 'shepherd', 'info', 'nudge', 'nudged 2 reviewers on Slack'); tok(t + 4 * MIN, run, 'shepherd', 0.2); }
}
{ const t = NOW - 3 * DAY - 4 * H, run = `sess-${hex(12)}`; ev(t, run, 'survey', 'info', 'heartbeat', 'survey: area api/auth'); ev(t + 25 * MIN, run, 'survey', 'info', 'survey', 'pass 3: 1 🔴 · 2 🟡 · 4 🟢'); tok(t + 26 * MIN, run, 'survey', 1.8); }
{ const t = NOW - 1 * DAY - 7 * H, run = `sess-${hex(12)}`; ev(t, run, 'review', 'info', 'review_step', `PR #${prs[14].n} ${hex(7)} locked`); ev(t + 4 * MIN, run, 'review', 'error', 'classifier_block', 'the classifier refused a git command; review aborted'); ev(t + 5 * MIN, run, 'review', 'info', 'review_step', `PR #${prs[14].n} ${hex(7)} aborted classifier refusal`); }
// The run that works now.
{ const t = NOW - 6 * MIN, run = `sess-${hex(12)}`, sha = hex(7); ev(t, run, 'session', 'info', 'review_step', `PR #${busy.n + 40} ${sha} locked`); ev(t + 50e3, run, 'session', 'info', 'review_step', `PR #${busy.n + 40} ${sha} cloned`); ev(t + 2 * MIN, run, 'session', 'info', 'review_step', `PR #${busy.n + 40} ${sha} fanned out (n=4)`); ev(t + 3 * MIN, run, 'session', 'info', 'review_step', `PR #${busy.n + 40} skill:${SKILLS[0]} done`); }
// A second review side by side (per-PR sessions run in parallel), now writing its review.
{ const p = prs.find((x) => x.open && x.n !== busy.n), t = NOW - 11 * MIN, run = `sess-${hex(12)}`, sha = hex(7);
  if (p) { ev(t, run, 'review', 'info', 'review_step', `PR #${p.n} ${sha} locked`); ev(t + 40e3, run, 'review', 'info', 'review_step', `PR #${p.n} ${sha} cloned`); ev(t + 2 * MIN, run, 'review', 'info', 'review_step', `PR #${p.n} ${sha} fanned out (n=4)`);
    ev(t + 9 * MIN, run, 'review', 'info', 'skill_timing', `PR #${p.n} ${SKILLS.map((s, k) => `${s}.txt=${Math.floor((t + (4 + k * 1.3) * MIN) / 1000)}`).join(' ')}`); ev(t + 9 * MIN, run, 'review', 'info', 'review_step', `PR #${p.n} ${sha} verified`); } }
put('HEARTBEAT.log', hb.split('\n').sort().join('\n') + '\n');

// ------------------------------------------------ health
let hours = '';
for (let h = 14 * 24; h >= 0; h--) { const t = new Date(NOW - h * H); const bad = h > 50 && h < 54;
  hours += JSON.stringify({ h: iso(t).slice(0, 13), gate: 12, gate_err: bad ? 3 : 0, sessions: Math.floor(rnd() * 4), reviews: Math.floor(rnd() * 3), model_fail: bad ? 4 : 0, gh_fail: 0, gh_warn: rnd() < 0.05 ? 1 : 0, classifier: 0, tool_fail: 0, errors: bad ? 3 : 0, warns: Math.floor(rnd() * 2), top_errors: [], pod_boots: 0, backup_err: 0, direct_sent: bad ? 1 : 0, direct_fail: 0 }) + '\n'; }
put('health/hours.jsonl', hours);
put('health/incidents.jsonl', [
  { id: 'I-7', kind: 'model_down', first: iso(NOW - 53 * H), last_seen: iso(NOW - 51 * H), open: false, end: iso(NOW - 50 * H), detail: 'The model provider answered 529 for 3 hours.' },
  { id: 'I-8', kind: 'classifier_refusal', first: iso(NOW - 31 * H), last_seen: iso(NOW - 31 * H), open: false, end: iso(NOW - 30 * H), detail: 'One review stopped on a refused git command.' },
  { id: 'I-9', kind: 'github_slow', first: iso(NOW - 2 * H), last_seen: iso(NOW - 20 * MIN), open: true, end: null, detail: 'GitHub API answers take 4–9 s.' },
  { id: 'harness:automode-rules', kind: 'harness_drift', first: iso(NOW - 3 * H), last_seen: iso(NOW - 20 * MIN), open: true, end: null, detail: { parts: ['automode-rules'] } },
  { id: 'anomaly:6588:a2eb69a', kind: 'review_anomaly', first: iso(NOW - 40 * H), last_seen: iso(NOW - 40 * H), open: false, end: iso(NOW - 40 * H), detail: { pr: 6588, by_event: { findings: 14, inline: 9 } } },
].map((x) => JSON.stringify(x)).join('\n') + '\n');
put('health/status.json', JSON.stringify({ ts: iso(NOW - 4 * MIN), tokens_adapter: 'claude-code', services: [
  { key: 'platform', name: 'Platform', state: 'ok', note: 'schedules fire on time' }, { key: 'harness', name: 'Harness', state: 'ok', note: 'claude-code' },
  { key: 'model', name: 'Model', state: 'ok', note: 'claude-opus-5-5' }, { key: 'github', name: 'GitHub', state: 'warn', note: 'API slow: 4–9 s' },
  { key: 'classifier', name: 'Classifier', state: 'ok', note: '' }, { key: 'backup', name: 'Backup', state: 'ok', note: 'last push 38 min ago' }, { key: 'slack', name: 'Slack', state: 'ok', note: '' }], sig: hex(8) }));
put('health/state.json', JSON.stringify({ artifact_id: `dam-${hex(8)}`, share_url: `https://dam.example.com/a/${hex(10)}`, published_at: iso(NOW - 15 * MIN), status_sig: hex(8) }));
put('health/dashboard.html', `<!doctype html><html><head><meta charset="utf-8"><style>body{font:14px system-ui;margin:24px}td{padding:4px 12px}.ok{color:#1f7a4d}.warn{color:#9a6200}</style></head><body><h2>Code Guardian — health</h2><table><tr><td>Model</td><td class="ok">ok</td></tr><tr><td>GitHub</td><td class="warn">slow</td></tr><tr><td>Backup</td><td class="ok">ok</td></tr></table></body></html>`);
put('health/schedules.json', JSON.stringify([
  { name: 'code-guardian-review-active', cron: '*/5 * * * *', enabled: true }, { name: 'code-guardian-monitor-15m', cron: '*/15 * * * *', enabled: true },
  { name: 'code-guardian-shepherd-1h-workdays', cron: '0 7-18 * * 1-5', enabled: true }, { name: 'code-guardian-audit-weekly', cron: '0 7 * * 5', enabled: true },
  { name: 'code-guardian-survey-weekly', cron: '30 3 * * 6', enabled: true }, { name: 'code-guardian-brief-daily', cron: '0 6 * * 1-5', enabled: false }]));
put('MONITOR.json', JSON.stringify({ alerts: { 'github_slow:2026': { kind: 'github_slow', first: iso(NOW - 2 * H), claimed: null, sent: iso(NOW - 110 * MIN) } }, direct: [] }));

// ------------------------------------------------ audit, escapes, the other pages
for (let w = 12; w >= 1; w--) { const t = NOW - w * 7 * DAY; const wk = `2026-W${String(48 - w).padStart(2, '0')}`;
  put(`audit/weeks/${iso(t).replace(/:/g, '')}.json`, JSON.stringify({ ts: iso(t), week: wk, since: iso(t - 7 * DAY), source: 'audit', definition_version: `14.${12 - w}.0`,
    stats: { reviews: { total: 18 + Math.floor(rnd() * 14), approve: 6 + Math.floor(rnd() * 6), request_changes: 5 + Math.floor(rnd() * 5) }, findings: { critical: Math.floor(rnd() * 4), warning: 6 + Math.floor(rnd() * 8), acceptance: +(0.6 + rnd() * 0.3).toFixed(2) }, tokens: { cost_usd: +(18 + rnd() * 20).toFixed(2) } },
    checks: { ok: 30 + Math.floor(rnd() * 4), warn: Math.floor(rnd() * 3), fail: w === 5 ? 1 : 0 } })); }
put('AUDIT.log', `${iso(NOW - 4 * DAY)} ok=33 warn=2 red=0 sent=slack\n`);
put('audit/TRENDS.md', `# Trends\n<!-- audit-trend-dam: dam-${hex(8)} -->\n`);
put('audit/report.html', `<!doctype html><html><head><meta charset="utf-8"><style>body{font:14px system-ui;margin:24px}</style></head><body><h2>Weekly trends</h2><p>Reviews per week stay between 18 and 31. Acceptance of findings went up from 61 % to 82 %.</p></body></html>`);
put('survey/LEDGER.md', `| area | path | last_surveyed | passes | findings |\n| --- | --- | --- | --- | --- |\n| auth | api/auth | ${iso(NOW - 3 * DAY)} | 3 | 7 |\n<!-- survey-dam: dam-${hex(8)} -->\n`);
put('survey/report.html', `<!doctype html><html><head><meta charset="utf-8"><style>body{font:14px system-ui;margin:24px}</style></head><body><h2>Security survey — api/auth</h2><p>🔴 1 · 🟡 2 · 🟢 4. The session cookie is not marked Secure on the staging host.</p></body></html>`);
put('benchmark/RESULTS.md', `| ts | model | version | fixture | trigger | f1 | sev | fixed | new | words | sec | out-tok |\n| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |\n| ${iso(NOW - 9 * DAY)} | claude-opus-5-5 | 15.0.0 | core | manual | 0.71 | 0.82 | 0.9 | 0.6 | 410 | 512 | 9100 |\n<!-- benchmark-dam: dam-${hex(8)} -->\n`);
put('manifest.json', JSON.stringify({ name: 'Code Guardian', version: '15.1.0' }));
put('manifest-publish.json', JSON.stringify({ id: `dam-${hex(8)}`, shareUrl: `https://dam.example.com/a/${hex(10)}` }));
// ------------------------------------------------ escapes, learnings, lessons
const withF = prs.filter((p) => p.fs?.length), esc1 = withF.find((p) => !p.open) ?? withF[0], esc2 = withF.filter((p) => !p.open).at(-1) ?? withF[1], disp = withF.find((p) => p.open && p !== esc1) ?? withF.at(-1);
const d1 = iso(NOW - 6 * DAY).slice(0, 10), d2 = iso(NOW - 2 * DAY).slice(0, 10), tag1 = `escape ${d1}, PR #${esc1.n}, seen 1×`, tag2 = `escape ${d2}, PR #${esc2.n}, seen 2×`;
put('ESCAPES.jsonl', [
  { key: 'TimeoutError|query timed out|api/projects/handlers.ts:list', env: 'production', source: 'slack:C0DEMO', pr: esc1.n, confidence: 'confirmed', review: 'weak', class: 'Unbounded list query', rule: 'added', recurrence: false, paths: [esc1.fs[0].file], at: iso(NOW - 6 * DAY), note: 'The project list timed out for a large customer.' },
  { key: 'RangeError|invalid date|lib/dates.ts:toLocal', env: 'staging', source: 'slack:C0DEMO', pr: esc2.n, confidence: 'likely', review: 'missed', class: 'Local time stored as UTC', rule: 'strengthened', recurrence: true, paths: [esc2.fs[0].file], at: iso(NOW - 2 * DAY), note: 'Due dates moved by one day for users in UTC-5.' },
].map((x) => JSON.stringify(x)).join('\n') + '\n');
put('MEMORY.md', `# Memory

## Review Style

- [2026-09-02 from user] Keep the summary to three sentences.
- [2026-09-14 from user] Name the missing test, not only that one is missing → archive/style.md

## Focus Areas

- [2026-08-20 from user] Check the member's role in every \`api/projects/\` handler.
- [2026-10-03 from review] Tasks keep UTC on the server, local time only in the view.

## Ignore List

- [2026-09-30 from user] Skip JSDoc findings on internal helpers.
- [2026-10-11 from user] Skip generated files under \`src/gen/\`.
- [2026-11-18 from PR comments] Stale cache read in \`${disp.fs[0].file}\` is harmless: the cache resets on deploy (PR #${disp.n}) → archive/disputes.md

## Custom Rules

- [2026-10-20 from user] A migration that drops a column needs a two-step deploy note.

## Escaped Defect Classes

- [${tag1}] Unbounded list query: check each new list read for a page size cap → archive/escapes.md
- [${tag2}] Local time stored as UTC: check each date write for its time zone → archive/escapes.md

## Observed Insights

- [2026-11-02 from PR context] Authors answer findings in the PR thread within a day; a nudge before that is noise.
`);
put('memory/api.md', `---
scope: [api/*, lib/http/*]
---
# API

## Custom Rules

- [2026-10-28 from user] Every list endpoint takes \`limit\` and caps it at 100.
- [2026-11-05 from slack: eva-s] Error bodies keep the shape \`{ error, code }\`.
`);
put('LESSONS.md', `# Lessons

## Tools

- [2026-10-14] \`gh pr diff\` over 3000 files fails: read the diff with \`gh api …/files\` page by page → archive/lessons.md
- [2026-10-22] The pod has no \`jq 1.7\`: use \`jq -c 'fromjson? // empty'\`, never \`--seq\`.

## Expected errors

- [2026-11-01] A 502 from the GitHub API once a day is normal: retry once, never report it.
`);
put('memory/archive/escapes.md', `# Escaped defects

## [${tag1}]

Report: https://slack.example.com/archives/C0DEMO/p1 — the project list timed out for a large customer in production.
Key: \`TimeoutError|query timed out|api/projects/handlers.ts:list\`.
Failing code: \`${esc1.fs[0].file}\` reads every row of the list, with no page size.
Mechanism: a customer with 40 000 projects made one query read them all; the request ran past the 30 s gateway limit.
Why the review is weak: round 1 raised it as a suggestion only, and the PR merged over it.

## [${tag2}]

Report: https://slack.example.com/archives/C0DEMO/p2 — due dates moved by one day on staging.
Failing code: \`${esc2.fs[0].file}\` stored the local date as UTC midnight.
Mechanism: for users west of UTC the stored day is the day before.
Why the review missed it: the diff held the write, and no finding named the time zone.
`);
put('memory/archive/disputes.md', `# Disputes

## [2026-11-18 from PR comments]

The author answered on PR #${disp.n}: "The cache is reset on every deploy, and the value is display-only. A stale read for one deploy is fine." A maintainer approved the answer.
`);
put('memory/archive/style.md', `# Style

## [2026-09-14 from user]

"Don't just say a test is missing — tell me which test, for example: the empty list case of \`listTasks\`."
`);
put('memory/archive/lessons.md', `# Lessons

## [2026-10-14]

\`gh pr diff 1203\` failed with "diff too large" (3412 files). \`gh api repos/{o}/{r}/pulls/1203/files?per_page=100&page=N\` worked.
`);
{ const f = `reviews/pr-${disp.n}.md`; if (disp.open) add(f, ''); }
put('desk/artifact.url', 'https://dam.example.com/a/desk-demo\n');
console.log(`${W}: ${prs.length} PRs, ${rcount} reviews, ${guides.length} guides`);
