// The Desk's Settings (docs/desk.md → Settings): the work/CONFIG.md keys the page shows and the
// page's owner changes, with their kinds, limits and defaults as docs/config.md states them. A key
// outside this table is never written from the page.
import { readFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { writeFile, people, EMAIL_RE } from './lib.mjs';

const SW = { type: 'switch', values: ['enabled', 'disabled'] };
// A publish key (docs/artifact.md → Visibility): who opens the page. `dam` is the earlier name of public.
const PUB = { type: 'enum', pub: true, values: ['public', 'restricted', 'private', 'off'] };
export const VISIBILITY = {
  public: 'Anyone who has the link opens the page, with no sign-in. The link cannot be guessed, but it can be passed on.',
  restricted: 'Only the people on the list below open the page, after they sign in with that email address; anyone else who gets the link is refused. Only you make it private or public again, in the DAM app.',
  private: 'Only you, the owner, see the page, in the DAM app. Nobody else opens it until you share it there.',
  off: 'Nothing is published. A page published before turns private.',
};
export const KEYS = {
  review_progress: { ...SW, def: 'disabled' },
  rereview_trigger: { type: 'enum', values: ['label', 'review-request', 'both'], def: 'label', label: 'What asks for a re-review', about: 'The re-review label, a review request to the bot, or both.' },
  rereview_requires_commits: { ...SW, def: 'disabled', label: 'Re-review only after new commits', about: 'A trigger at a commit that was already reviewed is cleared. The guide label is the one exception.' },
  skip_human_reviewed: { ...SW, def: 'disabled', label: 'Skip PRs a person reviewed', about: 'No first review for a PR that a person already reviewed. A re-review trigger still starts one.' },
  approve_after_rounds: { type: 'int_off', min: 1, max: 10, def: 'off', label: 'Approve from round', about: 'From this round on, no open critical finding means Approve; the warnings stay listed.' },
  github_verdict: { ...SW, def: 'enabled', label: 'Verdict on GitHub', about: 'Off: every review is a plain comment, never an approval or a change request. Every approval then comes from a person.' },
  human_review_paths: { type: 'text', re: /^[A-Za-z0-9_*./ ,{}-]{0,300}$/, def: '', label: 'Paths a person must review', about: 'Comma-separated globs, for example migrations/*, src/auth/*. The review\'s triage weighs a match, and such a PR never auto-merges.' },
  review_guide: { ...PUB, def: 'public', label: 'Guide page', about: 'Its link goes into the review on GitHub: everyone who reads the PR gets it.' },
  ci_triage: { ...SW, def: 'disabled' },
  mention_replies: { ...SW, def: 'enabled' },
  mention_authors: { type: 'enum', values: ['collaborators', 'anyone'], def: 'collaborators', label: 'Whose mentions', about: 'Only the repository\'s collaborators, or anyone.' },
  agent_fixes: { ...SW, def: 'disabled' },
  auto_merge: { ...SW, def: 'disabled' },
  auto_merge_max_lines: { type: 'int', min: 1, max: 5000, def: '100', label: 'Largest change that merges', about: 'Added plus deleted lines.' },
  auto_merge_method: { type: 'enum', values: ['squash', 'merge', 'rebase'], def: 'squash', label: 'How it merges' },
  slack_notifications: { ...SW, def: 'disabled' },
  merge_ready_nudge: { ...SW, def: 'disabled', label: 'Say when a PR is ready to land', about: 'One Slack message when an approved, green PR can merge.' },
  shepherd_scope: { type: 'enum', values: ['needs_human', 'all'], def: 'needs_human', label: 'Which PRs get reminders', about: 'Only the PRs that need a human review, or every waiting PR.' },
  daily_brief: { ...SW, def: 'disabled' },
  brief_language: { type: 'text', re: /^[A-Za-z][A-Za-z ]{1,29}$/, def: 'English', label: 'Language of the brief', about: 'A plain name, for example English or Czech.' },
  monitor_slack_direct: { ...SW, def: 'disabled', label: 'Alerts straight to Slack', about: 'The health check sends its alerts itself, with no model in the loop. Needs Slack.' },
  audit_report: { ...SW, def: 'enabled' },
  audit_trend: { ...PUB, def: 'public', label: 'Trend page', about: 'Weekly numbers: reviews, findings, time and cost. The history stays in work/ in every case.' },
  audit_infographic: { ...SW, def: 'disabled', label: 'Infographic', about: 'An image of the week with the Slack report. Needs Slack.' },
  agent_manifest: { ...PUB, def: 'public', card: true, label: 'Interface card', about: 'What Code Guardian does here, for people and other agents. It holds no code and no findings.' },
  survey: { ...SW, def: 'disabled' },
  survey_interval_days: { type: 'int', min: 1, max: 60, def: '7', label: 'Days between passes' },
  survey_report: { ...PUB, def: 'public', label: 'Survey page', about: 'The areas read so far and their passes.' },
  survey_report_findings: { ...SW, def: 'disabled', label: 'Findings on the survey page', about: 'Shows each security finding with its code location, not only the areas. Turn it on only when everyone who can open the page may read them.' },
  benchmark: { ...SW, def: 'disabled' },
  benchmark_report: { ...PUB, def: 'public', label: 'Benchmark page', about: 'Scores per model and version.' },
  health_dashboard: { ...PUB, def: 'off', label: 'Health dashboard', about: 'Runs, failures and alerts by the hour. The history stays in work/ in every case.' },
  stall_alert_threshold: { type: 'int', min: 1, max: 50, def: '4', label: 'Stalled reviews a day before an incident' },
  model_alert_threshold: { type: 'int', min: 1, max: 20, def: '2', label: 'Model failures before an alert' },
  github_alert_threshold: { type: 'int', min: 1, max: 20, def: '2', label: 'GitHub failures before an alert' },
  classifier_alert_threshold: { type: 'int_off', min: 1, max: 200, def: '20', label: 'Refused commands a day before an incident' },
  review_anomaly_factor: { type: 'int_off', min: 1, max: 20, def: '4', label: 'Unusual review: times the median', about: 'A review this many times dearer, slower or larger than usual records an incident.' },
  log_level: { type: 'enum', values: ['info', 'debug'], def: 'info', label: 'Log detail', about: 'Debug also logs each tool call that worked.' },
  // Shown, not changed here: the schedules follow them, and the labels live in GitHub too.
  active_hours: { type: 'fixed', def: '00-23', label: 'Active hours' },
  active_days: { type: 'fixed', def: 'Mon-Sun', label: 'Active days' },
  review_interval_active: { type: 'fixed', def: '5', label: 'Minutes between checks, active' },
  review_interval_quiet: { type: 'fixed', def: '15', label: 'Minutes between checks, quiet' },
  rereview_label: { type: 'fixed', def: '', label: 'Re-review label' },
  rereview_delta_label: { type: 'fixed', def: '', label: 'Delta re-review label' },
  guide_label: { type: 'fixed', def: '', label: 'Review guide label' },
  urgent_label: { type: 'fixed', def: '', label: 'Urgent label' },
  auto_merge_label: { type: 'fixed', def: '', label: 'Auto-merge label' },
  agent_fix_label: { type: 'fixed', def: '', label: 'Fix label' },
};

// Each page's viewer list for `restricted`: comma-separated emails, `desk` = everyone on the Desk's roster.
for (const [k, d] of Object.entries(KEYS)) if (d.pub) KEYS[`${k}_viewers`] = { type: 'viewers', def: '', label: `People who open the ${d.label.toLowerCase()}` };

// What Code Guardian does, grouped by when: a feature has its switch and the settings that open under it.
// `needs` names a switch the feature cannot work without.
export const FEATURES = [
  { id: 'rounds', group: 'pr', title: 'Reviews and rounds', about: 'Which PRs get a review, what asks for another round, and how the verdict reaches GitHub.', switch: null, keys: ['rereview_trigger', 'rereview_requires_commits', 'skip_human_reviewed', 'approve_after_rounds', 'github_verdict', 'human_review_paths'] },
  { id: 'guide', group: 'pr', title: 'Review guide', about: 'For a PR a person must read, a visual page that guides the human reviewer, linked in the review.', switch: 'review_guide', keys: [] },
  { id: 'progress', group: 'pr', title: 'Progress on GitHub', about: 'A check run, or a commit status, on the reviewed commit says where the review stands while it runs.', switch: 'review_progress', keys: [] },
  { id: 'ci', group: 'pr', title: 'CI triage', about: 'After a review, a failing check gets one comment with the probable cause and the smallest fix.', switch: 'ci_triage', keys: [] },
  { id: 'mentions', group: 'pr', title: 'Answers to mentions', about: 'Code Guardian answers a person who mentions it on a PR.', switch: 'mention_replies', keys: ['mention_authors'] },
  { id: 'fixes', group: 'merge', title: 'Fixes by Code Guardian', about: 'On a PR with the fix label, Code Guardian pushes a fix for its own blocking findings. Only the repository admin turns it on.', switch: 'agent_fixes', keys: ['agent_fix_label'] },
  { id: 'automerge', group: 'merge', title: 'Auto-merge', about: 'A small approved PR with the consent label merges by itself. Only the repository admin turns it on.', switch: 'auto_merge', keys: ['auto_merge_max_lines', 'auto_merge_method', 'auto_merge_label'] },
  { id: 'slack', group: 'slack', title: 'Slack', about: 'Everything Code Guardian says on Slack: alerts, reminders, reports. Off, it says nothing there.', switch: 'slack_notifications', keys: [] },
  { id: 'nudges', group: 'slack', title: 'Reminders to reviewers', about: 'Reminds the human reviewers of a waiting PR, and says once when an approved PR is ready to land.', switch: null, needs: 'slack_notifications', keys: ['shepherd_scope', 'merge_ready_nudge'] },
  { id: 'brief', group: 'slack', title: 'Morning brief', about: 'Each weekday morning, one message on the PRs merged since the last one.', switch: 'daily_brief', needs: 'slack_notifications', keys: ['brief_language'] },
  { id: 'audit', group: 'week', title: 'Weekly audit', about: 'Each week Code Guardian checks its own work and reports what to change.', switch: 'audit_report', keys: ['audit_trend', 'audit_infographic'] },
  { id: 'manifest', group: 'week', title: 'Interface card', about: 'The weekly audit keeps a card of what Code Guardian does here, for people and other agents.', switch: 'agent_manifest', keys: [] },
  { id: 'survey', group: 'week', title: 'Security survey', about: 'A slow pass over one area of the code at a time, for security problems only.', switch: 'survey', keys: ['survey_interval_days', 'survey_report', 'survey_report_findings'] },
  { id: 'benchmark', group: 'ask', title: 'Benchmark', about: 'How well the review finds known defects. It runs only when the operator asks; a new version offers a run.', switch: 'benchmark', keys: ['benchmark_report'] },
  { id: 'health', group: 'health', title: 'Health check', about: 'Code Guardian watches its own runs and tells the operator when something stops.', switch: null, keys: ['health_dashboard', 'monitor_slack_direct', 'model_alert_threshold', 'github_alert_threshold', 'stall_alert_threshold', 'classifier_alert_threshold', 'review_anomaly_factor', 'log_level'] },
];
export const FIXED_GROUPS = [['When it works', ['active_hours', 'active_days', 'review_interval_active', 'review_interval_quiet'], 'The review schedules follow these. The operator changes them, and the schedules with them.'],
  ['Labels', ['rereview_label', 'rereview_delta_label', 'guide_label', 'urgent_label', 'auto_merge_label', 'agent_fix_label'], 'People add these labels on GitHub to ask Code Guardian for something.']];

const BULLET = (k) => new RegExp(`^- ${k}:[ \\t]*(.*)$`, 'm');
const valueOf = (text, k) => { const m = BULLET(k).exec(text); if (!m) return null; return m[1].replace(/\s+#.*$/, '').trim().replace(/^(['"`])(.*)\1$/, '$2'); };

export function settingsOf(work) {
  const text = existsSync(join(work, 'CONFIG.md')) ? readFileSync(join(work, 'CONFIG.md'), 'utf8') : '';
  // a missing page key of a repository that is not public reads as private, as pub_vis does
  const repo = repoOf(work), def = (d) => d.pub && !d.card && d.def === 'public' && repo.visibility !== 'public' ? 'private' : d.def;
  const keys = Object.fromEntries(Object.entries(KEYS).map(([k, d]) => { const raw = valueOf(text, k), v = d.pub && raw === 'dam' ? 'public' : raw ?? def(d);
    const ok = d.type === 'fixed' || check(k, v) === null || raw === null; return [k, { ...d, re: undefined, value: ok ? v : def(d), raw, invalid: !ok }]; }));
  return { keys, features: FEATURES, fixed: FIXED_GROUPS, visibility: VISIBILITY, repo, desk_people: people(join(work, 'desk', 'PEOPLE.md')).length };
}

// The target repository's visibility, as preflight last read it (work/repo.json).
function repoOf(work) {
  try { const r = JSON.parse(readFileSync(join(work, 'repo.json'), 'utf8'));
    return { name: typeof r.repo === 'string' ? r.repo : null, visibility: ['public', 'private', 'internal'].includes(r.visibility) ? r.visibility : 'unknown' };
  } catch { return { name: null, visibility: 'unknown' }; }
}

// null when the value fits the key, else why not.
export function check(key, value) {
  const d = KEYS[key]; const v = String(value ?? '').trim();
  if (!d || d.type === 'fixed') return 'This setting is not changed on the Desk.';
  if (d.type === 'switch' || d.type === 'enum') return d.values.includes(v) ? null : `Choose one of: ${d.values.join(', ')}.`;
  if (d.type === 'int' || d.type === 'int_off') return (d.type === 'int_off' && v === 'off') || (/^\d{1,5}$/.test(v) && +v >= d.min && +v <= d.max) ? null : `Write a number from ${d.min} to ${d.max}${d.type === 'int_off' ? ', or off' : ''}.`;
  if (d.type === 'text') return d.re.test(v) ? null : 'This value has letters the setting does not take.';
  if (d.type === 'viewers') { const xs = v === '' ? [] : v.split(',').map((x) => x.trim().toLowerCase());
    return xs.length <= 100 && xs.every((x) => x === 'desk' || EMAIL_RE.test(x)) ? null : 'Write email addresses, or desk for everyone on this Desk, at most 100.'; }
  return 'Unknown setting.';
}

// Writes one bullet: in place when the key has one, else after the file's first block of bullets.
export function setValue(work, key, value) {
  const why = check(key, value); if (why) throw new Error(why);
  const f = join(work, 'CONFIG.md'), text = existsSync(f) ? readFileSync(f, 'utf8') : '# Code Guardian configuration\n', v = String(value).trim();
  const old = valueOf(text, key), line = `- ${key}: ${v}`;
  let out;
  if (BULLET(key).test(text)) out = text.replace(BULLET(key), line);
  else { const ls = text.split('\n'); let at = -1; for (let k = 0; k < ls.length; k++) { if (/^- [a-z_]+:/.test(ls[k])) at = k; else if (at >= 0 && /^## /.test(ls[k])) break; }
    ls.splice(at >= 0 ? at + 1 : ls.length, 0, line); out = ls.join('\n'); }
  writeFile(f, out);
  return { key, old, value: v };
}

// Takes one learned line out (docs/desk.md → Learnings): only a "- " line of MEMORY.md, LESSONS.md or
// an area file work/memory/<topic>.md, matched whole. The archive keeps its story.
export const LEARNING_FILE = /^(MEMORY\.md|LESSONS\.md|memory\/[\w.-]{1,60}\.md)$/;
export function removeLearning(work, file, line) {
  if (!LEARNING_FILE.test(file ?? '') || file.includes('..')) throw new Error('This file holds no learnings.');
  if (typeof line !== 'string' || !/^- \S/.test(line) || line.length > 600 || /[\r\n]/.test(line)) throw new Error('This is not a learned line.');
  const f = join(work, file); if (!existsSync(f)) throw new Error('The file is gone.');
  const ls = readFileSync(f, 'utf8').split('\n'), at = ls.findIndex((l) => l === line || l.slice(0, 600) === line);
  if (at < 0) throw new Error('This line is not in the file any more. Load the page again.');
  ls.splice(at, 1); writeFile(f, ls.join('\n'));
  return { file, line: ls.length };
}
