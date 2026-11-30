#include "IMJ.h"
#include "MacRoman.h"
#include <string.h>

namespace immij {

namespace {

bool Is(const char *id, const char *code) { return memcmp(id, code, 4) == 0; }

/// Reads big-endian values from a range. A read past the end fails, and every read after it
/// fails too, so a sequence of reads needs checking only once, at the end.
struct Reader {
    const uint8_t *data;
    size_t at, end;
    bool ok = true;

    Reader(const uint8_t *d, size_t from, size_t to) : data(d), at(from), end(to) {}

    size_t remaining() const { return ok ? end - at : 0; }
    const uint8_t *take(size_t n) {
        if (!ok || n > end - at) {
            ok = false;
            return nullptr;
        }
        at += n;
        return data + at - n;
    }
    unsigned u8() {
        const uint8_t *b = take(1);
        return b ? b[0] : 0;
    }
    unsigned u16() {
        const uint8_t *b = take(2);
        return b ? b[0] << 8 | b[1] : 0;
    }
    uint32_t u32() {
        const uint8_t *b = take(4);
        return b ? (uint32_t)b[0] << 24 | (uint32_t)b[1] << 16 | b[2] << 8 | b[3] : 0;
    }
    Bytes pstr() {
        unsigned n = u8();
        const uint8_t *b = take(n);
        return b ? Bytes(b, b + n) : Bytes();
    }
    Bytes utf8() {
        unsigned n = u16();
        const uint8_t *b = take(n);
        return b ? Bytes(b, b + n) : Bytes();
    }
};

/// Exactly `count` bytes, or false: a run may not spill past the row.
bool UnpackBits(Reader &r, uint8_t *out, size_t count) {
    size_t n = 0;
    while (n < count) {
        int header = (int8_t)r.u8();
        if (!r.ok) return false;
        if (header >= 0) {
            size_t k = header + 1;
            const uint8_t *b = n + k <= count ? r.take(k) : nullptr;
            if (!b) return false;
            memcpy(out + n, b, k);
            n += k;
        } else if (header != -128) {
            size_t k = 1 - header;
            if (n + k > count) return false;
            unsigned v = r.u8();
            if (!r.ok) return false;
            memset(out + n, v, k);
            n += k;
        }
    }
    return true;
}

struct ChunkRef {
    const char *id;
    size_t from, to;
};

struct Writer {
    Bytes bytes;
    void u8(unsigned v) { bytes.push_back((uint8_t)v); }
    void u16(unsigned v) {
        u8(v >> 8);
        u8(v);
    }
    void u32(uint32_t v) {
        u16(v >> 16);
        u16(v & 0xFFFF);
    }
    void raw(const void *p, size_t n) { bytes.insert(bytes.end(), (const uint8_t *)p, (const uint8_t *)p + n); }
    void raw(const Bytes &b) { bytes.insert(bytes.end(), b.begin(), b.end()); }
    void pstr(const Bytes &b) {
        size_t n = b.size() < 255 ? b.size() : 255;
        u8((unsigned)n);
        raw(b.data(), n);
    }
    void utf8(const Bytes &b) {
        size_t n = b.size() < 0xFFFF ? b.size() : 0xFFFF;
        u16((unsigned)n);
        raw(b.data(), n);
    }

