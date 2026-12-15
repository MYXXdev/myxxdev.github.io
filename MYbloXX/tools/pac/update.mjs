import { readFileSync, readdirSync, mkdirSync, writeFileSync, existsSync } from 'node:fs';
import { compactRegex } from './codec.mjs';
import { join } from 'node:path';
import { Script, createContext } from 'node:vm';
import { isIP } from 'node:net';
import { scopeDecision } from './scope.mjs';

const [pacDir, feedDir, out, previous] = process.argv.slice(2);
if (!pacDir || !feedDir || !out) throw Error('Usage: node update.mjs PAC_DIR FEED_DIR OUTPUT_DIR [PREVIOUS_SNAPSHOT]');
const config = JSON.parse(readFileSync(new URL('./reviewed-hosts.json', import.meta.url), 'utf8'));
const opt = JSON.parse(readFileSync(new URL('./optimization.json', import.meta.url), 'utf8'));
const aiReview = process.env.PAC_AI_REVIEW && existsSync(process.env.PAC_AI_REVIEW)
    ? JSON.parse(readFileSync(process.env.PAC_AI_REVIEW, 'utf8')) : { propose: [], scoped: {}, hold: [] };
config.propose = [...new Set([...config.propose, ...(aiReview.propose || [])])];
config.hold = [...new Set([...config.hold, ...(aiReview.hold || [])])];
const aiScoped = aiReview.scoped || {};
const decided = aiReview.decided || {};
const manifestPath = join(pacDir, 'daily-pac-rules.json');
const manifest = existsSync(manifestPath) ? JSON.parse(readFileSync(manifestPath, 'utf8')) : { exact: [], scoped: [] };
const sources = JSON.parse(readFileSync(new URL('./sources.json', import.meta.url), 'utf8'));
const valid = host => host.length <= 253 && !isIP(host) &&
    /^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,62}$/.test(host);
const read = file => readFileSync(file, 'utf8');
const inventory = new Map();
for (const [source, [, , paths]] of Object.entries(sources)) {
    const names = paths.map(path => paths.length === 1 ? source + '.txt' : path.split('/').at(-1));
    let count = 0;
    for (const name of names) {
        for (const line of read(join(feedDir, name)).split(/\r?\n/)) {
            const rule = line.trim().toLowerCase();
            const host = ['light', 'apple'].includes(source)
                ? rule : rule.match(/^\|\|([a-z0-9.-]+)\^$/)?.[1];
            if (!host || !valid(host)) continue;
            count++;
            if (!inventory.has(host)) inventory.set(host, new Set());
            inventory.get(host).add(source);
        }
    }
    const minimum = { light: 20000, apple: 20, mobile: 100, privacy: 100 }[source];
    if (count < minimum) throw Error(`Incomplete ${source} feed: ${count} rules`);
}

const stampPattern = /^\/\/ Updated: (\d{4}\/\d{2}\/\d{2} - \d{2}:\d{2} UTC)(?=\r?$)/gm;
const anchor = 'return MYbloXX;return ALLOW}';
const managed = /\/\* MYbloXX daily exact hosts \*\/if\(\[((?:"[a-z0-9.-]+"(?:,"[a-z0-9.-]+")*)?)\]\.indexOf\(h\)!==-1\)return MYbloXX;/g;
const exactSlot = /\/\* MYbloXX daily exact \*\/if\(\/\^.*?\/\.test\(e\)\)return MYbloXX;/g;
const optimizedCode = plan => plan.exact.length || plan.scoped.length
    ? '/* MYbloXX daily exact */if(' + compactRegex(plan) + '.test(e))return MYbloXX;' : '';
const names = readdirSync(pacDir).filter(name => name.endsWith('.pac')).sort();
if (!names.includes('Default.pac')) throw Error('Default.pac missing');
const pacs = new Map(names.map(name => {
    const path = join(pacDir, name);
    const bytes = readFileSync(path);
    const text = bytes.toString('utf8');
    if (!Buffer.from(text).equals(bytes)) throw Error(`Invalid UTF-8 in ${name}`);
    const stamps = [...text.matchAll(stampPattern)];
    const marked = [...text.matchAll(managed)];
    const exact = [...text.matchAll(exactSlot)];
    const bare = text.replace(managed, '').replace(exactSlot, '');
    if ((exact[0]?.[0] || '') !== optimizedCode(manifest) || exact.length > 1 ||
        !(name in opt.variantBaselineBytes)) {
        throw Error(`PAC inventory, compressed table or exact-rule manifest mismatch: ${name}`);
    }
    if (stamps.length !== 1 || stamps[0].index > 512 || marked.length > 1 ||
        bare.split(anchor).length !== 2 ||
        (marked.length && !text.includes('return MYbloXX;' + marked[0][0] + 'return ALLOW}'))) {
        throw Error(`Unrecognized PAC layout in ${name}`);
    }
    return [name, { text, stamp: stamps[0][1], bare,
        existing: marked.length ? JSON.parse('[' + marked[0][1] + ']') : [] }];
}));

