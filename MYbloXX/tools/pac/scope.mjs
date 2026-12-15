import { isIP } from 'node:net';
const SHAPE = /^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,62}$/;
const SUFFIX_LIKE = /^(?:(?:co|com|net|org|ne|or|ac|gov|edu|go)\.[a-z]{2}|[a-z]{2,3})$/;
export function scopeDecision(domain, { opt, snapshot, aiScoped = {} }) {
    if (typeof domain !== 'string' || domain.length > 253 || isIP(domain) || !SHAPE.test(domain)) return { ok: false, why: 'not a valid domain' };
    if (SUFFIX_LIKE.test(domain)) return { ok: false, why: 'too broad, looks like a public suffix' };
    if (opt.holdSuffixes.some(held => domain === held || domain.endsWith('.' + held) || held.endsWith('.' + domain))) {
        return { ok: false, why: 'shared infrastructure is never blocked as a whole' };
    }
    if (Object.hasOwn(opt.scopedFamilies, domain)) return { ok: true, basis: 'audited' };
    if (!Object.hasOwn(aiScoped, domain)) return { ok: false, why: 'no audit and no reviewer approval' };
    const lineage = opt.lineage || {};
    const witnesses = new Set((snapshot?.[domain] || []).filter(feed => lineage[feed] && !lineage[feed].aggregator).map(feed => lineage[feed].maintainer));
    return witnesses.size >= 2 ? { ok: true, basis: `reviewed; the whole namespace is listed by ${witnesses.size} independent maintainers (${[...witnesses].sort().join(', ')})` }
        : { ok: false, why: `only ${witnesses.size} independent upstream maintainer(s) list the whole namespace; two are required, so exact hosts are used` };
}
