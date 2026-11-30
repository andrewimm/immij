// The tests' one assertion, shared by every test file.
#pragma once
#include <stdio.h>
#include <string>
#include "../Core/Document.h"

inline int failures = 0, checks = 0;
#define CHECK(cond, ...)                                           \
    do {                                                           \
        checks++;                                                  \
        if (!(cond)) {                                             \
            failures++;                                            \
            printf("FAIL %s:%d: %s: ", __FILE__, __LINE__, #cond); \
            printf(__VA_ARGS__);                                   \
            printf("\n");                                          \
        }                                                          \
    } while (0)

/// The folder holding the fixtures, and reading them.
inline std::string folder = "fixtures";
immij::Bytes Load(const std::string &name);
std::string Fnv(const uint8_t *p, size_t n);
inline std::string Fnv(const immij::Bytes &b) { return Fnv(b.data(), b.size()); }
