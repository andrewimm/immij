// Exports against what the Swift core writes (fixtures/export.txt). Deflate differs between
// implementations, so PNGs are compared chunk by chunk with their image data inflated by zlib;
// true-color files are read back by ImageIO, as the modern app and Preview would read them.
#include <ApplicationServices/ApplicationServices.h>
#include <ImageIO/ImageIO.h>
#include <zlib.h>
#include <fstream>
#include <sstream>
#include <string.h>
#include "../Core/Export.h"
#include "../Core/IMJ.h"
#include "Check.h"

using namespace immij;

static Document Fixture(const char *name) {
    Bytes b = Load(name);
    Document d;
    ReadIMJ(b.data(), b.size(), d, 1u << 30);
    return d;
}

static uint32_t U32(const Bytes &b, size_t at) { return (uint32_t)b[at] << 24 | b[at + 1] << 16 | b[at + 2] << 8 | b[at + 3]; }

static Bytes Inflate(const uint8_t *z, size_t n, size_t expected) {
    Bytes out(expected + 1);
    uLongf size = (uLongf)out.size();
    if (uncompress(out.data(), &size, z, (uLong)n) != Z_OK || size != expected) return Bytes();
    out.resize(size);
    return out;
}

/// As the Swift side hashes a PNG: chunks without IDAT and fdAT data, then that data inflated.
/// Also checks every chunk's CRC.
static std::string PNGHashes(const Bytes &b) {
    Bytes chunks, inflated;
    uint32_t width = U32(b, 16), height = U32(b, 20), depth = b[24], type = b[25];
    size_t expected = ((size_t)(width * depth * (type == 6 ? 4 : 1) + 7) / 8 + 1) * height;
    for (size_t pos = 8; pos + 12 <= b.size();) {
        uint32_t length = U32(b, pos);
        const uint8_t *t = &b[pos + 4], *body = &b[pos + 8];
        CHECK(CRC32(t, length + 4) == U32(b, pos + 8 + length), "chunk CRC");
        chunks.insert(chunks.end(), t, t + 4);
        if (!memcmp(t, "IDAT", 4)) {
            Bytes i = Inflate(body, length, expected);
            CHECK(!i.empty(), "IDAT inflates to %zu bytes", expected);
            inflated.insert(inflated.end(), i.begin(), i.end());
        } else if (!memcmp(t, "fdAT", 4)) {
            chunks.insert(chunks.end(), body, body + 4);
            Bytes i = Inflate(body + 4, length - 4, expected);
            CHECK(!i.empty(), "fdAT inflates");
            inflated.insert(inflated.end(), i.begin(), i.end());
        } else {
            chunks.insert(chunks.end(), body, body + length);
        }
        pos += 12 + length;
    }
    return Fnv(chunks) + " " + Fnv(inflated);
}

/// RGBA as ImageIO reads the file, straight from its decoded pixels, with transparent ones
/// zeroed. Empty if it can't read it.
static Bytes Decoded(const Bytes &file) {
    CFDataRef data = CFDataCreate(NULL, file.data(), (CFIndex)file.size());
    CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
    CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
    Bytes out;
    if (image && CGImageGetBitsPerComponent(image) == 8 && CGImageGetBitsPerPixel(image) == 32) {
        CFDataRef raw = CGDataProviderCopyData(CGImageGetDataProvider(image));
        size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image), row = CGImageGetBytesPerRow(image);
        CGImageAlphaInfo alpha = CGImageGetAlphaInfo(image);
        bool first = alpha == kCGImageAlphaFirst || alpha == kCGImageAlphaPremultipliedFirst;
        bool little = (CGImageGetBitmapInfo(image) & kCGBitmapByteOrderMask) == kCGBitmapByteOrder32Little;
        const uint8_t *p = CFDataGetBytePtr(raw);
        for (size_t y = 0; y < h; y++)
            for (size_t x = 0; x < w; x++) {
                uint8_t q[4];
                memcpy(q, p + y * row + x * 4, 4);
                if (little) std::swap(q[0], q[3]), std::swap(q[1], q[2]);
                uint8_t r = first ? q[1] : q[0], g = first ? q[2] : q[1], b = first ? q[3] : q[2], a = first ? q[0] : q[3];
                if (a == 0) r = g = b = 0;
                out.push_back(r), out.push_back(g), out.push_back(b), out.push_back(a);
            }
        CFRelease(raw);
    } else if (image) {
        // A palette or RGB image, from a PNG without transparency: drawn into sRGB, which these
        // PNGs are tagged as, so the colors come through as they are.
        size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
        out.assign(w * h * 4, 0);
        CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef ctx = CGBitmapContextCreate(out.data(), w, h, 8, w * 4, srgb, kCGImageAlphaPremultipliedLast);
        CGContextSetBlendMode(ctx, kCGBlendModeCopy);
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), image);
        CGContextRelease(ctx);
        CGColorSpaceRelease(srgb);
    }
    if (image) CFRelease(image);
    if (source) CFRelease(source);
    CFRelease(data);
    return out;
}

