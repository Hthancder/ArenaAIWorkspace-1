#!/usr/bin/env python3
"""Extract the Telegram command parsing from firmware/wol/telegram_wol.cpp.

Only the radio-free helpers are lifted out: parseCommand, extractMacArgument and
isAllowedChat. They decide what the bot obeys, so they are the part worth
testing without a network.
"""
import sys, pathlib

src_path = pathlib.Path(sys.argv[1]) / "src/modules/wol/telegram_wol.cpp"
src = src_path.read_text()

START = '/** Extract the "/command" token'
END = "// ---------------------------------------------------------------------------\n// Telegram I/O"
try:
    a = src.index(START)
    b = src.index(END, a)
except ValueError as exc:  # pragma: no cover
    sys.exit(f"prepare.py: cannot locate the command parsing in telegram_wol.cpp ({exc})")

logic = src[a:b]
for required in ("parseCommand", "extractMacArgument", "isAllowedChat"):
    if f"void {required}" not in logic and f"bool {required}" not in logic:
        sys.exit(f"prepare.py: extracted region is missing {required}")

# The PEM must still be the real GoDaddy G2 root: a placeholder would compile but
# fail every handshake at runtime.
full = src
if "Go Daddy Root Certificate Authority - G2" not in full:
    sys.exit("prepare.py: the embedded CA is not the GoDaddy G2 root")
if 'R"CERT(' not in full:
    sys.exit("prepare.py: the CA is not embedded as a raw string literal")

pathlib.Path("logic.inc").write_text(logic)
print(f"extracted command parsing ({len(logic)} B)")
