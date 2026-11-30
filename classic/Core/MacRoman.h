// Mac OS Roman, the classic Mac's text encoding, and Unicode.
#pragma once
#include "Document.h"

namespace immij {

/// How a newer Immij reads a Mac OS Roman name, in UTF-8.
Bytes UTF8FromMacRoman(const Bytes &macRoman);

/// How the Swift core writes a name as Mac OS Roman: each character that has no Mac OS Roman
/// byte becomes "?", and the result stops at 255 bytes. Invalid UTF-8 counts as such characters.
Bytes MacRomanFromUTF8(const Bytes &utf8);

}  // namespace immij
