#!/usr/bin/env bash
# Host tests for the named-machine list behind /wake <name>.
#
# These compile the real wol_hosts.cpp against the real ArduinoJson (fetched into
# the CI cache), because a hand-written JSON stub would only prove that my stub
# agrees with itself. The point of the list is that the owner never types a MAC,
# so the parser has to be trusted.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
src=${1:-"$root/firmware/Bruce"}
here="$root/tests/wol-hosts"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# ArduinoJson is header-only. Use a cached copy when present, otherwise fetch the
# same tag the firmware pulls, so the test sees the same behaviour.
aj_dir="${WOL_AJ_DIR:-$root/.cache/ArduinoJson-7.0.4/src}"
if [ ! -f "$aj_dir/ArduinoJson.h" ]; then
  mkdir -p "$(dirname "$aj_dir")"
  url="https://github.com/bblanchon/ArduinoJson/archive/refs/tags/v7.0.4.tar.gz"
  if curl -fsSL "$url" -o "$tmp/aj.tgz" 2>/dev/null; then
    tar xzf "$tmp/aj.tgz" -C "$tmp"
    mkdir -p "$aj_dir"
    cp -r "$tmp/ArduinoJson-7.0.4/src/." "$aj_dir/"
  else
    echo "wol-hosts: cannot obtain ArduinoJson (no network and no cache at $aj_dir)"
    echo "wol-hosts: set WOL_AJ_DIR to an ArduinoJson src directory to run offline"
    exit 1
  fi
fi

inc=(-I"$here" -I"$aj_dir" -I"$src/src")

g++ -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  "${inc[@]}" "$here/test.cpp" "$src/src/modules/wol/wol_hosts.cpp" -o "$tmp/hosts"
"$tmp/hosts"

g++ -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  "${inc[@]}" "$here/command-test.cpp" "$src/src/modules/wol/wol_hosts.cpp" -o "$tmp/commands"

# The WebUI route logic: save / set default / delete, against the same helpers.
g++ -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer \
  "${inc[@]}" "$here/route-test.cpp" "$src/src/modules/wol/wol_hosts.cpp" -o "$tmp/routes"
"$tmp/routes"
"$tmp/commands"

echo "named-machine list: parser, order, limits and command routing OK"