function evaluator(text, name) {
    const ctx = createContext(Object.create(null), { codeGeneration: { strings: false, wasm: false } });
    new Script(text, { filename: name }).runInContext(ctx, { timeout: 5000 });
    if (typeof ctx.FindProxyForURL !== 'function' || typeof ctx.MYbloXX !== 'string') {
        throw Error(`Missing PAC API in ${name}`);
    }
    return ctx;
}

const current = new Map([...pacs].map(([name, pac]) => [name, evaluator(pac.text, name)]));
const baseline = current.get('Default.pac');
const urls = host => ['http', 'https'].flatMap(scheme =>
    ['/', '/index.html', '/api/v1/events'].map(path => scheme + '://' + host + path));
const routes = (ctx, host) => urls(host).map(url => ctx.FindProxyForURL(url, host));
const explicitAllow = (ctx, host) => ctx.ALLOWED_HOSTS[host] === 1 ||
    urls(host).some(url => ctx.ALLOW_RULES.test(url) || ctx.matchesPattern(url, ctx.ALLOW_PATTERNS));
const snapshot = Object.fromEntries([...inventory].sort(([a], [b]) => a.localeCompare(b))
    .map(([host, evidence]) => [host, [...evidence].sort()]));
const prior = previous && existsSync(previous) ? JSON.parse(read(previous)) : null;
const eligible = host => !config.hold.some(held => host === held || host.endsWith('.' + held)) &&
    !opt.holdSuffixes.some(held => host === held || host.endsWith('.' + held)) &&
    !/(?:^|\.)(?:apple\.com|icloud\.com|aaplimg\.com|akadns\.net|cloudfront\.net|azurefd\.net|akamaized\.net|googleapis\.com|amazonaws\.com|github\.io)$/.test(host);
for (const host of [...config.propose, ...config.hold]) {
    if (!valid(host)) throw Error(`Invalid configured host: ${host}`);
}
if (Object.keys(opt.scopedFamilies).some(domain => !valid(domain))) throw Error('Invalid scoped family');
const rejectedScopes = [];

const candidates = Object.keys(snapshot).filter(host => (snapshot[host].length > 1 ||
    snapshot[host].some(source => source !== 'light')) && eligible(host) &&
    !explicitAllow(baseline, host) && routes(baseline, host).every(route => route === 'DIRECT'))
    .map(host => ({ host, sources: snapshot[host],
        newEvidence: prior ? snapshot[host].filter(source => !prior[host]?.includes(source)) : [] }))
    .sort((a, b) => b.newEvidence.length - a.newEvidence.length ||
        b.sources.length - a.sources.length || a.host.localeCompare(b.host));
const candidateHosts = new Set(candidates.map(entry => entry.host));
const reviewed = new Set(config.propose);
const newCandidateHosts = new Set(candidates.filter(({newEvidence}) =>
    !prior || newEvidence.length).map(({host}) => host));
const routedSafely = host => [...current.values()].every(ctx => !explicitAllow(ctx, host) &&
    routes(ctx, host).every(route => ['DIRECT', ctx.MYbloXX].includes(route)));

const familyList = [...Object.entries(opt.scopedFamilies).map(([domain, reason]) => [domain, reason, 'audited']),
    ...Object.entries(aiScoped).filter(([domain]) => !Object.hasOwn(opt.scopedFamilies, domain)).map(([domain, reason]) => [domain, reason, 'reviewed'])];
