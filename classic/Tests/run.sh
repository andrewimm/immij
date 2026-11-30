#!/bin/bash
# Builds and runs the classic core's tests on this Mac, with the address and undefined-behavior
# sanitizers, against the reference files the Swift core wrote.
set -e
cd "$(dirname "$0")"
mkdir -p ../build
clang++ -std=c++17 -Wall -Wextra -Werror -g -O1 -fsanitize=address,undefined -fno-sanitize-recover=all \
    ../Core/Document.cpp ../Core/IMJ.cpp TestIMJ.cpp -o ../build/test-imj
../build/test-imj fixtures
