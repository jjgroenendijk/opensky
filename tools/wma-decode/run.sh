#!/bin/sh
# Build the WMA and Bink test tool when a source changed, then run it with the given arguments.
# The program lands in the gitignored .cache/, and the sound file where you say.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
decoder="$root/src/Sources/OpenSkyFormatsAudio/WMA"
tool="$root/.cache/wma-decode"
if [ ! -x "$tool" ] ||
  [ -n "$(find "$decoder" "$root/tools/wma-decode" -name '*.swift' -newer "$tool")" ]; then
  mkdir -p "$root/.cache"
  xcrun swiftc -O -swift-version 5 -enable-upcoming-feature InternalImportsByDefault \
    "$root/tools/wma-decode/main.swift" "$root"/tools/wma-decode/bink/*.swift "$decoder"/*.swift -o "$tool"
fi
exec "$tool" "$@"