const groups = familyList.flatMap(([domain, reason, origin]) => {
    const decision = scopeDecision(domain, { opt, snapshot, aiScoped });
    if (!decision.ok) { rejectedScopes.push({ domain, why: decision.why }); return []; }
    const swallowed = [...inventory.keys()].find(host => (host === domain || host.endsWith('.' + domain)) && !eligible(host));
    if (swallowed) { rejectedScopes.push({ domain, why: `it would also block the held host ${swallowed}` }); return []; }
    return [{ kind: 'scope', host: domain, reason, origin, basis: decision.basis,
        covered: candidates.filter(({host}) => host === domain || host.endsWith('.' + domain)).map(({host}) => host) }];
}).filter(rule => eligible(rule.host) && rule.covered.length >= 2 &&
    !manifest.scoped.includes(rule.host) &&
    (rule.origin === 'reviewed' || rule.covered.some(host => newCandidateHosts.has(host))) &&
    rule.covered.every(routedSafely) &&
    ![...current.values()].some(ctx => Object.keys(ctx.ALLOWED_HOSTS).some(host =>
        host === rule.host || host.endsWith('.' + rule.host))));

const exact = candidates.filter(({host, sources}) => reviewed.has(host) ||
    (newCandidateHosts.has(host) && sources.includes('mobile') && sources.includes('light') &&
        /^(?:ad(?:s|x|-api|-server|-sdk)?|ssp|rtb|mediation)[.-]/.test(host)))
    .filter(({host}) => candidateHosts.has(host) && routedSafely(host))
    .map(({host}) => ({kind: 'exact', host, covered: [host]}));

const probes = new Set([...inventory.keys(), ...groups.map(rule => rule.host), ...manifest.exact,
    'localhost', '127.0.0.1', 'apple.com', 'appleid.apple.com', 'waze.com', 'yahoo.com',
    ...exact.flatMap(({host}) => ['sub.' + host, host.split('.').slice(1).join('.')]),
    ...groups.flatMap(({host}) => [host.split('.').slice(1).join('.'), 'outside-' + host])
].filter(Boolean));

const legacy = [...new Set([...pacs.values()].flatMap(pac => pac.existing))].sort();
if ([...pacs.values()].some(pac => JSON.stringify([...pac.existing].sort()) !== JSON.stringify(legacy))) {
    throw Error('Legacy exact-host rules differ across variants');
}
const combine = rules => ({
    exact: [...new Set([...manifest.exact, ...legacy, ...rules.filter(r => r.kind === 'exact').map(r => r.host)])].sort(),
    scoped: [...new Set([...manifest.scoped, ...rules.filter(r => r.kind === 'scope').map(r => r.host)])].sort()
});

function render(name, plan) {
    return pacs.get(name).bare.replace(anchor, 'return MYbloXX;' + optimizedCode(plan) + 'return ALLOW}');
}

function sizeTrial(rules) {
    const plan = combine(rules);
    let growth = -Infinity;
    for (const [name, pac] of pacs) {
        const bytes = Buffer.byteLength(render(name, plan));
        if (bytes > opt.variantBaselineBytes[name] + opt.budgetBytes) return null;
        growth = Math.max(growth, bytes - Buffer.byteLength(pac.text));
    }
    return growth;
}

function sizes(rules) {
    const plan = combine(rules);
    let max = -Infinity, total = 0;
    for (const [name, pac] of pacs) {
        const bytes = Buffer.byteLength(render(name, plan));
        if (bytes > opt.variantBaselineBytes[name] + opt.budgetBytes) return null;
        const growth = bytes - Buffer.byteLength(pac.text);
        max = Math.max(max, growth); total += growth;
    }
    return { max, total };
}

function greedy(pool, startRules = [], startCovered = new Set()) {
    const rules = [...startRules], got = new Set(startCovered);
    while (rules.length < opt.maxRulesPerRun) {
        const baseCost = sizeTrial(rules) ?? 0;
        const ranked = pool.filter(rule => !rules.includes(rule)).flatMap(rule => {
            const gain = rule.covered.filter(host => !got.has(host)).length;
            if (!gain) return [];
            const cost = sizeTrial([...rules, rule]);
            return cost === null ? [] : [{ rule, gain, cost, score: gain / Math.max(1, cost - baseCost) }];
        }).sort((a, b) => b.score - a.score || b.gain - a.gain || a.cost - b.cost || a.rule.host.localeCompare(b.rule.host));
        if (!ranked.length) break;
        rules.push(ranked[0].rule);
        ranked[0].rule.covered.forEach(host => got.add(host));
    }
    return { rules, covered: got };
}

const candidatesByName = [['exact-only', () => greedy(exact)], ['mixed', () => greedy([...groups, ...exact])],
    ['groups-first', () => { const g = greedy(groups); return greedy(exact, g.rules, g.covered); }]];
