#include "Export.h"
#include <stdio.h>
#include <string.h>

namespace immij {

Image Flattened(const Document &doc, int frame) {
    Image p;
    p.width = doc.width, p.height = doc.height;
    p.pixels.resize((size_t)doc.width * doc.height);
    doc.Flatten(frame, p.pixels.data());
    return p;
}

Image Scaled(const Image &p, int factor) {
    if (factor <= 1) return p;
    Image out;
    out.width = p.width * factor, out.height = p.height * factor;
    out.pixels.resize((size_t)out.width * out.height);
    uint8_t *o = out.pixels.data();
    for (int y = 0; y < p.height; y++) {
        uint8_t *row = o;
        for (int x = 0; x < p.width; x++) {
            memset(o, p.pixels[(size_t)y * p.width + x], factor);
            o += factor;
        }
        for (int k = 1; k < factor; k++, o += out.width) memcpy(o, row, out.width);
    }
    return out;
}

// MARK: Checksums and DEFLATE

uint32_t CRC32(const uint8_t *data, size_t length) {
    static uint32_t table[256];
    static bool made;
    if (!made) {
        for (uint32_t n = 0; n < 256; n++) {
            uint32_t c = n;
            for (int k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
            table[n] = c;
        }
        made = true;
    }
    uint32_t c = 0xFFFFFFFF;
    for (size_t i = 0; i < length; i++) c = table[(c ^ data[i]) & 0xFF] ^ (c >> 8);
    return ~c;
}

uint32_t Adler32(const uint8_t *data, size_t length) {
    uint32_t a = 1, b = 0;
    while (length) {
        // 5552 is the longest run that can't overflow before reducing.
        size_t n = length < 5552 ? length : 5552;
        length -= n;
        while (n--) a += *data++, b += a;
        a %= 65521, b %= 65521;
    }
    return b << 16 | a;
}

namespace {

/// DEFLATE packs bits from the least significant end; Huffman codes go most significant first.
struct BitWriter {
    Bytes &out;
    uint32_t acc = 0;
    int bits = 0;
    explicit BitWriter(Bytes &o) : out(o) {}
    void put(uint32_t v, int n) {
        acc |= v << bits;
        bits += n;
        while (bits >= 8) out.push_back((uint8_t)acc), acc >>= 8, bits -= 8;
    }
    void code(uint32_t c, int n) {
        uint32_t r = 0;
        for (int i = 0; i < n; i++) r = r << 1 | (c >> i & 1);
        put(r, n);
    }
    void flush() {
        if (bits) out.push_back((uint8_t)acc);
        acc = 0, bits = 0;
    }
};

const uint16_t kLengthBase[29] = {3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258};
const uint8_t kLengthExtra[29] = {0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0};
const uint16_t kDistanceBase[30] = {1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097,
                                    6145, 8193, 12289, 16385, 24577};
const uint8_t kDistanceExtra[30] = {0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13};

/// A symbol in the fixed literal/length code.
void Symbol(BitWriter &w, int s) {
    if (s < 144) w.code(0x30 + s, 8);
    else if (s < 256) w.code(0x190 + s - 144, 9);
    else if (s < 280) w.code(s - 256, 7);
    else w.code(0xC0 + s - 280, 8);
}

}  // namespace

Bytes Deflate(const uint8_t *data, size_t length) {
    Bytes out = {0x78, 0x9C};
    BitWriter w(out);
    w.put(1, 1);  // the last block
    w.put(1, 2);  // fixed Huffman codes
    const int kWindow = 32768, kHash = 1 << 14, kChain = 48;
    std::vector<int32_t> head(kHash, -1), prev(kWindow, -1);
    auto hash = [&](size_t i) { return (int)((data[i] << 10 ^ data[i + 1] << 5 ^ data[i + 2]) & (kHash - 1)); };
    auto insert = [&](size_t i) {
        if (i + 2 >= length) return;
        int h = hash(i);
        prev[i & (kWindow - 1)] = head[h];
        head[h] = (int32_t)i;
    };
    size_t i = 0;
    while (i < length) {
        int best = 0;
        size_t bestDistance = 0;
        if (i + 2 < length) {
            int32_t candidate = head[hash(i)];
            size_t limit = length - i < 258 ? length - i : 258;
            for (int chain = 0; candidate >= 0 && chain < kChain; chain++) {
                size_t d = i - (size_t)candidate;
                if (d > (size_t)kWindow - 1) break;
                const uint8_t *a = data + candidate, *b = data + i;
                if (a[best] == b[best]) {
                    size_t n = 0;
                    while (n < limit && a[n] == b[n]) n++;
                    if ((int)n > best) best = (int)n, bestDistance = d;
                    if (n == limit) break;
                }
                int32_t next = prev[candidate & (kWindow - 1)];
                if (next >= candidate) break;  // a slot reused by a later position
                candidate = next;
            }
        }
        if (best >= 3) {
            int l = 28;
            while (kLengthBase[l] > best) l--;
            Symbol(w, 257 + l);
            w.put(best - kLengthBase[l], kLengthExtra[l]);
            int d = 29;
            while (kDistanceBase[d] > bestDistance) d--;
            w.code(d, 5);
            w.put((uint32_t)(bestDistance - kDistanceBase[d]), kDistanceExtra[d]);
            for (int k = 0; k < best; k++) insert(i + k);
            i += best;
        } else {
            Symbol(w, data[i]);
            insert(i);
            i++;
        }
    }
    Symbol(w, 256);
    w.flush();
    uint32_t a = Adler32(data, length);
    out.push_back(a >> 24), out.push_back(a >> 16), out.push_back(a >> 8), out.push_back(a);
    return out;
}

// MARK: PNG

static void Put32(Bytes &out, uint32_t v) {
    out.push_back(v >> 24), out.push_back(v >> 16), out.push_back(v >> 8), out.push_back(v);
}
static void Put16(Bytes &out, uint16_t v) { out.push_back(v >> 8), out.push_back(v); }
static void Put16LE(Bytes &out, uint16_t v) { out.push_back(v), out.push_back(v >> 8); }
static void Append(Bytes &out, const char *s) { out.insert(out.end(), s, s + strlen(s)); }

static void Chunk(Bytes &out, const char *type, const Bytes &data) {
    Put32(out, (uint32_t)data.size());
    size_t start = out.size();
    out.insert(out.end(), type, type + 4);
    out.insert(out.end(), data.begin(), data.end());
    Put32(out, CRC32(&out[start], out.size() - start));
}

static const uint8_t kSignature[8] = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A};

static int BitDepth(size_t colors) { return colors <= 2 ? 1 : colors <= 4 ? 2 : colors <= 16 ? 4 : 8; }

/// Filter 0 on every row, the pixels packed `depth` bits each.
static Bytes Scanlines(const Image &p, int depth) {
    Bytes out;
    out.reserve(((size_t)p.width * depth / 8 + 2) * p.height);
    for (int y = 0; y < p.height; y++) {
        out.push_back(0);
        const uint8_t *row = &p.pixels[(size_t)y * p.width];
        if (depth == 8) {
            out.insert(out.end(), row, row + p.width);
            continue;
        }
        int acc = 0, bits = 0;
        for (int x = 0; x < p.width; x++) {
            acc = acc << depth | row[x];
            bits += depth;
            if (bits == 8) out.push_back((uint8_t)acc), acc = 0, bits = 0;
        }
        if (bits) out.push_back((uint8_t)(acc << (8 - bits)));
    }
    return out;
}

static Bytes Header(int width, int height, const std::vector<Color> &colors, bool transparent, int depth) {
    Bytes out(kSignature, kSignature + 8), ihdr;
    Put32(ihdr, width), Put32(ihdr, height);
    ihdr.push_back(depth), ihdr.push_back(3), ihdr.push_back(0), ihdr.push_back(0), ihdr.push_back(0);
    Chunk(out, "IHDR", ihdr);
    Chunk(out, "sRGB", Bytes{0});
    Bytes plte;
    for (const Color &c : colors) plte.push_back(c.r), plte.push_back(c.g), plte.push_back(c.b);
    Chunk(out, "PLTE", plte);
    if (transparent) Chunk(out, "tRNS", Bytes{0});
    return out;
}

Bytes IndexedPNG(const Image &p, const std::vector<Color> &colors, bool transparent) {
    int depth = BitDepth(colors.size());
    Bytes out = Header(p.width, p.height, colors, transparent, depth);
    Bytes rows = Scanlines(p, depth);
    Chunk(out, "IDAT", Deflate(rows.data(), rows.size()));
    Chunk(out, "IEND", Bytes());
    return out;
}

Bytes AnimatedPNG(const std::vector<Image> &frames, const std::vector<int> &ms, const std::vector<Color> &colors, bool transparent) {
    int depth = BitDepth(colors.size()), w = frames[0].width, h = frames[0].height;
    Bytes out = Header(w, h, colors, transparent, depth), actl;
    Put32(actl, (uint32_t)frames.size()), Put32(actl, 0);
    Chunk(out, "acTL", actl);
    uint32_t sequence = 0;
    for (size_t i = 0; i < frames.size(); i++) {
        Bytes fctl;
        Put32(fctl, sequence++);
        Put32(fctl, w), Put32(fctl, h), Put32(fctl, 0), Put32(fctl, 0);
        Put16(fctl, (uint16_t)(ms[i] < 0 ? 0 : ms[i] > 65535 ? 65535 : ms[i])), Put16(fctl, 1000);
        fctl.push_back(0), fctl.push_back(0);  // no disposal, replace: every frame is whole
        Chunk(out, "fcTL", fctl);
        Bytes rows = Scanlines(frames[i], depth), data = Deflate(rows.data(), rows.size());
        if (i == 0) {
            Chunk(out, "IDAT", data);
        } else {
            Bytes fdat;
            Put32(fdat, sequence++);
            fdat.insert(fdat.end(), data.begin(), data.end());
            Chunk(out, "fdAT", fdat);
        }
    }
    Chunk(out, "IEND", Bytes());
    return out;
}

// MARK: LZW, for GIF and TIFF

namespace {

/// Prefix code and next byte to code, by open addressing: 4096 codes fit with room to spare.
struct CodeTable {
    enum { kSize = 8192 };
    int32_t keys[kSize];
    int16_t codes[kSize];
    CodeTable() { clear(); }
    void clear() { memset(keys, 0xFF, sizeof keys); }
    static int slot(int32_t key) { return (int)(((uint32_t)key * 2654435761u) >> 19) & (kSize - 1); }
    int find(int32_t key) const {
        for (int s = slot(key);; s = (s + 1) & (kSize - 1)) {
            if (keys[s] == key) return codes[s];
            if (keys[s] < 0) return -1;
        }
    }
    void add(int32_t key, int code) {
        int s = slot(key);
        while (keys[s] >= 0) s = (s + 1) & (kSize - 1);
        keys[s] = key, codes[s] = (int16_t)code;
    }
};

}  // namespace

/// GIF's LZW, exactly as the Swift encoder: codes least significant bit first.
static Bytes GIFLZW(const Bytes &pixels, int minCodeSize) {
    int clear = 1 << minCodeSize, end = clear + 1;
    Bytes out;
    uint32_t acc = 0;
    int accBits = 0, codeSize = minCodeSize + 1, next = end + 1;
    std::vector<CodeTable> holder(1);
    CodeTable &table = holder[0];
    auto emit = [&](int code) {
        acc |= (uint32_t)code << accBits;
        accBits += codeSize;
        while (accBits >= 8) out.push_back((uint8_t)acc), acc >>= 8, accBits -= 8;
    };
    emit(clear);
    int prefix = pixels[0];
    for (size_t i = 1; i < pixels.size(); i++) {
        int p = pixels[i];
        int32_t key = prefix << 8 | p;
        int code = table.find(key);
        if (code >= 0) {
            prefix = code;
            continue;
        }
        emit(prefix);
        if (next < 4096) {
            table.add(key, next);
            if (next == 1 << codeSize) codeSize++;
            next++;
        } else {
            emit(clear);
            table.clear();
            next = end + 1;
            codeSize = minCodeSize + 1;
        }
        prefix = p;
    }
    emit(prefix);
    // The decoder adds one more entry after that code and may widen before reading the end.
    if (next == 1 << codeSize && codeSize < 12) codeSize++;
    emit(end);
    if (accBits > 0) out.push_back((uint8_t)acc);
    return out;
}

Bytes AnimatedGIF(const std::vector<Image> &frames, const std::vector<int> &ms, const std::vector<Color> &colors, bool transparent) {
    int w = frames[0].width, h = frames[0].height, bits = 1;
    while ((1u << bits) < colors.size()) bits++;
    Bytes out;
    Append(out, "GIF89a");
    Put16LE(out, w), Put16LE(out, h);
    out.push_back(0xF0 | (bits - 1)), out.push_back(0), out.push_back(0);
    for (int i = 0; i < 1 << bits; i++) {
        Color c = i < (int)colors.size() ? colors[i] : Color{0, 0, 0};
        out.push_back(c.r), out.push_back(c.g), out.push_back(c.b);
    }
    if (frames.size() > 1) {
        const uint8_t loop[] = {0x21, 0xFF, 11, 'N', 'E', 'T', 'S', 'C', 'A', 'P', 'E', '2', '.', '0', 3, 1, 0, 0, 0};
        out.insert(out.end(), loop, loop + sizeof loop);
    }
    for (size_t f = 0; f < frames.size(); f++) {
        // Dispose to background so see-through pixels don't show the frame before.
        uint8_t flags = transparent ? (2 << 2 | 1) : (1 << 2);
        // Viewers treat delays under 2 cs as slow; 2 is the fastest honest value.
        int cs = (ms[f] + 5) / 10;
        cs = cs < 2 ? 2 : cs > 65535 ? 65535 : cs;
        out.push_back(0x21), out.push_back(0xF9), out.push_back(4), out.push_back(flags);
        Put16LE(out, (uint16_t)cs);
        out.push_back(0), out.push_back(0);
        out.push_back(0x2C), out.push_back(0), out.push_back(0), out.push_back(0), out.push_back(0);
        Put16LE(out, w), Put16LE(out, h);
        out.push_back(0);
        int minCode = bits < 2 ? 2 : bits;
        out.push_back(minCode);
        Bytes data = GIFLZW(frames[f].pixels, minCode);
        for (size_t start = 0; start < data.size(); start += 255) {
            size_t n = data.size() - start < 255 ? data.size() - start : 255;
            out.push_back((uint8_t)n);
            out.insert(out.end(), data.begin() + start, data.begin() + start + n);
        }
        out.push_back(0);
    }
    out.push_back(0x3B);
    return out;
}

// MARK: True color

Bytes RGBA(const Image &p, const std::vector<Color> &colors, bool transparent) {
    Bytes out;
    out.reserve(p.pixels.size() * 4);
    for (uint8_t v : p.pixels) {
        if (v == 0 && transparent) {
            out.push_back(0), out.push_back(0), out.push_back(0), out.push_back(0);
            continue;
        }
        Color c = v < colors.size() ? colors[v] : Color{255, 0, 255};
        out.push_back(c.r), out.push_back(c.g), out.push_back(c.b), out.push_back(255);
    }
    return out;
}

Bytes TrueColorPNG(const Image &p, const std::vector<Color> &colors, bool transparent) {
    Bytes out(kSignature, kSignature + 8), ihdr;
    Put32(ihdr, p.width), Put32(ihdr, p.height);
    ihdr.push_back(8), ihdr.push_back(6), ihdr.push_back(0), ihdr.push_back(0), ihdr.push_back(0);
    Chunk(out, "IHDR", ihdr);
    Chunk(out, "sRGB", Bytes{0});
    Bytes rgba = RGBA(p, colors, transparent), rows;
    rows.reserve(rgba.size() + p.height);
    for (int y = 0; y < p.height; y++) {
        rows.push_back(0);
        rows.insert(rows.end(), rgba.begin() + (size_t)y * p.width * 4, rgba.begin() + (size_t)(y + 1) * p.width * 4);
    }
    Chunk(out, "IDAT", Deflate(rows.data(), rows.size()));
    Chunk(out, "IEND", Bytes());
    return out;
}

/// TIFF's LZW: codes most significant bit first, widening one code early, as libtiff writes it.
static Bytes TIFFLZW(const Bytes &data) {
    enum { kClear = 256, kEnd = 257, kFirst = 258 };
    Bytes out;
    uint32_t acc = 0;
    int accBits = 0, bits = 9, next = kFirst;
    std::vector<CodeTable> holder(1);
    CodeTable &table = holder[0];
    auto emit = [&](int code) {
        acc = acc << bits | code;
        accBits += bits;
        while (accBits >= 8) out.push_back((uint8_t)(acc >> (accBits - 8))), accBits -= 8;
    };
    auto added = [&]() {
        next++;
        if (next == 4094) {
            emit(kClear);
            table.clear();
            next = kFirst, bits = 9;
        } else if (next > (1 << bits) - 1) {
            bits++;
        }
    };
    emit(kClear);
    if (data.empty()) {
        emit(kEnd);
    } else {
        int prefix = data[0];
        for (size_t i = 1; i < data.size(); i++) {
            int32_t key = prefix << 8 | data[i];
            int code = table.find(key);
            if (code >= 0) {
                prefix = code;
                continue;
            }
            emit(prefix);
            table.add(key, next);
            added();
            prefix = data[i];
        }
        emit(prefix);
        added();
        emit(kEnd);
    }
    if (accBits > 0) out.push_back((uint8_t)(acc << (8 - accBits)));
    return out;
}

Bytes TrueColorTIFF(const Image &p, const std::vector<Color> &colors, bool transparent) {
    Bytes strip = TIFFLZW(RGBA(p, colors, transparent));
    Bytes out = {'M', 'M', 0, 42};
    uint32_t ifd = 8 + (uint32_t)strip.size();
    ifd += ifd & 1;  // the directory starts on a word
    Put32(out, ifd);
    out.insert(out.end(), strip.begin(), strip.end());
    if (out.size() & 1) out.push_back(0);
    const int kEntries = 11;
    uint32_t bitsAt = ifd + 2 + kEntries * 12 + 4;
    Put16(out, kEntries);
    auto entry = [&](uint16_t tag, uint16_t type, uint32_t count, uint32_t value) {
        Put16(out, tag), Put16(out, type), Put32(out, count);
        Put32(out, type == 3 && count == 1 ? value << 16 : value);  // a SHORT sits in the first half
    };
    entry(256, 4, 1, p.width);          // ImageWidth
    entry(257, 4, 1, p.height);         // ImageLength
    entry(258, 3, 4, bitsAt);           // BitsPerSample, 8 each
    entry(259, 3, 1, 5);                // Compression: LZW
    entry(262, 3, 1, 2);                // PhotometricInterpretation: RGB
    entry(273, 4, 1, 8);                // StripOffsets
    entry(277, 3, 1, 4);                // SamplesPerPixel
    entry(278, 4, 1, p.height);         // RowsPerStrip: one strip
    entry(279, 4, 1, (uint32_t)strip.size());  // StripByteCounts
    entry(284, 3, 1, 1);                // PlanarConfiguration: interleaved
    entry(338, 3, 1, 2);                // ExtraSamples: unassociated alpha
    Put32(out, 0);
    for (int i = 0; i < 4; i++) Put16(out, 8);
    return out;
}

// MARK: Spritesheets

static int SheetColumns(int count, const SheetOptions &o) {
    if (o.layout == kSheetHorizontal) return count;
    if (o.layout == kSheetVertical) return 1;
    int c = o.columns < 1 ? 1 : o.columns;
    return c < count ? c : count;
}

static void SheetSize(const Document &doc, const SheetOptions &o, int &w, int &h) {
    int count = (int)doc.frames.size(), cols = SheetColumns(count, o), rows = (count + cols - 1) / cols;
    w = 2 * o.margin + cols * doc.width + (cols - 1) * o.spacing;
    h = 2 * o.margin + rows * doc.height + (rows - 1) * o.spacing;
}

/// Where frame `i` goes on the sheet.
static void SheetSpot(const Document &doc, const SheetOptions &o, int i, int &x, int &y) {
    int cols = SheetColumns((int)doc.frames.size(), o);
    x = o.margin + (i % cols) * (doc.width + o.spacing);
    y = o.margin + (i / cols) * (doc.height + o.spacing);
}

Image SpriteSheet(const Document &doc, const SheetOptions &o) {
    Image out;
    SheetSize(doc, o, out.width, out.height);
    if (!out.valid()) return out;
    out.pixels.assign((size_t)out.width * out.height, 0);
    for (int i = 0; i < (int)doc.frames.size(); i++) {
        Image f = Flattened(doc, i);
        int x, y;
        SheetSpot(doc, o, i, x, y);
        for (int r = 0; r < f.height; r++) {
            uint8_t *row = &out.pixels[(size_t)(y + r) * out.width + x];
            const uint8_t *from = &f.pixels[(size_t)r * f.width];
            for (int c = 0; c < f.width; c++)
                if (from[c]) row[c] = from[c];
        }
    }
    return out;
}

// MARK: JSON, as JSONEncoder writes it with sorted keys and slashes left alone

static void Number(Bytes &out, long v) {
    char s[24];
    snprintf(s, sizeof s, "%ld", v);
    Append(out, s);
}

static void JSONString(Bytes &out, const Bytes &s) {
    out.push_back('"');
    for (uint8_t c : s) {
        const char *escape = c == '"' ? "\\\"" : c == '\\' ? "\\\\" : c == '\b' ? "\\b" : c == '\f' ? "\\f" : c == '\n' ? "\\n" : c == '\r' ? "\\r"
                           : c == '\t' ? "\\t" : nullptr;
        char code[8];
        if (!escape && c < 0x20) snprintf(code, sizeof code, "\\u%04x", c), escape = code;
        if (escape) Append(out, escape);
        else out.push_back(c);
    }
    out.push_back('"');
}

static void JSONString(Bytes &out, const char *s) { JSONString(out, Bytes(s, s + strlen(s))); }

/// Pretty-printed: "key" : value, two spaces a level.
struct Pretty {
    Bytes &out;
    int depth = 0;
    std::vector<bool> first;
    explicit Pretty(Bytes &o) : out(o) {}
    void indent() {
        out.push_back('\n');
        for (int i = 0; i < depth * 2; i++) out.push_back(' ');
    }
    void item() {
        if (!first.back()) out.push_back(',');
        first.back() = false;
        indent();
    }
    void open(char c) {
        out.push_back(c);
        depth++;
        first.push_back(true);
    }
    void close(char c) {
        depth--;
        first.pop_back();
        indent();
        out.push_back(c);
    }
    void key(const char *k) {
        item();
        JSONString(out, k);
        Append(out, " : ");
    }
};

Bytes SheetJSON(const Document &doc, const SheetOptions &o, const Bytes &name, const Bytes &imageName, int scale) {
    int sw, sh;
    SheetSize(doc, o, sw, sh);
    int w = doc.width * scale, h = doc.height * scale;
    Bytes out;
    Pretty j(out);
    auto rect = [&](const char *k, int x, int y, bool position) {
        j.key(k);
        j.open('{');
        j.key("h"), Number(out, h);
        j.key("w"), Number(out, w);
        if (position) j.key("x"), Number(out, x), j.key("y"), Number(out, y);
        j.close('}');
    };
    j.open('{');
    j.key("frames");
    j.open('[');
    for (int i = 0; i < (int)doc.frames.size(); i++) {
        int x, y;
        SheetSpot(doc, o, i, x, y);
        j.item();
        j.open('{');
        j.key("duration"), Number(out, doc.frames[i].ms);
        Bytes filename = name;
        filename.push_back(' ');
        char n[12];
        snprintf(n, sizeof n, "%d", i);
        Append(filename, n);
        j.key("filename"), JSONString(out, filename);
        rect("frame", x * scale, y * scale, true);
        j.key("rotated"), Append(out, "false");
        rect("sourceSize", 0, 0, false);
        rect("spriteSourceSize", 0, 0, true);
        j.key("trimmed"), Append(out, "false");
        j.close('}');
    }
    j.close(']');
    j.key("meta");
    j.open('{');
    j.key("app"), JSONString(out, "Immij");
    j.key("format"), JSONString(out, "I8");
    j.key("image"), JSONString(out, imageName);
    char s[12];
    snprintf(s, sizeof s, "%d", scale);
    j.key("scale"), JSONString(out, s);
    j.key("size");
    j.open('{');
    j.key("h"), Number(out, (long)sh * scale);
    j.key("w"), Number(out, (long)sw * scale);
    j.close('}');
    j.key("version"), JSONString(out, "1.0");
    j.close('}');
    j.close('}');
    return out;
}

// MARK: Tiles

/// As many columns as asked for, within what fits 4096 pixels each way.
static int TileColumns(const Document &doc, int wanted) {
    int count = (int)doc.tileset.tiles.size(), widest = 4096 / doc.tileset.width, maxRows = 4096 / doc.tileset.height;
    int c = wanted < 1 ? 1 : wanted;
    if (c > widest) c = widest;
    if (c > count) c = count;
    int needed = (count + maxRows - 1) / maxRows;
    return c > needed ? c : needed;
}

static void TileSheetSize(const Document &doc, int columns, int scale, int &w, int &h) {
    int count = (int)doc.tileset.tiles.size(), cols = TileColumns(doc, columns), rows = (count + cols - 1) / cols;
    w = cols * doc.tileset.width * scale, h = rows * doc.tileset.height * scale;
}

Image TileSheet(const Document &doc, int columns, int scale) {
    Image out;
    if (!doc.hasTiles()) return out;
    TileSheetSize(doc, columns, scale, out.width, out.height);
    if (!out.valid()) return out;
    int cols = TileColumns(doc, columns), tw = doc.tileset.width, th = doc.tileset.height;
    Image sheet;
    sheet.width = out.width / scale, sheet.height = out.height / scale;
    sheet.pixels.assign((size_t)sheet.width * sheet.height, 0);
    for (size_t i = 0; i < doc.tileset.tiles.size(); i++) {
        const Bytes &t = doc.tileset.tiles[i];
        int x = (int)(i % cols) * tw, y = (int)(i / cols) * th;
        for (int r = 0; r < th; r++)
            if (!t.empty()) memcpy(&sheet.pixels[(size_t)(y + r) * sheet.width + x], &t[(size_t)r * tw], tw);
    }
    return Scaled(sheet, scale);
}

static bool CellEmpty(uint16_t c) { return (c & kCellTile) == 0; }

Bytes TiledMap(const Document &doc, int frame, const Bytes &name, const Bytes &imageName, int columns, int scale) {
    int sw, sh;
    TileSheetSize(doc, columns, scale, sw, sh);
    int cols = TileColumns(doc, columns), tw = doc.tileset.width * scale, th = doc.tileset.height * scale;
    int gw = doc.columns(), gh = doc.rows();
    std::vector<int> tileLayers;
    for (int l = 0; l < (int)doc.layers.size(); l++)
        if (doc.layers[l].isTiles()) tileLayers.push_back(l);
    Bytes out;
    auto key = [&](const char *k) { JSONString(out, k), out.push_back(':'); };
    out.push_back('{');
    key("compressionlevel"), Append(out, "-1,");
    key("height"), Number(out, gh), out.push_back(',');
    key("infinite"), Append(out, "false,");
    key("layers"), out.push_back('[');
    for (size_t i = 0; i < tileLayers.size(); i++) {
        const Layer &l = doc.layers[tileLayers[i]];
        const std::vector<uint16_t> &cells = l.cels[frame].cells;
        if (i) out.push_back(',');
        out.push_back('{');
        key("data"), out.push_back('[');
        for (int c = 0; c < gw * gh; c++) {
            if (c) out.push_back(',');
            uint16_t cell = cells.empty() ? 0 : cells[c];
            // Tiled numbers tiles from 1, keeping 0 for empty, with flips in the top bits.
            uint32_t gid = CellEmpty(cell) ? 0 : (uint32_t)((cell & kCellTile) + 1) | (cell & kCellFlipX ? 1u << 31 : 0) | (cell & kCellFlipY ? 1u << 30 : 0);
            char s[12];
            snprintf(s, sizeof s, "%lu", (unsigned long)gid);
            Append(out, s);
        }
        out.push_back(']'), out.push_back(',');
        key("height"), Number(out, gh), out.push_back(',');
        key("id"), Number(out, (long)i + 1), out.push_back(',');
        key("name"), JSONString(out, l.unicodeName), out.push_back(',');
        key("opacity"), Append(out, "1,");
        key("type"), JSONString(out, "tilelayer"), out.push_back(',');
        key("visible"), Append(out, l.isVisible() ? "true," : "false,");
        key("width"), Number(out, gw), out.push_back(',');
        key("x"), Append(out, "0,");
        key("y"), Append(out, "0}");
    }
    out.push_back(']'), out.push_back(',');
    key("nextlayerid"), Number(out, (long)tileLayers.size() + 1), out.push_back(',');
    key("nextobjectid"), Append(out, "1,");
    key("orientation"), JSONString(out, "orthogonal"), out.push_back(',');
    key("renderorder"), JSONString(out, "right-down"), out.push_back(',');
    key("tiledversion"), JSONString(out, "1.10.2"), out.push_back(',');
    key("tileheight"), Number(out, th), out.push_back(',');
    key("tilesets"), out.push_back('['), out.push_back('{');
    key("columns"), Number(out, cols), out.push_back(',');
    key("firstgid"), Append(out, "1,");
    key("image"), JSONString(out, imageName), out.push_back(',');
    key("imageheight"), Number(out, sh), out.push_back(',');
    key("imagewidth"), Number(out, sw), out.push_back(',');
    key("margin"), Append(out, "0,");
    key("name"), JSONString(out, name), out.push_back(',');
    key("spacing"), Append(out, "0,");
    key("tilecount"), Number(out, (long)cols * (sh / th)), out.push_back(',');
    key("tileheight"), Number(out, th), out.push_back(',');
    key("tilewidth"), Number(out, tw);
    out.push_back('}'), out.push_back(']'), out.push_back(',');
    key("tilewidth"), Number(out, tw), out.push_back(',');
    key("type"), JSONString(out, "map"), out.push_back(',');
    key("version"), JSONString(out, "1.10"), out.push_back(',');
    key("width"), Number(out, gw);
    out.push_back('}');
    return out;
}

Bytes MapCSV(const Document &doc, int frame, int layer) {
    const std::vector<uint16_t> &cells = doc.layers[layer].cels[frame].cells;
    int gw = doc.columns(), gh = doc.rows();
    Bytes out;
    for (int y = 0; y < gh; y++) {
        for (int x = 0; x < gw; x++) {
            uint16_t c = cells.empty() ? 0 : cells[y * gw + x];
            if (x) out.push_back(',');
            if (CellEmpty(c)) c = 0;
            Number(out, c & kCellTile);
            if (c & kCellFlipX) out.push_back('h');
            if (c & kCellFlipY) out.push_back('v');
        }
        out.push_back('\n');
    }
    return out;
}

// MARK: Exporting

bool CanExport(const Document &doc, ExportFormat f) { return f != kExportTiles || doc.hasTiles(); }

void ExportSize(const Document &doc, const ExportOptions &o, int &w, int &h) {
    w = h = 0;
    if (o.format == kExportTiles) {
        if (!doc.hasTiles()) return;
        TileSheetSize(doc, o.tileColumns, o.scale, w, h);
    } else if (o.format == kExportSheet) {
        SheetSize(doc, o.sheet, w, h);
        w *= o.scale, h *= o.scale;
    } else {
        w = doc.width * o.scale, h = doc.height * o.scale;
    }
}

/// Frame numbers from 1, padded so they sort.
static Bytes Numbered(int i, int count) {
    char n[12], digits[12];
    snprintf(n, sizeof n, "%d", i + 1);
    int width = (int)snprintf(digits, sizeof digits, "%d", count);
    if (width < 2) width = 2;
    Bytes out((size_t)(width - (int)strlen(n) > 0 ? width - (int)strlen(n) : 0), '0');
    Append(out, n);
    return out;
}

static Bytes Named(const Bytes &name, const char *suffix) {
    Bytes out = name;
    Append(out, suffix);
    return out;
}

std::vector<ExportFile> Export(const Document &doc, const ExportOptions &o, const Bytes &name) {
    std::vector<ExportFile> out;
    int w, h;
    ExportSize(doc, o, w, h);
    if (w < 1 || w > 4096 || h < 1 || h > 4096 || !CanExport(doc, o.format)) return out;
    const std::vector<Color> &colors = doc.colors;
    bool see = doc.isIndexZeroTransparent;
    int count = (int)doc.frames.size();
    auto frame = [&](int i) { return Scaled(Flattened(doc, i), o.scale); };
    auto all = [&](std::vector<Image> &pictures, std::vector<int> &ms) {
        for (int i = 0; i < count; i++) pictures.push_back(frame(i)), ms.push_back(doc.frames[i].ms);
    };
    switch (o.format) {
    case kExportPNG: out.push_back({Named(name, ".png"), IndexedPNG(frame(o.frame), colors, see), kFilePNG}); break;
    case kExportRGBAPNG: out.push_back({Named(name, ".png"), TrueColorPNG(frame(o.frame), colors, see), kFilePNG}); break;
    case kExportTIFF: out.push_back({Named(name, ".tiff"), TrueColorTIFF(frame(o.frame), colors, see), kFileTIFF}); break;
    case kExportGIF:
    case kExportAPNG: {
        std::vector<Image> pictures;
        std::vector<int> ms;
        all(pictures, ms);
        if (o.format == kExportGIF) out.push_back({Named(name, ".gif"), AnimatedGIF(pictures, ms, colors, see), kFileGIF});
        else out.push_back({Named(name, ".png"), AnimatedPNG(pictures, ms, colors, see), kFilePNG});
        break;
    }
    case kExportSequence:
        for (int i = 0; i < count; i++) {
            Bytes n = Named(name, "_");
            Bytes number = Numbered(i, count);
            n.insert(n.end(), number.begin(), number.end());
            out.push_back({Named(n, ".png"), IndexedPNG(frame(i), colors, see), kFilePNG});
        }
        break;
    case kExportSheet: {
        Bytes image = Named(name, ".png");
        out.push_back({image, IndexedPNG(Scaled(SpriteSheet(doc, o.sheet), o.scale), colors, see), kFilePNG});
        out.push_back({Named(name, ".json"), SheetJSON(doc, o.sheet, name, image, o.scale), kFileJSON});
        break;
    }
    case kExportTiles: {
        Bytes image = Named(name, "_tiles.png");
        out.push_back({image, IndexedPNG(TileSheet(doc, o.tileColumns, o.scale), colors, see), kFilePNG});
        bool several = o.allFrames && count > 1;
        for (int f = several ? 0 : o.frame; f < (several ? count : o.frame + 1); f++) {
            Bytes suffix;
            if (several) {
                Bytes number = Numbered(f, count);
                suffix.push_back('_');
                suffix.insert(suffix.end(), number.begin(), number.end());
            }
            if (o.maps == kMapTiled) {
                Bytes n = name;
                n.insert(n.end(), suffix.begin(), suffix.end());
                out.push_back({Named(n, ".tmj"), TiledMap(doc, f, name, image, o.tileColumns, o.scale), kFileJSON});
            } else {
                // Numbered, because layers can share a name.
                int k = 0;
                for (int l = 0; l < (int)doc.layers.size(); l++) {
                    if (!doc.layers[l].isTiles()) continue;
                    char m[16];
                    snprintf(m, sizeof m, "_map%d", ++k);
                    Bytes n = Named(name, m);
                    n.insert(n.end(), suffix.begin(), suffix.end());
                    out.push_back({Named(n, ".csv"), MapCSV(doc, f, l), kFileCSV});
                }
            }
        }
        break;
    }
    default: break;
    }
    return out;
}

}  // namespace immij