    /// Starts a chunk; `End` fills in its length and pads it to an even size.
    size_t Begin(const char *id) {
        raw(id, 4);
        u32(0);
        return bytes.size();
    }
    void End(size_t start) {
        size_t n = bytes.size() - start;
        for (int i = 0; i < 4; i++) bytes[start - 4 + i] = (uint8_t)(n >> (24 - 8 * i));
        if (n % 2) u8(0);
    }
};

}  // namespace

void PackBits(const uint8_t *row, size_t count, Bytes &out) {
    // Runs of three or more repeat; everything else gathers into literals of up to 128 bytes.
    size_t literal = 0;  // where the pending literal bytes start
    auto flush = [&](size_t upTo) {
        while (literal < upTo) {
            size_t n = upTo - literal < 128 ? upTo - literal : 128;
            out.push_back((uint8_t)(n - 1));
            out.insert(out.end(), row + literal, row + literal + n);
            literal += n;
        }
    };
    size_t i = 0;
    while (i < count) {
        size_t run = 1;
        while (i + run < count && run < 128 && row[i + run] == row[i]) run++;
        if (run >= 3) {
            flush(i);
            out.push_back((uint8_t)(int8_t)(1 - (int)run));
            out.push_back(row[i]);
            literal = i + run;
        }
        i += run;
    }
    flush(count);
}

IMJResult ReadIMJ(const uint8_t *data, size_t length, Document &out, uint32_t memoryLimit, const char **why) {
    const char *reason = nullptr;
    IMJResult result = kIMJDamaged;
#define FAIL(r, text)          \
    do {                       \
        result = (r);          \
        reason = (text);       \
        goto failed;           \
    } while (0)
#define DAMAGED(text) FAIL(kIMJDamaged, text)
    {
        out = Document();
        Reader top(data, 0, length);
        if (length < 12 || !Is((const char *)top.take(4), "FORM")) FAIL(kIMJNotIMJ, "not an .imj file");
        uint32_t size = top.u32();
        if (!Is((const char *)top.take(4), "IMJ ")) FAIL(kIMJNotIMJ, "not an .imj file");
        if (size < 4 || size > length - 8) DAMAGED("the file is cut short");
        size_t end = 8 + (size_t)size;

        // Find the chunks first: HEAD decides how to read the rest.
        std::vector<ChunkRef> chunks;
        for (size_t at = 12; at < end;) {
            Reader r(data, at, end);
            const char *id = (const char *)r.take(4);
            uint32_t n = r.u32();
            if (!r.ok) DAMAGED("a chunk ends early");
            if (n > r.remaining()) DAMAGED("a chunk runs past the end");
            chunks.push_back({id, r.at, r.at + n});
            at = r.at + n + n % 2;
        }
        // Each of these appears at most once; it's an error to find two.
        auto only = [&](const char *id, Reader *found) -> int {
            int count = 0;
            for (const ChunkRef &c : chunks)
                if (Is(c.id, id) && count++ == 0) *found = Reader(data, c.from, c.to);
            return count;
        };
        auto count = [&](const char *id) {
            size_t n = 0;
            for (const ChunkRef &c : chunks) n += Is(c.id, id);
            return n;
        };
        Reader head(data, 0, 0), clut = head, layr = head, fram = head, msec = head, unam = head, tset = head, trac = head;

        if (chunks.empty() || !Is(chunks[0].id, "HEAD")) DAMAGED("HEAD isn't first");
        if (only("HEAD", &head) != 1) DAMAGED("more than one HEAD chunk");
        unsigned version = head.u16();
        if (head.ok && version != 1) {
            if (version > 1) FAIL(kIMJNewer, "made by a newer version of Immij");
            DAMAGED("bad version");
        }
        out.width = head.u16();
        out.height = head.u16();
        unsigned layerCount = head.u16(), frameCount = head.u16(), flags = head.u16();
        out.tileset.width = head.u16();
        out.tileset.height = head.u16();
        if (!head.ok) DAMAGED("a chunk ends early");
        if (out.width < 1 || out.width > 4096 || out.height < 1 || out.height > 4096) DAMAGED("bad canvas size");
        if (layerCount < 1 || frameCount < 1) DAMAGED("no layers or frames");
        out.isIndexZeroTransparent = flags & 1;
        bool hasTiles = out.tileset.width || out.tileset.height;
        if (hasTiles && (out.tileset.width < 4 || out.tileset.width > 128 || out.tileset.height < 4 || out.tileset.height > 128))
            DAMAGED("bad tile size");

        // Bound the work before unpacking anything: PackBits expands up to 64 times.
        uint32_t area = (uint32_t)out.width * out.height;
        if (count("CEL ") > memoryLimit / area || count("TMAP") > memoryLimit / 4 / area) FAIL(kIMJTooLarge, "too large");

        int n = only("CLUT", &clut);
        if (n != 1) DAMAGED(n ? "more than one CLUT chunk" : "no CLUT chunk");
        out.paletteName = clut.pstr();
        unsigned colorCount = clut.u16();
        if (clut.ok && (colorCount < 1 || colorCount > 256)) DAMAGED("bad palette size");
        for (unsigned i = 0; i < colorCount && clut.ok; i++) {
            uint8_t rgb[3];
            // Round 16-bit channels to the nearest 8 bits.
            for (uint8_t &c : rgb) c = (uint8_t)((clut.u16() * 255 + 32767) / 65535);
            out.colors.push_back({rgb[0], rgb[1], rgb[2]});
        }
        if (!clut.ok) DAMAGED("a chunk ends early");

        n = only("LAYR", &layr);
        if (n != 1) DAMAGED(n ? "more than one LAYR chunk" : "no LAYR chunk");
        out.layers.resize(layerCount);
        for (Layer &l : out.layers) {
            l.flags = layr.u16() & 7;
            l.name = layr.pstr();
            if (layr.ok && l.isTiles() && !hasTiles) DAMAGED("a tile layer without tiles");
            l.cels.resize(frameCount);
        }
        if (!layr.ok) DAMAGED("a chunk ends early");

        n = only("FRAM", &fram);
        if (n != 1) DAMAGED(n ? "more than one FRAM chunk" : "no FRAM chunk");
        out.frames.resize(frameCount);
        for (Frame &f : out.frames) {
            f.ticks = fram.u16();
            if (!fram.ok) DAMAGED("a chunk ends early");
            if (f.ticks < 1 || f.ticks > 600) DAMAGED("bad frame duration");
            f.ms = MillisecondsFor(f.ticks);
        }
        n = only("MSEC", &msec);
        if (n > 1) DAMAGED("more than one MSEC chunk");
        if (n && msec.remaining() == 2 * frameCount) {
            for (Frame &f : out.frames) {
                // Used only if an older app hasn't since changed the duration it stands for.
                unsigned ms = msec.u16();
                if (ms >= 10 && ms <= 10000 && TicksFor(ms) == f.ticks) f.ms = ms;
            }
        }

        // Names in Unicode: as a newer Immij reads the Mac OS Roman ones, unless UNAM has better.
        out.paletteUnicodeName = UTF8FromMacRoman(out.paletteName);
        for (Layer &l : out.layers) l.unicodeName = UTF8FromMacRoman(l.name);
        n = only("UNAM", &unam);
        if (n > 1) DAMAGED("more than one UNAM chunk");
        if (n) {
            // Kept as they are, for newer apps: they check each name still matches its 1.0 name.
            // A chunk that doesn't hold exactly one name for the palette and each layer is ignored.
            Bytes paletteName = unam.utf8();
            std::vector<Bytes> names(layerCount);
            for (Bytes &name : names) name = unam.utf8();
            if (unam.ok && unam.remaining() == 0) {
                out.paletteUnicodeName = paletteName;
                for (unsigned i = 0; i < layerCount; i++) out.layers[i].unicodeName = names[i];
            }
        }

        if (hasTiles) {
            n = only("TSET", &tset);
            if (n != 1) DAMAGED(n ? "more than one TSET chunk" : "no TSET chunk");
            unsigned tiles = tset.u16();
            unsigned maxTiles = (4096 / out.tileset.width) * (4096 / out.tileset.height);
            if (maxTiles > 4096) maxTiles = 4096;
            if (!tset.ok) DAMAGED("a chunk ends early");
            if (tiles < 1 || tiles > maxTiles) DAMAGED("bad tile count");
            size_t tileArea = (size_t)out.tileset.width * out.tileset.height;
            out.tileset.tiles.assign(1, Bytes(tileArea, 0));
            for (unsigned t = 1; t < tiles; t++) {
                Bytes tile(tileArea);
                for (int y = 0; y < out.tileset.height; y++)
                    if (!UnpackBits(tset, tile.data() + y * out.tileset.width, out.tileset.width)) DAMAGED("a bad tile");
                for (uint8_t v : tile)
                    if (v >= colorCount) DAMAGED("a tile uses a missing color");
                out.tileset.tiles.push_back(std::move(tile));
            }
        }

        // Cels and maps, each at most once per layer and frame.
        std::vector<uint8_t> seen((size_t)layerCount * frameCount, 0);
        auto cel = [&](Reader &r, bool tiles) -> Cel * {
            unsigned l = r.u16(), f = r.u16();
            if (!r.ok || l >= layerCount || f >= frameCount) return nullptr;
            if (out.layers[l].isTiles() != tiles || seen[l * frameCount + f]++) return nullptr;
            return &out.layers[l].cels[f];
        };
        for (const ChunkRef &c : chunks) {
            if (!Is(c.id, "CEL ")) continue;
            Reader r(data, c.from, c.to);
            Cel *target = cel(r, false);
            if (!target) DAMAGED("a cel that doesn't fit the layers and frames");
            Bytes pixels(area);
            bool blank = true;
            for (int y = 0; y < out.height; y++)
                if (!UnpackBits(r, pixels.data() + y * out.width, out.width)) DAMAGED("a bad cel");
            for (uint8_t v : pixels) {
                if (v >= colorCount) DAMAGED("a pixel uses a missing color");
                blank = blank && !v;
            }
            if (!blank) target->pixels = std::move(pixels);
        }
        if (hasTiles) {
            unsigned cols = out.columns(), rows = out.rows(), tiles = (unsigned)out.tileset.tiles.size();
            Bytes row(cols * 2);
            for (const ChunkRef &c : chunks) {
                if (!Is(c.id, "TMAP")) continue;
                Reader r(data, c.from, c.to);
                Cel *target = cel(r, true);
                if (!target) DAMAGED("a map that doesn't fit the layers and frames");
                if (r.u16() != cols || r.u16() != rows) DAMAGED("a map of the wrong size");
                std::vector<uint16_t> cells((size_t)cols * rows);
                bool blank = true;
                for (unsigned y = 0; y < rows; y++) {
                    if (!UnpackBits(r, row.data(), row.size())) DAMAGED("a bad map");
                    for (unsigned x = 0; x < cols; x++) {
                        uint16_t v = row[2 * x] << 8 | row[2 * x + 1];
                        unsigned tile = v & kCellTile;
                        if (v & 0x3000 || tile >= tiles || (tile == 0 && v)) DAMAGED("a bad map cell");
                        cells[y * cols + x] = v;
                        blank = blank && !v;
                    }
                }
                if (!blank) target->cells = std::move(cells);
            }
        } else if (count("TMAP")) {
            DAMAGED("a map without tiles");
        }

        if (only("TRAC", &trac) > 1) DAMAGED("more than one TRAC chunk");
        // The tracing is never part of the art, so a broken one is dropped rather than refused.
        // This app can't decode every picture a newer one can, so it checks only the structure.
        bool keepTracing = trac.take(34) && trac.take(trac.u8()) && trac.take(trac.u16()) && trac.remaining() > 0;
        // Everything else is kept for writing back: the tracing, and chunks from newer versions.
        static const char *const known[] = {"HEAD", "CLUT", "LAYR", "FRAM", "CEL ", "TSET", "TMAP", "UNAM", "MSEC"};
        for (const ChunkRef &c : chunks) {
            bool isKnown = false;
            for (const char *k : known) isKnown = isKnown || Is(c.id, k);
            if (isKnown || (Is(c.id, "TRAC") && !keepTracing)) continue;
            Chunk chunk;
            memcpy(chunk.id, c.id, 4);
            chunk.body.assign(data + c.from, data + c.to);
            out.extra.push_back(std::move(chunk));
        }
        if (why) *why = nullptr;
        return kIMJOK;
    }
failed:
#undef DAMAGED
#undef FAIL
    out = Document();
    if (why) *why = reason;
    return result;
}

Bytes WriteIMJ(const Document &doc) {
    Writer w;
    w.raw("FORM", 4);
    w.u32(0);
    w.raw("IMJ ", 4);

    size_t c = w.Begin("HEAD");
    w.u16(1);
    w.u16(doc.width);
    w.u16(doc.height);
    w.u16((unsigned)doc.layers.size());
    w.u16((unsigned)doc.frames.size());
    w.u16(doc.isIndexZeroTransparent ? 1 : 0);
    w.u16(doc.tileset.width);
    w.u16(doc.tileset.height);
    w.End(c);

    c = w.Begin("CLUT");
    w.pstr(doc.paletteName);
    w.u16((unsigned)doc.colors.size());
    for (const Color &k : doc.colors) {
        w.u16(k.r * 257);
        w.u16(k.g * 257);
        w.u16(k.b * 257);
    }
    w.End(c);

    c = w.Begin("LAYR");
    for (const Layer &l : doc.layers) {
        w.u16(l.flags & 7);
        w.pstr(l.name);
    }
    w.End(c);

    c = w.Begin("FRAM");
    for (const Frame &f : doc.frames) w.u16(f.ticks);
    w.End(c);

    if (doc.hasTiles()) {
        c = w.Begin("TSET");
        w.u16((unsigned)doc.tileset.tiles.size());
        for (size_t t = 1; t < doc.tileset.tiles.size(); t++)
            for (int y = 0; y < doc.tileset.height; y++)
                PackBits(doc.tileset.tiles[t].data() + y * doc.tileset.width, doc.tileset.width, w.bytes);
        w.End(c);
    }

    unsigned cols = doc.columns(), rows = doc.rows();
    Bytes row(cols * 2);
    for (size_t l = 0; l < doc.layers.size(); l++) {
        for (size_t f = 0; f < doc.frames.size(); f++) {
            const Cel &cel = doc.layers[l].cels[f];
            if (!cel.pixels.empty()) {
                c = w.Begin("CEL ");
                w.u16((unsigned)l);
                w.u16((unsigned)f);
                for (int y = 0; y < doc.height; y++) PackBits(cel.pixels.data() + y * doc.width, doc.width, w.bytes);
                w.End(c);
            }
            if (!cel.cells.empty()) {
                c = w.Begin("TMAP");
                w.u16((unsigned)l);
                w.u16((unsigned)f);
                w.u16(cols);
                w.u16(rows);
                for (unsigned y = 0; y < rows; y++) {
                    for (unsigned x = 0; x < cols; x++) {
                        row[2 * x] = cel.cells[y * cols + x] >> 8;
                        row[2 * x + 1] = (uint8_t)cel.cells[y * cols + x];
                    }
                    PackBits(row.data(), row.size(), w.bytes);
                }
                w.End(c);
            }
        }
    }

    // Only when Mac OS Roman loses something, so plain files stay plain.
    bool unicode = doc.paletteUnicodeName != UTF8FromMacRoman(doc.paletteName);
    for (const Layer &l : doc.layers) unicode = unicode || l.unicodeName != UTF8FromMacRoman(l.name);
    if (unicode) {
        c = w.Begin("UNAM");
        w.utf8(doc.paletteUnicodeName);
        for (const Layer &l : doc.layers) w.utf8(l.unicodeName);
        w.End(c);
    }
    bool exact = true;
    for (const Frame &f : doc.frames) exact = exact && f.ms == MillisecondsFor(f.ticks);
    if (!exact) {
        c = w.Begin("MSEC");
        for (const Frame &f : doc.frames) w.u16(f.ms);
        w.End(c);
    }
    for (const Chunk &k : doc.extra) {
        c = w.Begin(k.id);
        w.raw(k.body);
        w.End(c);
    }

    uint32_t size = (uint32_t)(w.bytes.size() - 8);
    for (int i = 0; i < 4; i++) w.bytes[4 + i] = (uint8_t)(size >> (24 - 8 * i));
    return w.bytes;
}

}  // namespace immij
