#!/usr/bin/env python3
"""Extract the WoL logic from firmware/wol/wol.cpp for host tests.

The tests must run the code that ships, so the pure functions are lifted out of
the module rather than copied: parseMac, buildMagicPacket, currentBroadcast and
sendMagicPacket contain no display or menu calls and compile on a host.
"""
import sys, pathlib

src_path = pathlib.Path(sys.argv[1]) / "src/modules/wol/wol.cpp"
src = src_path.read_text()

START = "bool parseMac("
# The extracted slice must stop before the code that needs ESP-IDF (ARP table,
# display). It used to key on the "struct WolHost" declaration, but that struct
# now lives in the header so the WebUI can share it; key on the next real marker
# instead and fail loudly if neither is present.
# The pure section ends where code that needs ESP-IDF begins. Several markers are
# accepted because this boundary has already moved twice (WolHost and formatMac
# were promoted to the header for the WebUI). Matching on the *first* line that
# needs the radio is more durable than on a helper's name.
_END_CANDIDATES = (
    "namespace {\n\nbool ensureStaConnected(",
    "namespace {\n\nString formatMac(",
    "namespace {\n\nstruct WolHost",
)
try:
    a = src.index(START)
except ValueError as exc:  # pragma: no cover
    sys.exit(f"prepare.py: cannot locate the WoL logic in wol.cpp ({exc})")

b = -1
for marker in _END_CANDIDATES:
    try:
        b = src.index(marker, a)
        break
    except ValueError:
        continue
if b < 0:  # pragma: no cover
    sys.exit("prepare.py: cannot find the end of the pure WoL section in wol.cpp")

logic = src[a:b]
for required in ("buildMagicPacket", "currentBroadcast", "sendMagicPacket"):
    if required not in logic:
        sys.exit(f"prepare.py: extracted region is missing {required}")

pathlib.Path("logic.inc").write_text(logic)
print(f"extracted WoL logic ({len(logic)} B)")
