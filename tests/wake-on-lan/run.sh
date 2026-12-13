#!/usr/bin/env bash
# Wake-on-LAN: MAC parsing, magic packet layout, broadcast address, send counts.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
src=${1:-"$root/firmware/Bruce"}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$root/tests/wake-on-lan/test.cpp" "$tmp/"
cp -r "$root/tests/wake-on-lan/stubs" "$tmp/"
(cd "$tmp" && python3 "$root/tests/wake-on-lan/prepare.py" "$src")
g++ -std=c++17 -Wall -Wextra -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I"$tmp/stubs" -I"$tmp" "$tmp/test.cpp" -o "$tmp/t"
"$tmp/t"