const finalists = [], seenPlans = new Set();
for (const [name, make] of candidatesByName) {
    const { rules, covered: got } = make();
    const signature = JSON.stringify(rules.map(rule => rule.kind + ':' + rule.host).sort());
    if (!rules.length || seenPlans.has(signature)) continue;
    seenPlans.add(signature);
    finalists.push({ name, rules, covered: got, bytes: sizes(rules) });
}
finalists.sort((a, b) => b.covered.size - a.covered.size || (a.bytes?.max ?? 0) - (b.bytes?.max ?? 0) ||
    a.rules.filter(r => r.kind === 'scope').length - b.rules.filter(r => r.kind === 'scope').length || a.name.localeCompare(b.name));
let { rules: selectedRules, covered } = finalists[0] || { rules: [], covered: new Set() };
const comparison = finalists.map((e, i) => ({ plan: e.name, rules: e.rules.length, grouped: e.rules.filter(r => r.kind === 'scope').map(r => r.host),
    newCoverage: e.covered.size, maxGrowthBytes: e.bytes?.max ?? 0, totalGrowthBytes: e.bytes?.total ?? 0, chosen: i === 0, estimate: 'temporary encoding' }));

const date = new Date(process.env.PAC_UPDATE_TIME || Date.now());
const iso = date.toISOString();
const stamp = iso.slice(0, 10).replaceAll('-', '/') + ' - ' + iso.slice(11, 16) + ' UTC';   // one stamp for every variant of the batch

function verify(rules) {
    const outputs = new Map();
    let comparisons = 0;
    if (sizeTrial(rules) === null) throw Error('PAC cumulative byte budget exceeded');
    const plan = combine(rules);
    const scopes = rules.filter(rule => rule.kind === 'scope').map(rule => rule.host);
    const expectedExact = new Set(rules.filter(rule => rule.kind === 'exact').map(rule => rule.host));
    const coveredNow = new Set(rules.flatMap(rule => rule.covered));
    for (const [name, pac] of pacs) {
        if (stamp <= pac.stamp) throw Error(`Timestamp must be later than ${name}: ${pac.stamp}`);
        const updated = render(name, plan).replace(stampPattern, '// Updated: ' + stamp);
        const before = current.get(name);
        const after = evaluator(updated, name);
        for (const host of probes) {
            const withinScope = scopes.some(scope => host === scope || host.endsWith('.' + scope));
            const getsRule = expectedExact.has(host) || withinScope;
            for (const url of getsRule ? urls(host) : [`http://${host}/`, `https://${host}/`]) {
                const expected = before.FindProxyForURL(url, host);
                const actual = after.FindProxyForURL(url, host);
                comparisons++;
                if (actual !== expected && !(getsRule && expected === 'DIRECT' &&
                    actual === before.MYbloXX && !explicitAllow(before, host))) {
                    throw Error(`Unexpected routing change: ${name} ${url}`);
                }
                if (coveredNow.has(host) && actual !== before.MYbloXX) {
                    throw Error(`Selected rule did not block: ${name} ${url}`);
                }
            }
        }
        outputs.set(name, updated);
    }
    return { outputs, comparisons, plan };
}

const fallback = [];
function settle(rules) {
    let outputsNow = new Map(), comparisonsNow = 0, planNow = combine(rules), used = rules;
    if (rules.length || legacy.length) {
        try { ({ outputs: outputsNow, comparisons: comparisonsNow, plan: planNow } = verify(rules)); }
        catch (error) {
            if (!rules.some(rule => rule.kind === 'scope')) throw error;
            const kept = rules.filter(rule => rule.kind === 'exact');
            const swapped = [], have = new Set();
            const take = host => {
                if (have.has(host) || !eligible(host) || !routedSafely(host) || swapped.length >= opt.maxRulesPerRun) return;
                const trial = [...swapped, { kind: 'exact', host, covered: [host] }];
                if (sizeTrial(trial) !== null) { swapped.push(trial.at(-1)); have.add(host); }
            };
            for (const rule of rules.filter(rule => rule.kind === 'scope')) {
                fallback.push({ domain: rule.host, because: String(error.message).slice(0, 160) });
                rule.covered.forEach(take);
            }
            kept.forEach(rule => take(rule.host));
            used = swapped;
            if (swapped.length || legacy.length) ({ outputs: outputsNow, comparisons: comparisonsNow, plan: planNow } = verify(swapped));
            else planNow = combine(swapped);
        }
    }
    return { outputs: outputsNow, comparisons: comparisonsNow, plan: planNow, rules: used };
}
const settled = finalists.map(f => ({ ...f, ...settle(f.rules) }));
let outputs = new Map(), comparisons = 0, plan = combine([]);
if (settled.length) {
    ({ outputs, comparisons, plan } = settled[0]);
    selectedRules = settled[0].rules; covered = new Set(selectedRules.flatMap(rule => rule.covered));
} else if (legacy.length) ({ outputs, comparisons, plan } = settle([]));

