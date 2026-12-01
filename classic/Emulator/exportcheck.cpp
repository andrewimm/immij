// exportcheck <Sprout.imj> <folder>: checks the files exporttest.py made on Mac OS 9 are, byte for
// byte, what the core exports from the same sprite here, with the Mac file types the app gives
// them. Built and run by export.sh.
#include <sys/xattr.h>
#include <fstream>
#include <iterator>
#include <stdio.h>
#include <string.h>
#include <string>
#include "../Core/Export.h"
#include "../Core/IMJ.h"

using namespace immij;

static Bytes Read(const std::string &path) {
    std::ifstream f(path, std::ios::binary);
    return Bytes(std::istreambuf_iterator<char>(f), {});
}

static int failures = 0;

static void Check(const Document &doc, ExportOptions o, const char *base, const std::string &folder) {
    Bytes name(base, base + strlen(base));
    for (const ExportFile &f : Export(doc, o, name)) {
        std::string file(f.name.begin(), f.name.end()), path = folder + "/" + file;
        Bytes got = Read(path);
        bool same = got == f.data;
        char info[32] = {0};
        getxattr(path.c_str(), "com.apple.FinderInfo", info, sizeof info, 0, 0);
        const char *type = f.kind == kFilePNG ? "PNGfogle" : f.kind == kFileGIF ? "GIFfogle" : f.kind == kFileTIFF ? "TIFFogle" : "TEXTttxt";
        bool typed = !memcmp(info, type, 8);
        printf("%s %s%s\n", same && typed ? "PASS" : "FAIL", file.c_str(),
               got.empty() ? ": missing" : !same ? ": different bytes" : !typed ? ": wrong type and creator" : "");
        failures += !(same && typed);
    }
}

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: exportcheck <Sprout.imj> <folder>\n");
        return 2;
    }
    Bytes b = Read(argv[1]);
    Document doc;
    if (ReadIMJ(b.data(), b.size(), doc, 1u << 30) != kIMJOK) {
        fprintf(stderr, "can't read %s\n", argv[1]);
        return 2;
    }
    std::string folder = argv[2];
    // As exporttest.py chooses them, in order.
    ExportOptions o;
    o.format = kExportPNG;
    Check(doc, o, "Sprout", folder);
    o.format = kExportGIF, o.scale = 2;
    Check(doc, o, "Sprout", folder);
    o.format = kExportTIFF, o.scale = 1;
    Check(doc, o, "Sprout", folder);
    o.format = kExportSequence;
    Check(doc, o, "Sprout", folder);
    o.format = kExportSheet, o.sheet.layout = kSheetGrid, o.sheet.columns = 2, o.sheet.spacing = 1, o.sheet.margin = 0;
    Check(doc, o, "Sheet", folder);
    printf("%s\n", failures ? "export: FAILED" : "export: all match");
    return failures ? 1 : 0;
}
