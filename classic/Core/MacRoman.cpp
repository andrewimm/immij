#include "MacRoman.h"
#include <string.h>

namespace immij {

// Mac OS Roman bytes 128 to 255 as UTF-8, as Apple's converter (and so the Swift core) reads them.
// Generated from classic/Tests/fixtures/macroman.txt, which the Swift core writes.
static const char *const kHigh[128] = {
    "\xc3\x84", "\xc3\x85", "\xc3\x87", "\xc3\x89",
    "\xc3\x91", "\xc3\x96", "\xc3\x9c", "\xc3\xa1",
    "\xc3\xa0", "\xc3\xa2", "\xc3\xa4", "\xc3\xa3",
    "\xc3\xa5", "\xc3\xa7", "\xc3\xa9", "\xc3\xa8",
    "\xc3\xaa", "\xc3\xab", "\xc3\xad", "\xc3\xac",
    "\xc3\xae", "\xc3\xaf", "\xc3\xb1", "\xc3\xb3",
    "\xc3\xb2", "\xc3\xb4", "\xc3\xb6", "\xc3\xb5",
    "\xc3\xba", "\xc3\xb9", "\xc3\xbb", "\xc3\xbc",
    "\xe2\x80\xa0", "\xc2\xb0", "\xc2\xa2", "\xc2\xa3",
    "\xc2\xa7", "\xe2\x80\xa2", "\xc2\xb6", "\xc3\x9f",
    "\xc2\xae", "\xc2\xa9", "\xe2\x84\xa2", "\xc2\xb4",
    "\xc2\xa8", "\xe2\x89\xa0", "\xc3\x86", "\xc3\x98",
    "\xe2\x88\x9e", "\xc2\xb1", "\xe2\x89\xa4", "\xe2\x89\xa5",
    "\xc2\xa5", "\xc2\xb5", "\xe2\x88\x82", "\xe2\x88\x91",
    "\xe2\x88\x8f", "\xcf\x80", "\xe2\x88\xab", "\xc2\xaa",
    "\xc2\xba", "\xce\xa9", "\xc3\xa6", "\xc3\xb8",
    "\xc2\xbf", "\xc2\xa1", "\xc2\xac", "\xe2\x88\x9a",
    "\xc6\x92", "\xe2\x89\x88", "\xe2\x88\x86", "\xc2\xab",
    "\xc2\xbb", "\xe2\x80\xa6", "\xc2\xa0", "\xc3\x80",
    "\xc3\x83", "\xc3\x95", "\xc5\x92", "\xc5\x93",
    "\xe2\x80\x93", "\xe2\x80\x94", "\xe2\x80\x9c", "\xe2\x80\x9d",
    "\xe2\x80\x98", "\xe2\x80\x99", "\xc3\xb7", "\xe2\x97\x8a",
    "\xc3\xbf", "\xc5\xb8", "\xe2\x81\x84", "\xe2\x82\xac",
    "\xe2\x80\xb9", "\xe2\x80\xba", "\xef\xac\x81", "\xef\xac\x82",
    "\xe2\x80\xa1", "\xc2\xb7", "\xe2\x80\x9a", "\xe2\x80\x9e",
    "\xe2\x80\xb0", "\xc3\x82", "\xc3\x8a", "\xc3\x81",
    "\xc3\x8b", "\xc3\x88", "\xc3\x8d", "\xc3\x8e",
    "\xc3\x8f", "\xc3\x8c", "\xc3\x93", "\xc3\x94",
    "\xef\xa3\xbf", "\xc3\x92", "\xc3\x9a", "\xc3\x9b",
    "\xc3\x99", "\xc4\xb1", "\xcb\x86", "\xcb\x9c",
    "\xc2\xaf", "\xcb\x98", "\xcb\x99", "\xcb\x9a",
    "\xc2\xb8", "\xcb\x9d", "\xcb\x9b", "\xcb\x87",
};

Bytes UTF8FromMacRoman(const Bytes &macRoman) {
    Bytes out;
    for (uint8_t b : macRoman) {
        if (b < 128) {
            out.push_back(b);
        } else {
            const char *s = kHigh[b - 128];
            out.insert(out.end(), s, s + strlen(s));
        }
    }
    return out;
}

/// The code point starting at `p`, moving past it; -1 for a byte that doesn't start valid UTF-8.
static long NextCodePoint(const uint8_t *&p, const uint8_t *end) {
    uint8_t c = *p++;
    if (c < 0x80) return c;
    int extra = c >= 0xF0 && c <= 0xF4 ? 3 : c >= 0xE0 ? (c <= 0xEF ? 2 : -1) : c >= 0xC2 ? 1 : -1;
    if (extra < 0 || end - p < extra) return -1;
    long v = c & (0x3F >> extra);
    for (int i = 0; i < extra; i++) {
        if ((p[i] & 0xC0) != 0x80) return -1;
        v = (v << 6) | (p[i] & 0x3F);
    }
    static const long least[4] = {0, 0x80, 0x800, 0x10000};
    if (v < least[extra] || v > 0x10FFFF || (v >= 0xD800 && v <= 0xDFFF)) return -1;
    p += extra;
    return v;
}

static long CodePointOf(const char *utf8) {
    const uint8_t *p = (const uint8_t *)utf8;
    return NextCodePoint(p, p + strlen(utf8));
}

Bytes MacRomanFromUTF8(const Bytes &utf8) {
    Bytes out;
    const uint8_t *p = utf8.data(), *end = p + utf8.size();
    while (p < end && out.size() < 255) {
        long v = NextCodePoint(p, end);
        uint8_t b = '?';
        if (v >= 0 && v < 0x80) b = (uint8_t)v;
        else if (v == 0x2126) b = 0xBD;  // OHM SIGN, which Mac OS Roman shares with Omega
        else
            for (int i = 0; i < 128; i++)
                if (CodePointOf(kHigh[i]) == v) b = (uint8_t)(0x80 + i);
        out.push_back(b);
    }
    return out;
}

}  // namespace immij