static Bytes Hex(const std::string &h) {
    Bytes out;
    for (size_t i = 0; i + 1 < h.size(); i += 2) out.push_back((uint8_t)strtol(h.substr(i, 2).c_str(), nullptr, 16));
    return out;
}

static void TestExportsMatchSwift() {
    std::ifstream in(folder + "/export.txt");
    CHECK(in.good(), "export.txt");
    std::string line, file;
    Document doc;
    Bytes name;
    int lines = 0;
    auto opts = [&](ExportFormat f, int scale) {
        ExportOptions o;
        o.format = f, o.scale = scale;
        return o;
    };
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::istringstream s(line);
        std::string kind;
        s >> kind;
        lines++;
        if (kind == "file") {
            std::string hex;
            s >> file >> hex;
            doc = Fixture((file + ".imj").c_str());
            name = Hex(hex);
            continue;
        }
        const char *where = file.c_str();
        bool tooLarge = line.find("too-large") != std::string::npos;
        std::vector<Color> &colors = doc.colors;
        bool see = doc.isIndexZeroTransparent;
        if (kind == "png" || kind == "apng" || kind == "gif" || kind == "rgba") {
            int scale;
            s >> scale;
            ExportFormat f = kind == "png" ? kExportPNG : kind == "apng" ? kExportAPNG : kind == "gif" ? kExportGIF : kExportRGBAPNG;
            if (tooLarge) {
                CHECK(Export(doc, opts(f, scale), name).empty(), "%s: %s at %d is too large", where, kind.c_str(), scale);
                if (kind == "rgba") CHECK(Export(doc, opts(kExportTIFF, scale), name).empty(), "%s: TIFF too large", where);
                continue;
            }
            std::vector<ExportFile> files = Export(doc, opts(f, scale), name);
            CHECK(files.size() == 1, "%s: one %s file", where, kind.c_str());
            if (files.size() != 1) continue;
            std::string rest;
            std::getline(s, rest);
            rest = rest.substr(1);
            if (kind == "gif") {
                CHECK(Fnv(files[0].data) == rest, "%s: GIF at %d", where, scale);
            } else if (kind == "rgba") {
                Bytes rgba = RGBA(Scaled(Flattened(doc, 0), scale), colors, see);
                CHECK(Fnv(rgba) == rest, "%s: RGBA at %d", where, scale);
                CHECK(Fnv(Decoded(files[0].data)) == rest, "%s: ImageIO reads the RGBA PNG at %d", where, scale);
                std::vector<ExportFile> tiff = Export(doc, opts(kExportTIFF, scale), name);
                CHECK(tiff.size() == 1 && Fnv(Decoded(tiff[0].data)) == rest, "%s: ImageIO reads the TIFF at %d", where, scale);
            } else {
                std::string got = PNGHashes(files[0].data);
                CHECK(got == rest, "%s: %s at %d: %s vs %s", where, kind.c_str(), scale, got.c_str(), rest.c_str());
                // And ImageIO reads it as the same picture.
                Bytes expected = RGBA(Scaled(Flattened(doc, 0), scale), colors, see);
                CHECK(Decoded(files[0].data) == expected, "%s: ImageIO reads the %s at %d", where, kind.c_str(), scale);
            }
        } else if (kind == "sheet") {
            std::string layout;
            SheetOptions o;
            int scale;
            s >> layout >> o.columns >> o.spacing >> o.margin >> scale;
            o.layout = layout == "horizontal" ? kSheetHorizontal : layout == "vertical" ? kSheetVertical : kSheetGrid;
            ExportOptions e = opts(kExportSheet, scale);
            e.sheet = o;
            std::vector<ExportFile> files = Export(doc, e, name);
            if (tooLarge) {
                CHECK(files.empty(), "%s: sheet %s too large", where, layout.c_str());
                continue;
            }
            std::string c, p, j;
            s >> c >> p >> j;
            CHECK(files.size() == 2, "%s: sheet and JSON", where);
            if (files.size() != 2) continue;
            CHECK(PNGHashes(files[0].data) == c + " " + p, "%s: sheet %s %d", where, layout.c_str(), scale);
            CHECK(Fnv(files[1].data) == j, "%s: sheet JSON %s %d:\n%.*s", where, layout.c_str(), scale, (int)files[1].data.size(),
                  (const char *)files[1].data.data());
        } else if (kind == "tiles") {
            int columns, scale;
            s >> columns >> scale;
            Image t = TileSheet(doc, columns, scale);
            if (tooLarge) {
                CHECK(!t.valid(), "%s: tiles too large", where);
                continue;
            }
            std::string c, p;
            s >> c >> p;
            CHECK(PNGHashes(IndexedPNG(t, colors, see)) == c + " " + p, "%s: tiles %d %d", where, columns, scale);
        } else if (kind == "tiled") {
            int columns, scale, f;
            std::string h;
            s >> columns >> scale >> f >> h;
            Bytes image = name;
            const char *suffix = "_tiles.png";
            image.insert(image.end(), suffix, suffix + strlen(suffix));
            Bytes map = TiledMap(doc, f, name, image, columns, scale);
            CHECK(Fnv(map) == h, "%s: Tiled map %d %d %d:\n%.*s", where, columns, scale, f, (int)map.size(), (const char *)map.data());
        } else if (kind == "csv") {
            int f, i;
            std::string h;
            s >> f >> i >> h;
            int layer = -1;
            for (int l = 0, k = 0; l < (int)doc.layers.size(); l++)
                if (doc.layers[l].isTiles() && k++ == i) layer = l;
            Bytes csv = MapCSV(doc, f, layer);
            CHECK(Fnv(csv) == h, "%s: CSV %d %d:\n%.*s", where, f, i, (int)csv.size(), (const char *)csv.data());
        }
    }
    CHECK(lines > 50, "read %d lines", lines);
}

