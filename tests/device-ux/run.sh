#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
src=${1:-"$root/firmware/Bruce"}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
g++ -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -DDSOLUTION_183_2MIC \
  -I"$root/tests/device-ux/stubs" -I"$src/src" \
  "$src/src/core/dsolution_ux.cpp" "$root/tests/device-ux/audio-test.cpp" -o "$tmp/audio-test"
"$tmp/audio-test"
g++ -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -DDSOLUTION_183_2MIC \
  -I"$root/tests/device-ux/stubs" -I"$src/src" \
  "$src/src/core/menu_items/QuickMenu.cpp" "$root/tests/device-ux/quick-test.cpp" -o "$tmp/quick-test"
"$tmp/quick-test"
node "$root/tests/device-ux/wol-webui-test.js" "$src/embedded_resources/web_interface/index.js" "$src/embedded_resources/web_interface/index.html"
node "$root/tests/device-ux/wol-webui-test.js" "$root/_preview_webui/index.js" "$root/_preview_webui/index.html"
node "$root/tests/device-ux/web-test.js" "$src/embedded_resources/web_interface/index.js" "$src/embedded_resources/web_interface/index.html"
python3 "$root/tests/device-ux/firmware-safety-test.py" "$src"
python3 "$root/tests/device-ux/capture-race-test.py" "$src"
python3 "$root/tests/device-ux/consistency-test.py" "$src"
node "$root/tests/device-ux/ui-dedup-test.js" "$src/embedded_resources/web_interface/index.js" "$src/embedded_resources/web_interface/index.html"
node "$root/tests/device-ux/ui-dedup-test.js" "$root/_preview_webui/index.js" "$root/_preview_webui/index.html"
node "$root/tests/device-ux/ui-safety-test.js" "$src/embedded_resources/web_interface/index.js" "$src/embedded_resources/web_interface/index.html" "$src/embedded_resources/web_interface/qr_local.js"
node "$root/tests/device-ux/ui-safety-test.js" "$root/_preview_webui/index.js" "$root/_preview_webui/index.html" "$root/_preview_webui/qr_local.js"
node "$root/tests/device-ux/subtab-test.js" "$src/embedded_resources/web_interface/index.js" "$src/embedded_resources/web_interface/index.html"
node "$root/tests/device-ux/subtab-test.js" "$root/_preview_webui/index.js" "$root/_preview_webui/index.html"
node "$root/tests/device-ux/studio-form-test.js" "$src/embedded_resources/web_interface/index.js"
node "$root/tests/device-ux/studio-form-test.js" "$root/_preview_webui/index.js"
node "$root/tests/device-ux/studio-workflow-test.js" "$src/embedded_resources/web_interface/index.js" "$src/embedded_resources/web_interface/index.html"
node "$root/tests/device-ux/studio-workflow-test.js" "$root/_preview_webui/index.js" "$root/_preview_webui/index.html"
node "$root/tests/device-ux/studio-refresh-test.js" "$src/embedded_resources/web_interface/index.js"
node "$root/tests/device-ux/studio-refresh-test.js" "$root/_preview_webui/index.js"

node "$root/tests/device-ux/file-ux-test.js" "$src/embedded_resources/web_interface/index.js"

g++ -std=c++17 -Wall -Wextra -Werror -I"$src/src" "$root/tests/device-ux/pet-layout-test.cpp" -o "$tmp/pet-layout-test"
"$tmp/pet-layout-test"
python3 "$root/tests/device-ux/prepare-sound-test.py"
node "$root/tests/device-ux/wav-browser-test.js" "$src/embedded_resources/web_interface/index.js"
python3 "$root/tests/device-ux/theme-test.py" "$src"
