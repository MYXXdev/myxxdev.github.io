// usage: node tests/webkit-pattern.js <compiled webkit-pattern binary>
// WebKit url filters use a small regex subset (no alternation). Every pattern is checked against the subset, then used as a JS regex on lookalikes.
const {execFileSync}=require('child_process');const bin=process.argv[2];let bad=0;
const gen=(...d)=>execFileSync(bin,d).toString().trim().split('\n').map(JSON.parse);
const ok=(c,m)=>{if(!c){console.log('FAIL: '+m);bad++;}};
const hits=(d,url)=>{const r=gen(d)[0];if(!r.p)return null;return r.p.some(p=>new RegExp(p).test(url));};
for(const [d,url,want] of [
 ['example.com','https://example.com/a.js',true],['example.com','https://example.com',true],['example.com','https://example.com:8443/x',true],
 ['example.com','https://a.b.example.com/x',true],['example.com','http://ads.example.com?x=1',true],['example.com','wss://s.example.com/socket',true],
 ['example.com','https://notexample.com/x',false],['example.com','https://example.com.evil.net/x',false],['example.com','https://evil.net/?u=example.com/x',false],
 ['example.com','https://evil.net/example.com/x',false],['example.com','https://evil.net/#example.com',false],['example.com','https://example.company/x',false],
 ['example.com','https://user@evil.net/example.com',false],['example.com','https://evil.net:80@example.com/x',false],
 ['ads*.example.com','https://ads1.example.com/x',true],['ads*.example.com','https://x.ads22.example.com/x',true],['ads*.example.com','https://bads.example.com/x',false],
 ['ads*.example.com','https://ads.example.com.evil.net/x',false],['ads*.example.com','https://ads.other.com/x',false],
 ['sub-domain.example.co.uk','https://sub-domain.example.co.uk/x',true],['sub-domain.example.co.uk','https://xsub-domain.example.co.uk/x',false],
]){const g=hits(d,url);ok(g===want,`${d} vs ${url}: got ${g}, wanted ${want}`);}
for(const d of ['a','x"y.com','exa mple.com','EXAMPLE.com','ex\\ample.com','(a|b).com','a+b.com'])ok(gen(d)[0].p===null,'refused '+d);
for(const r of gen('example.com','ads*.example.com'))for(const p of r.p){ok(!/\|/.test(p.replace(/\[\^[^\]]*\]/g,'')),'no alternation '+p);ok(p.startsWith('^'),'anchored '+p);}
console.log(bad?`${bad} FAILED`:'webkit-pattern: all checks passed');process.exit(bad?1:0);