static std::string Names(const std::vector<ExportFile> &files) {
    std::string s;
    for (const ExportFile &f : files) s += std::string(f.name.begin(), f.name.end()) + " ";
    return s;
}

/// Files are named as the modern app names them.
static void TestExportNames() {
    Document doc = Fixture("tiles.imj");
    Bytes name = {'h', 'e', 'r', 'o'};
    ExportOptions o;
    o.format = kExportSequence;
    CHECK(Names(Export(doc, o, name)) == "hero_01.png hero_02.png ", "%s", Names(Export(doc, o, name)).c_str());
    o.format = kExportSheet;
    CHECK(Names(Export(doc, o, name)) == "hero.png hero.json ", "%s", Names(Export(doc, o, name)).c_str());
    o.format = kExportTIFF;
    CHECK(Names(Export(doc, o, name)) == "hero.tiff ", "tiff");
    o.format = kExportTiles;
    CHECK(Names(Export(doc, o, name)) == "hero_tiles.png hero.tmj ", "%s", Names(Export(doc, o, name)).c_str());
    o.allFrames = true;
    CHECK(Names(Export(doc, o, name)) == "hero_tiles.png hero_01.tmj hero_02.tmj ", "%s", Names(Export(doc, o, name)).c_str());
    o.maps = kMapCSV;
    CHECK(Names(Export(doc, o, name)) == "hero_tiles.png hero_map1_01.csv hero_map2_01.csv hero_map1_02.csv hero_map2_02.csv ", "%s",
          Names(Export(doc, o, name)).c_str());
    o.allFrames = false, o.frame = 1;
    CHECK(Names(Export(doc, o, name)) == "hero_tiles.png hero_map1.csv hero_map2.csv ", "%s", Names(Export(doc, o, name)).c_str());
    // Ten frames or more still pad to two digits; a hundred, to three.
    doc.frames.resize(100, doc.frames[0]);
    for (Layer &l : doc.layers) l.cels.resize(100);
    o = ExportOptions();
    o.format = kExportSequence;
    std::vector<ExportFile> files = Export(doc, o, name);
    CHECK(files.size() == 100 && Names({files[0]}) == "hero_001.png " && Names({files[99]}) == "hero_100.png ", "padded");
    // Without tiles, Tileset + Map isn't offered.
    Document plain = Fixture("sample.imj");
    CHECK(!CanExport(plain, kExportTiles) && CanExport(doc, kExportTiles) && CanExport(plain, kExportGIF), "tiles only with tiles");
}

/// Deflate round-trips through zlib for every kind of data, including long runs and nothing.
static void TestDeflate() {
    uint32_t seed = 7;
    for (size_t n : {0, 1, 2, 3, 257, 258, 259, 1000, 40000, 100000}) {
        for (int style = 0; style < 4; style++) {
            Bytes in(n);
            for (size_t i = 0; i < n; i++) {
                seed = seed * 1103515245 + 12345;
                in[i] = style == 0 ? (uint8_t)(seed >> 16) : style == 1 ? 7 : style == 2 ? (uint8_t)(i / 5 % 3) : (uint8_t)(seed >> 30);
            }
            Bytes z = Deflate(in.data(), in.size());
            Bytes out = Inflate(z.data(), z.size(), n);
            CHECK(out == in || (n == 0 && z.size() > 2), "deflate %zu style %d", n, style);
            if (style == 1 && n >= 1000) CHECK(z.size() < n / 50, "runs compress: %zu to %zu", n, z.size());
        }
    }
}

void RunExportTests() {
    TestDeflate();
    TestExportNames();
    TestExportsMatchSwift();
}
