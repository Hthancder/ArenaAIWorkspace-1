#!/usr/bin/env bash
# Telegram WoL bot: command parsing, argument extraction, chat-id allowlist.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
src=${1:-"$root/firmware/Bruce"}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$root/tests/telegram-wol/test.cpp" "$tmp/"
cp -r "$root/tests/telegram-wol/stubs" "$tmp/"
(cd "$tmp" && python3 "$root/tests/telegram-wol/prepare.py" "$src")
g++ -std=c++17 -Wall -Wextra -fsanitize=address,undefined -fno-omit-frame-pointer \
  -I"$tmp/stubs" -I"$tmp" "$tmp/test.cpp" -o "$tmp/t"
"$tmp/t"
