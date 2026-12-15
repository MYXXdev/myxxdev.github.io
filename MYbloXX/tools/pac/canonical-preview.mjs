import { readFileSync, mkdirSync, writeFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { Script, createContext } from 'node:vm';
import { isIP } from 'node:net';
import { scopeDecision } from './scope.mjs';

const [canonicalPath, generatorPath, runtimePath, output, planPath, snapshotPath, priorPlanPath] = process.argv.slice(2);
if (!canonicalPath || !generatorPath || !runtimePath || !output || Boolean(planPath) !== Boolean(snapshotPath)) {
    throw Error('Usage: canonical-preview.mjs CANONICAL GENERATOR RUNTIME OUTPUT [PLAN SNAPSHOT [PREVIOUS_PLAN]]');
}
if (existsSync(output)) throw Error('Use a new output directory');
const read = path => readFileSync(path, 'utf8');
const readJSON = path => JSON.parse(read(path));
const canonical = readJSON(canonicalPath);
const runtime = read(runtimePath);
const generator = createContext();
new Script(read(generatorPath), { filename: generatorPath }).runInContext(generator, { timeout: 5000 });

function generate(document) {
    const serialized = JSON.stringify(document);
    const error = generator.MYBValidateCanonical(serialized);
    if (error) throw Error(error);
    const pacs = JSON.parse(generator.MYBGenerate(serialized, runtime));
    if (Object.keys(pacs).length !== 40 || !pacs['Default.pac']) throw Error('Expected 40 RAGGR PAC variants');
    return pacs;
}

function safePlan(plan) {
    if (!plan || !Array.isArray(plan.exact) || !Array.isArray(plan.scoped)) throw Error('Invalid rule plan');
    for (const host of [...plan.exact, ...plan.scoped]) {
        if (typeof host !== 'string' || host.length > 253 || isIP(host) ||
            !/^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,62}$/.test(host)) {
            throw Error('Invalid domain in rule plan');
        }
    }
    return {exact: [...new Set(plan.exact)].sort(), scoped: [...new Set(plan.scoped)].sort()};
}

function hostPatterns(plan) {
    const escaped = host => host.replaceAll('.', '\\.');
    const make = (hosts, prefix) => {
        const patterns = [];
        let batch = [];
        const pattern = items => prefix + '(?:' + items.join('|') + ')$';
        for (const host of hosts.map(escaped)) {
            if (pattern([...batch, host]).length > 400) {
                patterns.push(pattern(batch));
                batch = [];
            }
            batch.push(host);
        }
        if (batch.length) patterns.push(pattern(batch));
        return patterns;
    };
    return [...make(plan.exact, '^'), ...make(plan.scoped, '(?:^|\\.)')];
}

function compile(pac) {
    const ctx = createContext();
    new Script(pac).runInContext(ctx, { timeout: 5000 });
    return ctx;
}