mkdirSync(out, { recursive: true });
{
    const chosen = new Set([...plan.exact, ...plan.scoped]);
    const waiting = candidates.filter(({host}) => !(host in decided) && !chosen.has(host) && !reviewed.has(host) &&
        !plan.scoped.some(domain => host.endsWith('.' + domain)) && routedSafely(host)).slice(0, 40);
    const byDomain = new Map();
    for (const {host} of waiting) {
        const labels = host.split('.'), domain = labels.slice(-(/^(?:co|com|net|org|ne|or|ac)$/.test(labels.at(-2)) ? 3 : 2)).join('.');
        if (domain !== host) byDomain.set(domain, [...(byDomain.get(domain) || []), host]);
    }
    writeFileSync(join(out, 'review-queue.json'), JSON.stringify({
        hosts: waiting.map(({host, sources}) => ({ host, feeds: sources })),
        families: [...byDomain].filter(([domain, hosts]) => hosts.length >= 2 && !(domain in decided) && !manifest.scoped.includes(domain)).slice(0, 10).map(([domain, hosts]) => ({ domain, hosts: hosts.slice(0, 6) }))
    }, null, 1) + '\n');
}
for (const f of settled) {
    const dir = join(out, 'finalists', f.name); mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, 'daily-pac-rules.json'), JSON.stringify(f.plan, null, 2) + '\n');
    writeFileSync(join(dir, 'meta.json'), JSON.stringify({ name: f.name, rules: f.rules.map(r => ({ kind: r.kind, host: r.host })),
        grouped: f.rules.filter(r => r.kind === 'scope').map(r => r.host) }) + '\n');
}
writeFileSync(join(out, 'snapshot.json'), JSON.stringify(snapshot) + '\n');
const removedEvidence = prior ? Object.entries(prior).flatMap(([host, old]) =>
    old.filter(source => !snapshot[host]?.includes(source)).map(source => ({ host, source }))) : [];
writeFileSync(join(out, 'review.json'), JSON.stringify({
    baseline: !prior, selectedRules, comparisons, plan, removedEvidence, candidates, planComparison: comparison, rejectedScopes, fallback
}, null, 2) + '\n');
const summary = [
    '# MYbloXX PAC daily update', '',
    `- PAC variants checked: ${names.length}`,
    `- Feed hostnames: ${inventory.size}`,
    `- Candidates for review: ${candidates.length}`,
    `- Candidates with new source evidence: ${prior ? candidates.filter(c => c.newEvidence.length).length : 'initial snapshot'}`,
    `- Source removals reported: ${removedEvidence.length}`,
    `- Proposed rules: ${selectedRules.map(rule => rule.kind + ' ' + rule.host).join(', ') || 'none'}`,
    `- Previously uncovered candidate hosts covered: ${covered.size}`,
    `- Plans compared (actual bytes, all variants): ${comparison.map(c => `${c.plan} cover ${c.newCoverage} max +${c.maxGrowthBytes}B`).join('; ') || 'none'}`,
    `- Grouped rules rejected: ${rejectedScopes.map(r => r.domain + ' (' + r.why + ')').join('; ') || 'none'}`,
    `- Fell back to exact hosts: ${fallback.map(f => f.domain).join(', ') || 'no'}`,
    `- Routing comparisons: ${comparisons}`,
    `- PAC header: ${outputs.size ? stamp : 'no PAC changes'}`,
    '', 'The full candidate and removal report is in review.json.'
].join('\n') + '\n';
writeFileSync(join(out, 'summary.md'), summary);
if (outputs.size) {
    mkdirSync(join(out, 'MYbloXX'), { recursive: true });
    writeFileSync(join(out, 'MYbloXX', 'daily-pac-rules.json'), JSON.stringify(plan, null, 2) + '\n');
    for (const [name, text] of outputs) writeFileSync(join(out, 'MYbloXX', name), text);
}
console.log(summary);
