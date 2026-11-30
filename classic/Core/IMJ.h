// Reading and writing .imj files. The format is specified in docs/IMJ.md, and this follows the
// Swift core's Core/Sources/ImmijCore/IMJ.swift check for check: classic/Tests holds files the
// Swift core wrote, and the tests require this code to read each the same way.
#pragma once
#include "Document.h"

namespace immij {

enum IMJResult { kIMJOK, kIMJNotIMJ, kIMJNewer, kIMJDamaged, kIMJTooLarge };

/// Reads a whole file. `memoryLimit` bounds the pixels it may unpack, counting each map cell as
/// four: on a classic Mac, about the free heap. On failure `why` says what was wrong.
IMJResult ReadIMJ(const uint8_t *data, size_t length, Document &out, uint32_t memoryLimit,
                  const char **why = nullptr);

/// The bytes of an .imj file. Chunks this app doesn't know are written back as they were read.
Bytes WriteIMJ(const Document &doc);

/// PackBits, as the Toolbox's PackBits and UnpackBits. Exposed for the tests.
void PackBits(const uint8_t *row, size_t count, Bytes &out);

}  // namespace immij
