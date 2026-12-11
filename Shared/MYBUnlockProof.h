#pragma once
// Face ID hand-off proof for Private Calls and Private Conversations.
//
// Phone and Messages are Apple's own bundles. Their Info.plist has no NSFaceIDUsageDescription, so LocalAuthentication never offers Face ID inside them
// (device-owner policy goes straight to the passcode) and a biometrics-only policy aborts the process in TCC. Face ID therefore runs in One. Unlock, a small
// MYbloXX-owned app that does declare the description, and the host (Phone or Messages) only accepts the answer if it can PROVE it came from that run:
//
//   host     makes R (16 random bytes) for this one five-tap request, derives a notification name from R, registers for it, and opens
//            mybloxx-one-unlock://<c|m|a|d>?r=<R hex>&e=<expiry>&p=<0|1>&b=<host bundle id>
//   unlock   checks the request is well formed, not expired and not seen before, runs Face ID, and writes ONE 64-bit notify state on that name:
//            (tag56 << 8) | code, where tag = first 7 bytes of HMAC-SHA256(key = R, "one-unlock-v1|<kind>|<code>")
//   host     accepts only if the tag verifies for the code in the low byte, the request has not expired and has not already been answered.
//
// R exists only in the host's memory and in the URL it opened, so a URL callback, a stray file or a notification someone else posts cannot unlock the
// view: without R nobody can produce a tag, and a tag for one request never verifies for another. Everything here is plain C with no Apple headers, so the
// same code is exercised by tests/unlock-proof.c on a desktop. Nothing in it touches private call or message data.
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>

