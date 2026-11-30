// Mac OS Roman, the classic Mac's text encoding, and Unicode.
#pragma once
#include "Document.h"

namespace immij {

/// How a newer Immij reads a Mac OS Roman name, in UTF-8.
Bytes UTF8FromMacRoman(const Bytes &macRoman);

}  // namespace immij
