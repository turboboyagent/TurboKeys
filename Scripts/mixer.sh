#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun clang++ -target arm64-apple-macosx14.0 -std=c++17 -O3 -Wall -Wextra -c Sources/Mixer.cpp -o .build/mixer.o