// ---- SHA-256 / HMAC-SHA256 ----------------------------------------------------------------------------------------------------------------------
typedef struct { uint32_t h[8]; uint64_t bytes; uint8_t block[64]; size_t used; } mybu_sha;
static inline uint32_t mybu_ror(uint32_t x, int n) { return (x >> n) | (x << (32 - n)); }
static inline void mybu_sha_block(mybu_sha *s, const uint8_t *p) {
    static const uint32_t k[64] = {
        0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
        0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
        0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
        0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2};
    uint32_t w[64], a, b, c, d, e, f, g, h;
    for (int i = 0; i < 16; i++) w[i] = ((uint32_t)p[i*4] << 24) | ((uint32_t)p[i*4+1] << 16) | ((uint32_t)p[i*4+2] << 8) | p[i*4+3];
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = mybu_ror(w[i-15], 7) ^ mybu_ror(w[i-15], 18) ^ (w[i-15] >> 3), s1 = mybu_ror(w[i-2], 17) ^ mybu_ror(w[i-2], 19) ^ (w[i-2] >> 10);
        w[i] = w[i-16] + s0 + w[i-7] + s1;
    }
    a = s->h[0]; b = s->h[1]; c = s->h[2]; d = s->h[3]; e = s->h[4]; f = s->h[5]; g = s->h[6]; h = s->h[7];
    for (int i = 0; i < 64; i++) {
        uint32_t t1 = h + (mybu_ror(e, 6) ^ mybu_ror(e, 11) ^ mybu_ror(e, 25)) + ((e & f) ^ (~e & g)) + k[i] + w[i];
        uint32_t t2 = (mybu_ror(a, 2) ^ mybu_ror(a, 13) ^ mybu_ror(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
        h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
    }
    s->h[0] += a; s->h[1] += b; s->h[2] += c; s->h[3] += d; s->h[4] += e; s->h[5] += f; s->h[6] += g; s->h[7] += h;
}
static inline void mybu_sha_init(mybu_sha *s) {
    static const uint32_t iv[8] = {0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19};
    memcpy(s->h, iv, sizeof(iv)); s->bytes = 0; s->used = 0;
}
static inline void mybu_sha_update(mybu_sha *s, const void *data, size_t n) {
    const uint8_t *p = (const uint8_t *)data;
    s->bytes += n;
    while (n) {
        size_t take = 64 - s->used; if (take > n) take = n;
        memcpy(s->block + s->used, p, take); s->used += take; p += take; n -= take;
        if (s->used == 64) { mybu_sha_block(s, s->block); s->used = 0; }
    }
}
static inline void mybu_sha_final(mybu_sha *s, uint8_t out[32]) {
    uint64_t bits = s->bytes * 8; uint8_t pad = 0x80, zero = 0, len[8];
    mybu_sha_update(s, &pad, 1);
    while (s->used != 56) mybu_sha_update(s, &zero, 1);
    for (int i = 0; i < 8; i++) len[i] = (uint8_t)(bits >> (56 - 8 * i));
    mybu_sha_update(s, len, 8);
    for (int i = 0; i < 8; i++) { out[i*4] = (uint8_t)(s->h[i] >> 24); out[i*4+1] = (uint8_t)(s->h[i] >> 16); out[i*4+2] = (uint8_t)(s->h[i] >> 8); out[i*4+3] = (uint8_t)s->h[i]; }
}
static inline void mybu_hmac(const uint8_t *key, size_t keyLen, const uint8_t *msg, size_t msgLen, uint8_t out[32]) {
    uint8_t k[64] = {0}, ipad[64], opad[64], inner[32]; mybu_sha s;
    if (keyLen > 64) { mybu_sha_init(&s); mybu_sha_update(&s, key, keyLen); mybu_sha_final(&s, k); } else memcpy(k, key, keyLen);
    for (int i = 0; i < 64; i++) { ipad[i] = k[i] ^ 0x36; opad[i] = k[i] ^ 0x5c; }
    mybu_sha_init(&s); mybu_sha_update(&s, ipad, 64); mybu_sha_update(&s, msg, msgLen); mybu_sha_final(&s, inner);
    mybu_sha_init(&s); mybu_sha_update(&s, opad, 64); mybu_sha_update(&s, inner, 32); mybu_sha_final(&s, out);
}

// ---- request / result ---------------------------------------------------------------------------------------------------------------------------
#define MYBU_SCHEME "mybloxx-one-unlock"
#define MYBU_LIFETIME_SECONDS 45
enum { MYBU_KIND_CALLS = 'c', MYBU_KIND_MESSAGES = 'm', MYBU_KIND_ALBUM = 'a', MYBU_KIND_DELETED = 'd' };   // a and d: Photos' Private Album and Recently Deleted
// Result codes, carried in the low byte of the notify state and covered by the tag.
enum {
    MYBU_OK = 1,           // Face ID (or, only when the host allowed it, the device passcode) succeeded
    MYBU_CANCELLED = 2,    // the person cancelled, or the system cancelled the sheet: always stays locked, whatever the passcode setting says
    MYBU_FAILED = 3,       // Face ID did not recognise the person (and no passcode fallback was allowed)
    MYBU_UNAVAILABLE = 4,  // no Face ID, not enrolled, locked out or no passcode set, and no passcode fallback was allowed
    MYBU_REFUSED = 5       // the request was malformed, expired or already answered: nothing was asked
};
static inline int mybu_code_valid(int code) { return code >= MYBU_OK && code <= MYBU_REFUSED; }
static inline int mybu_kind_valid(int kind) { return kind == MYBU_KIND_CALLS || kind == MYBU_KIND_MESSAGES || kind == MYBU_KIND_ALBUM || kind == MYBU_KIND_DELETED; }

static inline void mybu_hex(const uint8_t *in, size_t n, char *out) { static const char d[] = "0123456789abcdef"; for (size_t i = 0; i < n; i++) { out[i*2] = d[in[i] >> 4]; out[i*2+1] = d[in[i] & 15]; } out[n*2] = 0; }
static inline int mybu_unhex(const char *in, size_t n, uint8_t *out) {
    for (size_t i = 0; i < n; i++) {
        int v[2];
        for (int j = 0; j < 2; j++) { char c = in[i*2+j]; v[j] = (c >= '0' && c <= '9') ? c - '0' : (c >= 'a' && c <= 'f') ? c - 'a' + 10 : -1; if (v[j] < 0) return 0; }
        out[i] = (uint8_t)(v[0] << 4 | v[1]);
    }
    return 1;
}
// The notification name both sides derive from R. R itself is never used as a name.
static inline void mybu_name(const uint8_t r[16], char out[64]) {
    mybu_sha s; uint8_t d[32]; char hex[25];
    mybu_sha_init(&s); mybu_sha_update(&s, "one-unlock-name-v1|", 19); mybu_sha_update(&s, r, 16); mybu_sha_final(&s, d);
    mybu_hex(d, 12, hex);
    snprintf(out, 64, "one.myxxdev.mybloxx.unlock.%s", hex);
}
static inline uint64_t mybu_pack(const uint8_t r[16], int kind, int code) {
    uint8_t msg[32], mac[32]; int n = snprintf((char *)msg, sizeof(msg), "one-unlock-v1|%c|%d", kind, code); uint64_t tag = 0;
    mybu_hmac(r, 16, msg, (size_t)n, mac);
    for (int i = 0; i < 7; i++) tag = (tag << 8) | mac[i];
    return (tag << 8) | (uint64_t)(code & 0xff);
}
// Returns the code when the state is a genuine answer to THIS request, otherwise 0. Compares in constant time.
static inline int mybu_verify(const uint8_t r[16], int kind, uint64_t state) {
    int code = (int)(state & 0xff);
    if (!mybu_kind_valid(kind) || !mybu_code_valid(code)) return 0;
    uint64_t want = mybu_pack(r, kind, code), diff = want ^ state;
    diff |= diff >> 32; diff |= diff >> 16; diff |= diff >> 8;
    return (diff & 0xff) == 0 ? code : 0;
}
// A request as the Unlock app receives it. fallback: the host's own "Allow Device Passcode" setting for this feature, passed along so the app obeys it.
typedef struct { uint8_t r[16]; int kind; long long expires; int fallback; char bundle[48]; } mybu_request;
static inline int mybu_host_bundle_ok(int kind, const char *bundle) {
    return kind == MYBU_KIND_CALLS ? strcmp(bundle, "com.apple.mobilephone") == 0 : kind == MYBU_KIND_MESSAGES ? strcmp(bundle, "com.apple.MobileSMS") == 0 :
           (kind == MYBU_KIND_ALBUM || kind == MYBU_KIND_DELETED) ? strcmp(bundle, "com.apple.mobileslideshow") == 0 : 0;
}
static inline void mybu_format_url(const uint8_t r[16], int kind, long long expires, int fallback, const char *bundle, char *out, size_t cap) {
    char hex[33]; mybu_hex(r, 16, hex);
    snprintf(out, cap, MYBU_SCHEME "://%c?r=%s&e=%lld&p=%d&b=%s", kind, hex, expires, fallback ? 1 : 0, bundle);
}
// query: the text after '?'. Strict: exactly these four keys plus b, each once, nothing else.
static inline int mybu_parse(int kind, const char *query, mybu_request *out) {
    int seen = 0; char copy[160];
    if (!mybu_kind_valid(kind) || !query || strlen(query) >= sizeof(copy)) return 0;
    strcpy(copy, query); memset(out, 0, sizeof(*out)); out->kind = kind; out->expires = -1; out->fallback = -1;
    for (char *save = NULL, *part = strtok_r(copy, "&", &save); part; part = strtok_r(NULL, "&", &save)) {
        char *eq = strchr(part, '='); if (!eq) return 0;
        *eq = 0; const char *key = part, *value = eq + 1;
        if (!strcmp(key, "r")) { if ((seen & 1) || strlen(value) != 32 || !mybu_unhex(value, 16, out->r)) return 0; seen |= 1; }
        else if (!strcmp(key, "e")) {
            char *end = NULL; long long v; if ((seen & 2) || !*value) return 0;
            for (const char *c = value; *c; c++) if (*c < '0' || *c > '9') return 0;
            v = strtoll(value, &end, 10); if (*end || v <= 0) return 0; out->expires = v; seen |= 2;
        }
        else if (!strcmp(key, "p")) { if ((seen & 4) || (strcmp(value, "0") && strcmp(value, "1"))) return 0; out->fallback = value[0] == '1'; seen |= 4; }
        else if (!strcmp(key, "b")) { if ((seen & 8) || !*value || strlen(value) >= sizeof(out->bundle)) return 0; strcpy(out->bundle, value); seen |= 8; }
        else return 0;
    }
    return seen == 15 && mybu_host_bundle_ok(kind, out->bundle);
}
// Fresh means: not expired, and not further in the future than one lifetime (a hand-made far-future expiry is refused).
static inline int mybu_fresh(long long now, long long expires) { return expires > now && expires - now <= MYBU_LIFETIME_SECONDS + 2; }

// Replay guard for the Unlock app: it remembers the last requests it answered, so one URL cannot be used twice.
#define MYBU_SEEN 16
typedef struct { uint8_t r[MYBU_SEEN][16]; int next, count; } mybu_seen;
static inline int mybu_seen_contains(const mybu_seen *s, const uint8_t r[16]) { for (int i = 0; i < s->count; i++) if (!memcmp(s->r[i], r, 16)) return 1; return 0; }
static inline void mybu_seen_add(mybu_seen *s, const uint8_t r[16]) { memcpy(s->r[s->next], r, 16); s->next = (s->next + 1) % MYBU_SEEN; if (s->count < MYBU_SEEN) s->count++; }

// ---- what to do with a LocalAuthentication outcome -----------------------------------------------------------------------------------------------
// LAError codes, as plain integers so this file needs no Apple headers.
enum { MYBU_LA_AUTH_FAILED = -1, MYBU_LA_USER_CANCEL = -2, MYBU_LA_USER_FALLBACK = -3, MYBU_LA_SYSTEM_CANCEL = -4, MYBU_LA_PASSCODE_NOT_SET = -5,
       MYBU_LA_BIO_NOT_AVAILABLE = -6, MYBU_LA_BIO_NOT_ENROLLED = -7, MYBU_LA_BIO_LOCKOUT = -8, MYBU_LA_APP_CANCEL = -9, MYBU_LA_INVALID_CONTEXT = -10,
       MYBU_LA_NOT_INTERACTIVE = -1004 };
enum { MYBU_STEP_PASSCODE = 100 };   // run the device-passcode evaluation next (only ever returned when the host allowed it)
// After the biometrics-only attempt FAILED with laCode: the result code to report, or MYBU_STEP_PASSCODE.
static inline int mybu_after_biometrics(int laCode, int fallbackAllowed) {
    switch (laCode) {
        case MYBU_LA_USER_CANCEL: case MYBU_LA_SYSTEM_CANCEL: case MYBU_LA_APP_CANCEL: case MYBU_LA_INVALID_CONTEXT:
            return MYBU_CANCELLED;  // cancellation leaves it locked regardless of the setting
        case MYBU_LA_USER_FALLBACK: case MYBU_LA_BIO_NOT_AVAILABLE: case MYBU_LA_BIO_NOT_ENROLLED: case MYBU_LA_BIO_LOCKOUT:
            return fallbackAllowed ? MYBU_STEP_PASSCODE : (laCode == MYBU_LA_USER_FALLBACK ? MYBU_FAILED : MYBU_UNAVAILABLE);
        case MYBU_LA_PASSCODE_NOT_SET: case MYBU_LA_NOT_INTERACTIVE:
            return MYBU_UNAVAILABLE;
        default:
            return MYBU_FAILED;     // not recognised: stays locked, never falls back on its own
    }
}
// The passcode evaluation's outcome (success or an LAError code).
static inline int mybu_after_passcode(int success, int laCode) {
    if (success) return MYBU_OK;
    return (laCode == MYBU_LA_USER_CANCEL || laCode == MYBU_LA_SYSTEM_CANCEL || laCode == MYBU_LA_APP_CANCEL) ? MYBU_CANCELLED : MYBU_FAILED;
}
// Host side, no companion could be reached at all (launch failed): the only thing that may still unlock is the in-host passcode check, and only when allowed.
static inline int mybu_host_fallback_allowed(int launched, int fallbackAllowed) { return !launched && fallbackAllowed; }
// Short names for diagnostics (no data from calls or messages is ever involved).
static inline const char *mybu_code_name(int code) {
    switch (code) { case MYBU_OK: return "ok"; case MYBU_CANCELLED: return "cancelled"; case MYBU_FAILED: return "face-id-failed"; case MYBU_UNAVAILABLE: return "face-id-unavailable"; case MYBU_REFUSED: return "request-refused"; default: return "unknown"; }
}
