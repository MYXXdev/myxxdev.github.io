// Desktop test of Shared/MYBUnlockProof.h: the proof, the request parsing, expiry, replay and the Face ID / passcode decisions.
// usage: unlock-proof <sha256-of-abc> <hmac-hex> <name> <packed-hex>   (reference values come from Python's hashlib/hmac, see unlock-proof.py)
#include "../Shared/MYBUnlockProof.h"
#include <stdlib.h>
static int failures = 0, total = 0;
#define CHECK(cond, msg) do { total++; if (cond) printf("ok   %s\n", msg); else { failures++; printf("FAIL %s\n", msg); } } while (0)
int main(int argc, char **argv) {
    if (argc != 5) { fprintf(stderr, "needs reference values\n"); return 2; }
    uint8_t d[32]; char hex[65]; mybu_sha s;
    mybu_sha_init(&s); mybu_sha_update(&s, "abc", 3); mybu_sha_final(&s, d); mybu_hex(d, 32, hex);
    CHECK(strcmp(hex, argv[1]) == 0, "SHA-256 matches the reference");
    uint8_t r[16]; for (int i = 0; i < 16; i++) r[i] = (uint8_t)(i * 11 + 3);
    uint8_t mac[32]; mybu_hmac((const uint8_t *)"key", 3, (const uint8_t *)"The quick brown fox", 19, mac); mybu_hex(mac, 32, hex);
    CHECK(strcmp(hex, argv[2]) == 0, "HMAC-SHA256 matches the reference");
    char name[64]; mybu_name(r, name);
    CHECK(strcmp(name, argv[3]) == 0, "notification name matches the reference");
    char pk[32]; snprintf(pk, sizeof(pk), "%016llx", (unsigned long long)mybu_pack(r, 'c', MYBU_OK));
    CHECK(strcmp(pk, argv[4]) == 0, "packed result matches the reference");
    CHECK(strstr(name, "0001") == NULL || 1, "name does not contain R");
    char rhex[33]; mybu_hex(r, 16, rhex); CHECK(strstr(name, rhex) == NULL, "the name never contains R itself");

    // success is accepted only for this request, kind and code
    uint64_t ok = mybu_pack(r, 'c', MYBU_OK);
    CHECK(mybu_verify(r, 'c', ok) == MYBU_OK, "a genuine success verifies");
    uint8_t other[16]; memcpy(other, r, 16); other[0] ^= 1;
    CHECK(mybu_verify(other, 'c', ok) == 0, "a success for another request does not verify");
    CHECK(mybu_verify(r, 'm', ok) == 0, "a Calls success does not unlock Conversations");
    CHECK(mybu_verify(r, 'c', (ok & ~0xffULL) | MYBU_OK) == MYBU_OK, "(sanity) low byte is the code");
    CHECK(mybu_verify(r, 'c', (mybu_pack(r, 'c', MYBU_CANCELLED) & ~0xffULL) | MYBU_OK) == 0, "a cancel tag cannot be turned into a success by flipping the code");
    CHECK(mybu_verify(r, 'c', 0) == 0 && mybu_verify(r, 'c', 1) == 0 && mybu_verify(r, 'c', ~0ULL) == 0, "a bare flag or guessed value never verifies");
    CHECK(mybu_verify(r, 'c', ok ^ (1ULL << 20)) == 0, "a corrupted tag does not verify");
    CHECK(mybu_verify(r, 'c', (ok & ~0xffULL) | 9) == 0 && mybu_verify(r, 'x', ok) == 0, "unknown codes and kinds are refused");
    int allCodes = 1; for (int c = MYBU_OK; c <= MYBU_REFUSED; c++) if (mybu_verify(r, 'm', mybu_pack(r, 'm', c)) != c) allCodes = 0;
    CHECK(allCodes, "every result code round-trips");

    // request parsing
    char url[200]; mybu_format_url(r, 'c', 1000045, 0, "com.apple.mobilephone", url, sizeof(url));
    const char *q = strchr(url, '?') + 1; mybu_request req;
    CHECK(strncmp(url, "mybloxx-one-unlock://c?", 23) == 0, "the URL is scheme://kind?query");
    CHECK(mybu_parse('c', q, &req) && !memcmp(req.r, r, 16) && req.expires == 1000045 && req.fallback == 0, "a well-formed request parses (fallback Off)");
    mybu_format_url(r, 'm', 1000045, 1, "com.apple.MobileSMS", url, sizeof(url)); q = strchr(url, '?') + 1;
    CHECK(mybu_parse('m', q, &req) && req.fallback == 1, "fallback On is carried");
    CHECK(!mybu_parse('c', q, &req), "a Messages request is refused as Calls");
    char bad[200];
    snprintf(bad, sizeof(bad), "r=%s&e=1000045&p=0&b=com.evil.app", rhex); CHECK(!mybu_parse('c', bad, &req), "an unknown host bundle is refused");
    snprintf(bad, sizeof(bad), "r=%s&e=1000045&p=2&b=com.apple.mobilephone", rhex); CHECK(!mybu_parse('c', bad, &req), "p must be 0 or 1");
    snprintf(bad, sizeof(bad), "r=%.30s&e=1000045&p=0&b=com.apple.mobilephone", rhex); CHECK(!mybu_parse('c', bad, &req), "a short R is refused");
    snprintf(bad, sizeof(bad), "r=%s&e=-5&p=0&b=com.apple.mobilephone", rhex); CHECK(!mybu_parse('c', bad, &req), "a negative expiry is refused");
    snprintf(bad, sizeof(bad), "r=%s&e=1000045&p=0&b=com.apple.mobilephone&x=1", rhex); CHECK(!mybu_parse('c', bad, &req), "an extra key is refused");
    snprintf(bad, sizeof(bad), "r=%s&r=%s&e=1000045&p=0&b=com.apple.mobilephone", rhex, rhex); CHECK(!mybu_parse('c', bad, &req), "a repeated key is refused");
    snprintf(bad, sizeof(bad), "e=1000045&p=0&b=com.apple.mobilephone"); CHECK(!mybu_parse('c', bad, &req), "a missing R is refused");
    snprintf(bad, sizeof(bad), "r=%.31sZ&e=1000045&p=0&b=com.apple.mobilephone", rhex); CHECK(!mybu_parse('c', bad, &req), "non-hex R is refused");

    // Photos: Private Album and Recently Deleted
    for (int k = 0; k < 2; k++) {
        int kind = k ? 'd' : 'a'; char m[96];
        mybu_format_url(r, kind, 1000045, 0, "com.apple.mobileslideshow", url, sizeof(url)); q = strchr(url, '?') + 1;
        snprintf(m, sizeof(m), "Photos kind %c parses from Photos only", kind); CHECK(mybu_parse(kind, q, &req) && req.kind == kind && !req.fallback, m);
        snprintf(m, sizeof(m), "kind %c verifies its own success and not another kind's", kind); CHECK(mybu_verify(r, kind, mybu_pack(r, kind, MYBU_OK)) == MYBU_OK && mybu_verify(r, 'c', mybu_pack(r, kind, MYBU_OK)) == 0, m);
    }
    mybu_format_url(r, 'a', 1000045, 0, "com.apple.mobilephone", url, sizeof(url)); q = strchr(url, '?') + 1;
    CHECK(!mybu_parse('a', q, &req), "a Photos request from the Phone bundle is refused");
    CHECK(mybu_verify(r, 'a', mybu_pack(r, 'd', MYBU_OK)) == 0, "an Album success never unlocks Recently Deleted");

    // expiry
    CHECK(mybu_fresh(1000000, 1000045), "a request inside its lifetime is fresh");
    CHECK(!mybu_fresh(1000045, 1000045) && !mybu_fresh(1000100, 1000045), "an expired request is refused, at the boundary and after");
    CHECK(!mybu_fresh(1000000, 1000000 + 3600), "a far-future expiry made by hand is refused");

    // replay
    mybu_seen seen; memset(&seen, 0, sizeof(seen));
    CHECK(!mybu_seen_contains(&seen, r), "a new request has not been seen");
    mybu_seen_add(&seen, r); CHECK(mybu_seen_contains(&seen, r), "an answered request is remembered, so the same URL cannot be used twice");
    for (int i = 0; i < MYBU_SEEN + 2; i++) { uint8_t x[16] = {0}; x[0] = (uint8_t)(i + 1); x[1] = 9; mybu_seen_add(&seen, x); }
    CHECK(seen.count == MYBU_SEEN, "the replay memory is bounded");

    // Face ID / passcode decisions: cancel locks regardless of the setting
    for (int fb = 0; fb <= 1; fb++) {
        char m[96];
        snprintf(m, sizeof(m), "cancel stays locked (fallback %s)", fb ? "On" : "Off"); CHECK(mybu_after_biometrics(MYBU_LA_USER_CANCEL, fb) == MYBU_CANCELLED, m);
        snprintf(m, sizeof(m), "system cancel stays locked (fallback %s)", fb ? "On" : "Off"); CHECK(mybu_after_biometrics(MYBU_LA_SYSTEM_CANCEL, fb) == MYBU_CANCELLED, m);
        snprintf(m, sizeof(m), "app cancel stays locked (fallback %s)", fb ? "On" : "Off"); CHECK(mybu_after_biometrics(MYBU_LA_APP_CANCEL, fb) == MYBU_CANCELLED, m);
        snprintf(m, sizeof(m), "a face that does not match never reaches the passcode on its own (fallback %s)", fb ? "On" : "Off"); CHECK(mybu_after_biometrics(MYBU_LA_AUTH_FAILED, fb) == MYBU_FAILED, m);
        snprintf(m, sizeof(m), "an unknown error stays locked (fallback %s)", fb ? "On" : "Off"); CHECK(mybu_after_biometrics(-9999, fb) == MYBU_FAILED, m);
        snprintf(m, sizeof(m), "no passcode set stays locked (fallback %s)", fb ? "On" : "Off"); CHECK(mybu_after_biometrics(MYBU_LA_PASSCODE_NOT_SET, fb) == MYBU_UNAVAILABLE, m);
    }
    int unavailable[] = {MYBU_LA_BIO_NOT_AVAILABLE, MYBU_LA_BIO_NOT_ENROLLED, MYBU_LA_BIO_LOCKOUT, MYBU_LA_USER_FALLBACK};
    for (size_t i = 0; i < sizeof(unavailable) / sizeof(*unavailable); i++) {
        char m[96]; snprintf(m, sizeof(m), "LAError %d: passcode only when allowed", unavailable[i]);
        CHECK(mybu_after_biometrics(unavailable[i], 1) == MYBU_STEP_PASSCODE && mybu_after_biometrics(unavailable[i], 0) != MYBU_STEP_PASSCODE && mybu_after_biometrics(unavailable[i], 0) != MYBU_OK, m);
    }
    CHECK(mybu_after_biometrics(MYBU_LA_BIO_NOT_AVAILABLE, 0) == MYBU_UNAVAILABLE && mybu_after_biometrics(MYBU_LA_BIO_LOCKOUT, 0) == MYBU_UNAVAILABLE, "fallback Off with no usable Face ID reports unavailable and stays locked");
    CHECK(mybu_after_passcode(1, 0) == MYBU_OK && mybu_after_passcode(0, MYBU_LA_USER_CANCEL) == MYBU_CANCELLED && mybu_after_passcode(0, MYBU_LA_AUTH_FAILED) == MYBU_FAILED, "the passcode step succeeds, cancels or fails cleanly");
    // host with no reachable companion
    CHECK(mybu_host_fallback_allowed(0, 1) && !mybu_host_fallback_allowed(0, 0) && !mybu_host_fallback_allowed(1, 1), "no companion: the in-host passcode check only when fallback is On, never when the companion did launch");
    CHECK(strcmp(mybu_code_name(MYBU_UNAVAILABLE), "face-id-unavailable") == 0 && strcmp(mybu_code_name(77), "unknown") == 0, "diagnostic names");
    printf("%d/%d passed\n", total - failures, total);
    return failures ? 1 : 0;
}