const baseline = generate(canonical);
if (!planPath) {
    mkdirSync(output, { recursive: true });
    for (const [name, text] of Object.entries(baseline)) writeFileSync(join(output, name), text);
} else {
    const policy = readJSON(new URL('./optimization.json', import.meta.url));
    const additions = safePlan(readJSON(planPath));
    const prior = priorPlanPath ? safePlan(readJSON(priorPlanPath)) : {exact: [], scoped: []};
    const next = safePlan({exact: [...prior.exact, ...additions.exact],
        scoped: [...prior.scoped, ...additions.scoped]});
    const review = process.env.PAC_AI_REVIEW && existsSync(process.env.PAC_AI_REVIEW) ? readJSON(process.env.PAC_AI_REVIEW) : {};
    const listed = readJSON(snapshotPath);
    for (const host of next.scoped) {
        const decision = scopeDecision(host, { opt: policy, snapshot: listed, aiScoped: review.scoped || {} });
        if (!decision.ok) throw Error(`Scope not allowed for ${host}: ${decision.why}`);
    }
    const beforePatterns = hostPatterns(prior);
    for (const pattern of beforePatterns) {
        if (canonical.m1.host_patterns.filter(p => p === pattern).length !== 1) {
            throw Error('Previous plan does not match canonical PAC');
        }
    }
    const candidate = structuredClone(canonical);
    candidate.m1.host_patterns = candidate.m1.host_patterns.filter(pattern => !beforePatterns.includes(pattern));
    for (const pattern of hostPatterns(next)) {
        if (candidate.m1.host_patterns.includes(pattern)) throw Error('Pattern already exists outside the managed plan');
        candidate.m1.host_patterns.push(pattern);
    }
    if (JSON.stringify(candidate) === JSON.stringify(canonical)) {
        console.log('Canonical rules unchanged; no output written');
        process.exit(0);
    }
    const date = new Date(process.env.PAC_UPDATE_TIME || Date.now()).toISOString();
    candidate.ts = date.slice(0, 10).replaceAll('-', '/') + ' - ' + date.slice(11, 16) + ' UTC';
    if (candidate.ts <= canonical.ts) throw Error('UTC timestamp must advance');
    const generated = generate(candidate);
    const hosts = [...new Set([...Object.keys(readJSON(snapshotPath)), ...next.exact, ...next.scoped,
        ...prior.exact, ...prior.scoped, ...canonical.xa, ...next.exact.flatMap(host => [
            'sub.' + host, host.split('.').slice(1).join('.')
        ]), ...next.scoped.map(host => 'unrelated-' + host)])].filter(Boolean);
    const exacts = new Set(next.exact);
    let comparisons = 0;
    let changes = 0;
    let maxGrowth = -Infinity, totalGrowth = 0;
    const changedHosts = new Set();
    for (const [name, pac] of Object.entries(generated)) {
        if (!(name in baseline) || !(name in policy.variantBaselineBytes)) throw Error('Unexpected variant ' + name);
        const size = Buffer.byteLength(pac);
        if (size > policy.variantBaselineBytes[name] + policy.budgetBytes) throw Error('Size ceiling exceeded: ' + name);
        maxGrowth = Math.max(maxGrowth, size - Buffer.byteLength(baseline[name]));
        totalGrowth += size - Buffer.byteLength(baseline[name]);
        const before = compile(baseline[name]);
        const after = compile(pac);
        for (const host of hosts) {
            const intended = exacts.has(host) || next.scoped.some(scope => host === scope || host.endsWith('.' + scope));
            for (const scheme of ['http', 'https']) {
                for (const path of intended ? ['/', '/index.html', '/api/v1/events'] : ['/']) {
                    const url = scheme + '://' + host + path;
                    const old = before.FindProxyForURL(url, host);
                    const route = after.FindProxyForURL(url, host);
                    comparisons++;
                    if (old === route) continue;
                    if (!(intended && old === before.ALLOW && route === before.MYbloXX) ||
                        before.ALLOWED_HOSTS[host] === 1 ||
                        before.ALLOW_RULES.test(url) || before.matchesPattern(url, before.ALLOW_PATTERNS)) {
                        throw Error(`Unexpected routing change: ${name} ${url}`);
                    }
                    changes++; changedHosts.add(host);
                }
            }
        }
        if (!pac.includes('// Updated: ' + candidate.ts)) throw Error('Wrong timestamp: ' + name);
    }
    if (!changes) throw Error('Plan added no observable coverage');
    mkdirSync(output, { recursive: true });
    writeFileSync(join(output, 'MYbloXX.json'), JSON.stringify(candidate) + '\n');
    writeFileSync(join(output, 'daily-pac-rules.json'), JSON.stringify(next, null, 2) + '\n');
    for (const [name, text] of Object.entries(generated)) writeFileSync(join(output, name), text);
    const report = {variants: Object.keys(generated).length, comparisons, changes, maxGrowth, totalGrowth, verifiedHosts: changedHosts.size, stamp: candidate.ts};
    writeFileSync(join(output, 'verification.json'), JSON.stringify(report, null, 2) + '\n');
    console.log(JSON.stringify(report));
}
