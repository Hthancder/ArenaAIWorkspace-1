#!/usr/bin/env python3
"""Regression locks for the UI/UX consistency sweep.

Every check pins a concrete defect that used to exist in the firmware, so a
future edit that reintroduces it fails here instead of on the device.
"""
import re, sys, pathlib

src = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "firmware/Bruce")
fails = []

def read(rel):
    return (src / rel).read_text(encoding="utf-8", errors="ignore")

def check(name, ok, detail=""):
    if not ok:
        fails.append(f"{name}: {detail}")

NON_ASCII = re.compile(r"[^\x00-\x7F]")

# 1) The panel font is a bitmap ASCII font (LovyanGFX default; DisplayDrivers never
#    calls setFont), so a non-ASCII menu label or drawn status string is garbage.
ui_files = ["src/modules/ble/ble_spam.cpp", "src/core/menu_items/QuickMenu.cpp", "src/modules/others/tururururu.cpp"]
for rel in ui_files:
    txt = read(rel)
    for i, line in enumerate(txt.splitlines(), 1):
        s = line.strip()
        if not s.startswith(("options.push_back", "{ \"", '{"')) and "push_back(\"" not in s:
            continue
        for m in re.finditer(r'"((?:[^"\\]|\\.){2,80})"', s):
            if NON_ASCII.search(m.group(1)):
                fails.append(f"{rel}:{i}: non-ASCII menu label {m.group(1)!r} cannot render")

# 2) Button hints must come from one place, tuned to this 3-button board.
flags = read("include/precompiler_flags.h")
for macro in ["UI_HINT_SELECT", "UI_HINT_BACK", "UI_HINT_LIST", "UI_HINT_STOP"]:
    check(f"hint macro {macro}", f"#define {macro}" in flags, "missing from precompiler_flags.h")
check("BTN_ALIAS wired into hints", 'UI_HINT_SELECT BTN_ALIAS' in flags or 'BTN_ALIAS' in flags.split("UI_HINT_SELECT")[1][:80], "hints must use BTN_ALIAS")

# No source file may hardcode a keyboard-only hint: this board has three
# physical buttons (Prev/Next/Sel), so "Click", "ESC" and a bare "SEL " prefix
# in a footer are all wrong. Serial-console prompts are exempt -- they really
# are typed on a PC.
SERIAL = {"src/core/connect/serial_commands.cpp", "src/core/serial_commands/wifi_commands.cpp"}
HINT_CALL = re.compile(r"drawString|drawCentreString|drawAlignedString|padprintln")
for path in (src / "src").rglob("*.cpp"):
    rel = str(path.relative_to(src)).replace("\\", "/")
    txt = path.read_text(encoding="utf-8", errors="ignore")
    for i, line in enumerate(txt.splitlines(), 1):
        if not HINT_CALL.search(line):
            continue
        if rel in SERIAL:
            continue
        for banned in ("Click=", "ESC=", "SEL ", "[ESC]", "SEL:"):
            if banned in line:
                check(f"hardcoded PC hint {rel}:{i}", False, f"{banned!r} in {line.strip()[:60]}")
                break

# 3) A selectable row whose callback does nothing looks like a dead button.
for path in (src / "src").rglob("*.cpp"):
    txt = path.read_text(encoding="utf-8", errors="ignore")
    for m in re.finditer(r'\{\s*"(---[^"]*---)"\s*,\s*\[\s*\]\s*\(\s*\)\s*\{\s*\}\s*\}', txt):
        check(f"dead separator row {path.relative_to(src)}", False, m.group(1))

# 4) Menu labels are clamped to the row width before drawing.
disp = read("src/core/display.cpp")
check("fitMenuLabel exists", "String fitMenuLabel(" in disp, "helper removed")
check("neighbour rows clamped", disp.count("fitMenuLabel(options[idx].label, neighborMaxChars)") == 2,
      "both neighbours must use fitMenuLabel")
check("selected row clamped", "fitMenuLabel(selLbl," in disp, "selected row must use fitMenuLabel")
hdr = read("src/core/display.h")
check("fitMenuLabel declared", "String fitMenuLabel(const String &label, int maxChars);" in hdr, "missing prototype")

# 5) Every /ota/chunk answer is JSON: the upload page parses with .json(), so a
#    plain-text 401 surfaced as "Network error" instead of "log in again".
web = read("src/core/wifi/webInterface.cpp")
start = web.index('"/ota/chunk"')
chunk = web[start:]
chunk = chunk[:chunk.index('server->on("', 10) if 'server->on("' in chunk[10:] else len(chunk)]
st = chunk.index("if (!st->authOk)")
auth_reply = chunk[st:st + 400]
check("ota/chunk 401 is JSON", "application/json" in auth_reply, "browser cannot parse plain text")

# 6) WebUI ships one language: English, like the rest of the interface.
js = read("embedded_resources/web_interface/index.js")
CJK_VI = re.compile(r"[\u00e0-\u00e3\u00e8-\u00ea\u00ec-\u00ed\u00f2-\u00f5\u00f9-\u00fa\u0103\u0111\u0129\u0169\u01a1\u01b0\u1ea0-\u1ef9]", re.I)
allowed = {"const base="}  # captive-portal page content is deliberately Vietnamese
for i, line in enumerate(js.splitlines(), 1):
    if not CJK_VI.search(line):
        continue
    if any(a in line for a in allowed):
        continue
    fails.append(f"index.js:{i}: Vietnamese UI string in an English interface: {line.strip()[:70]}")


# 7) Every OTA network step must be able to time out. /ota/commit used to be the
#    one bare fetch(): a lost reply left the page on "Verifying..." forever.
for m in re.finditer(r'fetch\(([^;]{0,400}?)\)', js):
    call = m.group(1)
    if "/ota/commit" not in call and "/ota/chunk" not in call and "/ota/begin" not in call:
        continue
    if "signal" not in call:
        fails.append(f"OTA fetch without timeout: {call[:80]}")


# 8) A POST with a body is not dispatched until the whole body has been parsed,
#    so if that never completes the handler runs never -- the browser waits on
#    "Initializing OTA slot..." and the device screen does not change at all.
#    Keep every OTA control request body-free (query string / headers only).
for m in re.finditer(r"fetch\(([^;]{0,300}?)\)", js):
    call = m.group(1)
    if "/ota/begin" not in call:
        continue
    if "method: \"POST\"" in call and ("body:" in call or "FormData" in call):
        fails.append("POST /ota/begin must not carry a body (handler would wait for it): " + call[:70])

# 9) Device-hosted assets must forbid caching: their URLs are stable across
#    firmware images, so a cached /index.js silently keeps the old WebUI alive
#    and makes every WebUI fix appear to have done nothing.
web_cpp = read("src/core/wifi/webInterface.cpp")
check(
    "WebUI assets sent with no-store",
    '"no-store"' in web_cpp and "embeddedAsset" in web_cpp,
    "embedded assets must not be cacheable",
)


# 10) The HTTP request path must not write flash/SD/Serial. isValidWebUISession()
#     runs on the AsyncWebServer task for every authenticated request and used to
#     call saveFile(), which rewrites the config to LittleFS, copies it to the SD
#     card and pretty-prints it to USB Serial. That can hold the task for seconds
#     and is exactly how /ota/begin ends up never answered.
cfg = read("src/core/config.cpp")
check(
    "no flash write on the auth path",
    "saveFile();\n    return true;" not in cfg.split("bool BruceConfig::isValidWebUISession")[1][:1400],
    "isValidWebUISession must not persist on every request",
)
check(
    "saveFile does not dump to Serial",
    "serializeJsonPretty(jsonDoc, Serial)" not in cfg,
    "a multi-KB USB-CDC dump on every config save stalls the caller",
)

# --- Wake on LAN WebUI: security invariants -----------------------------------
wol_cpp = read("src/core/wifi/webInterface.cpp")
wol_js = read("embedded_resources/web_interface/index.js")

# (11) The bot token is a secret: the GET endpoint must never send it back. It
#      may report .length() (that is how the UI says "stored, 46 chars"), but any
#      other use of the field in that handler is a leak.
cfg_get_start = wol_cpp.find('server->on("/wol/config", HTTP_GET')
cfg_get_end = wol_cpp.find('server->on("/wol/config", HTTP_POST')
cfg_get_body = wol_cpp[cfg_get_start:cfg_get_end] if cfg_get_end > cfg_get_start > 0 else ""
# Inspect every occurrence, not every line: a leak can sit on the same line as a
# legitimate .length() call (one JSON append, one length append).
leaky = []
for match in re.finditer(r"wolBotToken(\s*\.\s*length\s*\(\))?", cfg_get_body):
    if match.group(1) is None:
        leaky.append(cfg_get_body[match.start():match.start() + 40].replace("\n", " "))
check(
    "(11) /wol/config GET must not return the token",
    cfg_get_start >= 0 and cfg_get_end > cfg_get_start and not leaky,
    "GET body uses the token value: %s" % (leaky[:1] or "handler not found"),
)

# (12) Both write endpoints need the session AND the same-origin header, exactly
#      like /ux. Without the header any site could post to the board.
for endpoint in ("/wol/config", "/wol/send", "/wol/bot", "/wol/hosts"):
    seg_start = wol_cpp.find('server->on("%s", HTTP_POST' % endpoint)
    seg = wol_cpp[seg_start:seg_start + 900] if seg_start >= 0 else ""
    check(
        "(12) %s POST must require session + X-Bruce-UI" % endpoint,
        seg_start >= 0 and "checkUserWebAuth(request)" in seg and "X-Bruce-UI" in seg,
        "missing auth check or same-origin header",
    )

# (13) Writing config touches flash: refuse while an OTA is writing, else two
#      writers race for the same partition.
cfg_post = wol_cpp[wol_cpp.find('server->on("/wol/config", HTTP_POST'):]
check(
    "(13) /wol/config POST must refuse during OTA",
    "isOtaInProgress()" in cfg_post[:1200],
    "no isOtaInProgress() guard",
)

# (15) The token must not leak through any GET handler, not just /wol/config.
#      A future helper that dumps the whole config would fail here.
for match in re.finditer(r'server->on\("([^"]+)",\s*HTTP_GET,\s*\[\]\(AsyncWebServerRequest \*request\)\s*\{', wol_cpp):
    route = match.group(1)
    if "wol" not in route:
        continue
    body_start = match.end()
    body_end = wol_cpp.find("\n    });", body_start)
    body = wol_cpp[body_start:body_end]
    for hit in re.finditer(r"wolBotToken(\s*\.\s*length\s*\(\))?", body):
        check(
            "(15) %s must not return the bot token" % route,
            hit.group(1) is not None,
            "GET handler uses the token value",
        )

# (19) A function declared in a header must be defined OUTSIDE the anonymous
#      namespace, or it compiles but fails at link time with "undefined
#      reference" - exactly how wol::arpHosts() broke the release build.
wol_src = read("src/modules/wol/wol.cpp")
anon_open = wol_src.find("namespace {\n")
anon_close = wol_src.find("} // namespace\n", anon_open)
check(
    "(19) public WoL helpers are not defined inside the anonymous namespace",
    anon_open >= 0 and anon_close > anon_open
    and not (anon_open < wol_src.find("std::vector<WolHost> arpHosts()") < anon_close),
    "arpHosts() has no external linkage; the link step fails",
)

# (20) Naming a machine must be the only thing the user has to do: the bot may
#      not fall back to "send me a MAC" in its help text, and a bare /wake must be
#      handled. Both are checked against the actual strings so the promise cannot
#      quietly regress into the old workflow.
wol_bot = read("src/modules/wol/telegram_wol.cpp")
check(
    "(20) /wake takes a machine name, not a MAC",
    "/wake <name>" in wol_bot and "/wake <mac>" not in wol_bot,
    "help text still asks for a MAC",
)
check(
    "(21) bare /wake is resolved, not rejected",
    "count == 1" in wol_bot and "wolDefaultHost" in wol_bot,
    "a bare /wake has no path to a machine",
)

# (16) A running bot must die with the radio: otherwise it polls "waiting wifi"
#      forever with nothing on screen able to stop it.
wol_common = read("src/core/wifi/wifi_common.cpp")
disconnect = wol_common[wol_common.find("void wifiDisconnect()"):]
disconnect = disconnect[:disconnect.find("\n}\n")]
check(
    "(16) wifiDisconnect() must stop the Telegram bot",
    "wolbot::requestStop()" in disconnect,
    "the bot keeps polling after the radio is turned off",
)

# (17) The HTTP handler must not call the blocking variant: stop() waits up to a
#      second for the worker, which would stall every other page request.
wol_web = read("src/core/wifi/webInterface.cpp")
bot_route = wol_web[wol_web.find('server->on("/wol/bot", HTTP_POST'):]
bot_route = bot_route[:bot_route.find("\n    });")]
check(
    "(17) /wol/bot must use requestStop(), not the blocking stop()",
    "wolbot::requestStop()" in bot_route and "wolbot::stop()" not in bot_route,
    "the handler blocks the AsyncTCP task while the worker finishes a poll",
)

# (18) Saving a token must reach a running worker. Without applyConfig() the bot
#      kept polling with the old token until the user restarted it by hand.
config_route = wol_web[wol_web.find('server->on("/wol/config", HTTP_POST'):]
config_route = config_route[:config_route.find("\n    });")]
check(
    "(18) saving the bot config must notify a running worker",
    "wolbot::applyConfig()" in config_route,
    "a new token only takes effect after a manual restart",
)

# (14) Opening the dashboard must never wake a machine: /wol/send may only be
#      called from the button handler, not from wolLoad().
send_first = wol_js.find("/wol/send")
button_handler = wol_js.find('$("#wol-send")')
load_fn = wol_js.find("async function wolLoad()")
check(
    "(14) /wol/send must only be called from the button handler",
    send_first < 0 or load_fn < 0 or button_handler < send_first,
    "wolLoad() reaches /wol/send; a page load would send packets",
)

# (21)-(24) Flash writes must never happen inside an HTTP handler.
#
# saveFile() serialises the whole config, rewrites bruce.conf in LittleFS and
# mirrors it to SD when a card is mounted. Called from an AsyncWebServer
# callback it blocks the HTTP task while the browser waits for that very
# response -- the reported symptom was "pressing save freezes the board and it
# never saves". It is also reachable from the UI task, so two tasks could write
# the same file at once and truncate it.
web_src = read("src/core/wifi/webInterface.cpp")

# Split the source into route bodies: from a `server->on(` line to its closing
# `    });`, which is how every route in this file terminates.
route_bodies = []
for m in re.finditer(r"server->on\(", web_src):
    body = web_src[m.start():]
    end = body.find("\n    });")
    if end != -1:
        route_bodies.append(body[:end])

direct_saves = [
    b.splitlines()[0].strip() for b in route_bodies
    if re.search(r"bruceConfig\.saveFile\s*\(|bruceConfig\.persistConfig\s*\(", b)
]
check(
    "(21) no route may write the config file inside its handler",
    not direct_saves,
    f"blocking flash write in: {direct_saves}",
)

# (22) The Wol setters that end in saveFile() must not appear in a route at all.
#      The InRam variants exist for exactly that. This is checked per setter and
#      NOT excused by an InRam call in a sibling branch: one /wol/hosts handler
#      serves save/delete/default, so a stray setWolHosts() in one branch would
#      still block the HTTP task while the others looked correct.
savefile_setters = ["setWolHosts", "setWolDefaultHost", "setWolBotToken", "setWolBotChatId"]
offenders = []
for b in route_bodies:
    for setter in savefile_setters:
        # `setWolHostsInRam(` must not satisfy the check for `setWolHosts(`.
        if re.search(r"\b%s\s*\(" % setter, b):
            offenders.append(setter)
check(
    "(22) Wol routes must use the InRam setters",
    not offenders,
    f"routes call flash-writing setters: {sorted(set(offenders))}",
)

# (23) A queued save must actually be executed somewhere. A flag nothing drains
#      is a silent data loss bug, so require a saver task that calls persistConfig.
check(
    "(23) a queued save must have a worker that runs it",
    "persistConfig()" in web_src and "xTaskCreate(configSaveTask" in web_src,
    "webUiRequestConfigSave() has no drain path",
)

# (24) Session validation runs on every authenticated request; it must not
#     mutate webUISessions, because toJson() walks that vector during saveFile().
cfg_src = read("src/core/config.cpp")
session_fn = cfg_src[cfg_src.find("bool BruceConfig::isValidWebUISession"):]
session_fn = session_fn[:session_fn.find("\n}")]
check(
    "(24) session check must be read-only",
    "webUISessions.erase" not in session_fn and "webUISessions.push_back" not in session_fn,
    "mutating the vector that toJson() iterates is a data race with saveFile()",
)

# (25) No route may call a setter that writes flash on its own.
#
# This is the defect that made the reported bug look intermittent: the setters
# in config.cpp end in saveFile(), so a form that applies seven settings used to
# rewrite bruce.conf seven times inside one request. Rule (21) only looked for a
# literal saveFile() in the handler, and these calls hid behind a setter name.
setter_decls = {}
for m in re.finditer(r"void BruceConfig::(\w+)\([^)]*\)\s*\{", cfg_src):
    name = m.group(1)
    i = m.end()
    depth = 1
    while i < len(cfg_src) and depth:
        if cfg_src[i] == "{":
            depth += 1
        elif cfg_src[i] == "}":
            depth -= 1
        i += 1
    if "saveFile()" in cfg_src[m.end():i]:
        setter_decls[name] = True

# Setters that legitimately run from the UI/menu task are not reachable from a
# route, so only the intersection matters.
flash_setters = sorted(setter_decls)
offenders = []
for b in route_bodies:
    for setter in flash_setters:
        if re.search(r"bruceConfig\.%s\s*\(" % setter, b):
            offenders.append(setter)
check(
    "(25) routes must not call saveFile()-ending setters",
    not offenders,
    f"each of these rewrites the whole config inside the handler: {sorted(set(offenders))}",
)

# (26) The saver must not write the config while a firmware image is being
#      written. LittleFS and Update() share the same flash; an overlapped write
#      is how an OTA ends in a reboot that cannot mount the filesystem.
save_task = web_src[web_src.find("static void configSaveTask"):]
save_task = save_task[:save_task.find("\n}\n")] if save_task else ""
check(
    "(26) the config saver must wait for an OTA to finish",
    "isOtaInProgress()" in save_task,
    "configSaveTask can write LittleFS while Update() writes the app image",
)

# (27) No route may call SD.begin() directly.
#
# SD.begin() with no arguments uses the board's default SPI pins. On this board
# SDCARD_CS/SCK/MISO/MOSI are all -1 (no SD slot), so it attempts a mount that
# cannot succeed and blocks the AsyncTCP task while the browser waits. The
# portal/studio routes did this on every page load -- /portal/templates is
# requested as soon as the dashboard opens -- which is the reported "the board
# freezes the moment I open the WebUI". setupSdCard() checks the pins first and
# returns immediately when there is no card.
for rel in ["src/core/wifi/webInterface.cpp", "src/modules/wifi/evil_portal.cpp"]:
    txt = read(rel)
    bare = [
        (i, line.strip())
        for i, line in enumerate(txt.splitlines(), 1)
        if re.search(r"\bSD\.begin\s*\(\s*\)", line.split("//")[0])
    ]
    check(f"(27) {rel} must not call SD.begin() directly", not bare, str(bare[:3]))

# (28) The bot's RAM guard must measure internal RAM, not total heap.
#
# xTaskCreate takes a task stack from MALLOC_CAP_INTERNAL. On this board heap
# total includes 8 MB of PSRAM, so ESP.getFreeHeap() looked healthy while there
# was no room for the 10 KB stack, and start() failed with a message that
# guessed "low RAM?" for every cause.
bot_src = read("src/modules/wol/telegram_wol.cpp")
check(
    "(28) bot start guard must use internal RAM",
    "heap_caps_get_free_size(MALLOC_CAP_INTERNAL" in bot_src,
    "ESP.getFreeHeap() includes PSRAM, which FreeRTOS will not use for a stack",
)
check(
    "(28b) bot start must not gate on total free heap",
    "getFreeHeap() < kMinFreeHeap" not in bot_src,
    "a total-heap guard passes on PSRAM while the task allocation still fails",
)

# (29) A refused start must say which check refused. One guessed message for four
#      different causes sends the user to the wrong place.
web_route = web_src[web_src.find('server->on("/wol/bot"'):]
web_route = web_route[:web_route.find("\n    });")]
check(
    "(29) /wol/bot must report the real refusal reason",
    ("startErrorDetail()" in web_route or "startErrorText()" in web_route)
    and not any("low RAM?" in line.split("//")[0] for line in web_route.splitlines()),
    "the route still guesses instead of reporting the cause",
)

# (30) The Telegram transport must strip HTTP framing before parsing.
#
# httpsRequest() used to hand the raw "HTTP/1.1 200 OK\r\n...chunked..." message
# to deserializeJson() and to indexOf("update_id"). Both silently understood
# nothing, so the bot polled forever and never answered a single command.
# (31) The socket read timeout must outlast the long-poll window; at 15 s versus
# a 20 s hold, every quiet poll looked like a failure.
bot_src_check = read("src/modules/wol/telegram_wol.cpp")
bot_hdr = read("src/modules/wol/telegram_wol.h")
# Framing is now HTTPClient's job: getString() returns a de-chunked, de-headered
# body. The invariant that still matters is that the transport is not hand-rolled,
# because that hand-rolled version is what could not read a single reply.
check(
    "(30) bot must use a real HTTP client, not a hand-rolled socket read",
    "HTTPClient http" in bot_src_check
    and "http.POST(" in bot_src_check
    and "client.read()" not in bot_src_check,
    "a hand-rolled HTTP read lost the whole reply and looked like a refused token",
)
check(
    "(31) bot socket timeout must outlast the long-poll window",
    "kReadTimeoutSeconds" in bot_src_check
    and "setTimeout(kReadTimeoutSeconds)" in bot_src_check,
    "a read timeout shorter than kPollSeconds fails every quiet poll",
)
_read_t = re.search(r"kReadTimeoutSeconds\s*=\s*kPollSeconds\s*\+\s*(\d+)", bot_hdr)
check(
    "(31b) read timeout must exceed the poll window",
    _read_t is not None and int(_read_t.group(1)) > 0,
    "kReadTimeoutSeconds must be kPollSeconds plus a positive margin",
)

# (32) A 304 from getUpdates is the normal "nothing new" answer, not a failure.
# (36) A failed TLS connect must name the layer that failed. "connect failed"
#      covered a wrong clock, a failed DNS lookup, a blocked port and a rejected
#      certificate -- four faults with opposite fixes.
# The helper must actually be what reports the failure: keeping it defined while
# handing the user a fixed string is the exact regression this guards against.
_refused_branch = bot_src_check[
    bot_src_check.find("if (code == HTTPC_ERROR_CONNECTION_REFUSED)"):
]
_refused_branch = _refused_branch[:_refused_branch.find("} else if")]
check(
    "(36) generic secure-connect failure must be diagnosed by layer",
    "diagnoseConnectFailure(kHost)" in bot_src_check
    and "clock wrong" in bot_src_check
    and "DNS failed" in bot_src_check
    and "TCP 443 unreachable" in bot_src_check
    and "TLS handshake failed" in bot_src_check
    and "diagnoseConnectFailure(kHost)" in _refused_branch
    and "connection refused by api.telegram.org" not in _refused_branch,
    "HTTPC_ERROR_CONNECTION_REFUSED also represents DNS/TLS failure; diagnose each layer instead of claiming Telegram refused TCP",
)

# (37) This board has no RTC and nothing else runs NTP, so a cold boot starts with
#      a clock that fails every certificate. The bot must fix it, not just report.
check(
    "(37) bot must sync the clock before trusting a TLS failure",
    "bool syncClock()" in bot_src_check and "syncClock();" in bot_src_check,
    "without NTP every handshake fails after a power-off and looks like bad Wi-Fi",
)

# ESP-Claw's Telegram transport makes TLS allocations and task stacks PSRAM-aware.
# This board has 8 MB OPI PSRAM; keeping both stacks and mbedTLS in scarce internal
# SRAM left only ~38 KB for the handshake, which is the user's reported failure.
_wol_board_cfg = read("boards/dsolution-183-2mic/dsolution-183-2mic.ini")
_bot_start = bot_src_check[bot_src_check.find("StartResult startDetailed()"):]
check(
    "(42) mbedTLS and FreeRTOS may allocate TLS resources from PSRAM",
    "CONFIG_MBEDTLS_EXTERNAL_MEM_ALLOC=y" in _wol_board_cfg
    and "CONFIG_FREERTOS_TASK_CREATE_ALLOW_EXT_MEM=y" in _wol_board_cfg
    and "xTaskCreatePinnedToCoreWithCaps" in _bot_start
    and "MALLOC_CAP_SPIRAM" in _bot_start,
    "enable IDF external TLS allocation and move the persistent Telegram worker stack to PSRAM",
)

check(
    "(32) bot must treat HTTP 304 as idle, not as a poll failure",
    "code == 304" in bot_src_check and "notModified" in bot_src_check,
    "an empty 304 was counted as a failure and the state said 'poll error'",
)

# (33) The user must be able to test the Telegram link on demand. Waiting for a
#      chat message cannot distinguish a dead link from a silent one.
_web_src = read("src/core/wifi/webInterface.cpp")
check(
    "(33) WebUI must expose an on-demand Telegram link test",
    '"/wol/test"' in _web_src and "wolTransportTestTask" in _web_src,
    "without /wol/test the only signal is a message that may never arrive",
)

# (34) That test must not run on the async request handler: a failed TLS connect
#      blocks for seconds and would freeze the page.
_route_body = _web_src[_web_src.find('server->on("/wol/test", HTTP_POST'):]
_route_body = _route_body[:_route_body.find("\n    });")]
check(
    "(34) link test must run on its own task",
    "xTaskCreatePinnedToCoreWithCaps(" in _route_body and "wolTransportTestTask" in _route_body
    and "testStackCaps" in _route_body and "httpsRequest(" not in _route_body,
    "a TLS round trip inside the async handler stalls every other request",
)

# (35) Anything the header declares public must not also be defined inside the
#      anonymous namespace in the .cpp. Doing both creates two distinct entities
#      with one name, and every call becomes an ambiguous overload -- a hard
#      compile error that no host test catches, because the host tests only
#      compile the pure helpers.
def _anon_regions(text):
    regions = []
    for m in re.finditer(r"^namespace \{$", text, re.M):
        start = m.end()
        end = text.index("} // namespace", start)
        regions.append((start, end))
    return regions


_bot_cpp = read("src/modules/wol/telegram_wol.cpp")
_bot_hdr = read("src/modules/wol/telegram_wol.h")
_public = set(re.findall(r"^\s*(?:String|bool|const char \*|uint32_t|StartResult)\s+(\w+)\s*\(", _bot_hdr, re.M))
_anon = _anon_regions(_bot_cpp)
_clashes = []
for _m in re.finditer(r"^\s*(?:String|bool|const char \*|uint32_t|StartResult)\s+(\w+)\s*\(", _bot_cpp, re.M):
    _name, _pos = _m.group(1), _m.start()
    if _name in _public and any(a <= _pos < b for a, b in _anon):
        _clashes.append(_name)
check(
    "(35) public API must not be redefined in an anonymous namespace",
    not _clashes,
    "declared in the header and defined with internal linkage: " + ", ".join(sorted(set(_clashes))),
)

# (38) The link test must perform a real request. Reading the counters the bot
#      left behind reported a stale verdict -- and "UNCLEAR" -- which is worse than
#      no test at all, because it looks like an answer.
_test_task = _web_src[_web_src.find("void wolTransportTestTask(void *pv) {"):]
_test_task = _test_task[:_test_task.find("\n}\n")]
check(
    "(38) link test must make a real request, not re-read old counters",
    "wolbot::testTransport()" in _test_task
    and "wolbot::statusReport()" not in _test_task
    and "xTaskCreatePinnedToCoreWithCaps" in _web_src
    and "testStackCaps" in _web_src,
    "the test reported stale bot counters instead of attempting a connection",
)

# (39) httpBody must survive framing it did not expect. Requiring CRLFCRLF and a
#      correct chunk size returned an empty body for a valid response, and the
#      page showed "HTTP 0, error_code 0" -- two numbers that mean "matched
#      nothing", with no hint about why.
_http_body = bot_src_check[bot_src_check.find("String httpBody(const String &raw) {"):]
_http_body = _http_body[:_http_body.find("\n}\n") + 3]
# Both fixes must still be wired into the return value, not merely present: a
# variable that is computed and then ignored is exactly what slipped by before.
check(
    "(39) httpBody must tolerate LF-only and mis-sized chunks",
    "lastIndexOf" in _http_body
    and "out = out.substring(0, tail)" in _http_body
    and "bodyStart = lf + 2" in _http_body,
    "a valid response with unexpected framing is silently discarded",
)

# (40) When the reply cannot be parsed the user must see the bytes, not just two
#      zeros. This is the difference between one round trip and four.
check(
    "(40) unparseable reply must surface a redacted raw excerpt",
    "char lastRawExcerpt[200]" in bot_src_check
    and "Raw: %.110s" in bot_src_check
    and "memcpy(s_state.lastRawExcerpt" in bot_src_check,
    "two zero counters were shown instead of the response that produced them",
)
check(
    "(40b) the raw excerpt must redact the bot token",
    '"/bot<TOKEN>"' in bot_src_check,
    "the excerpt is shown in /status and must never contain the token",
)

# (41) The transport must let HTTPClient own the read loop. The hand-rolled loop
#      asked connected() before draining the buffer, so a reply that arrived with
#      the FIN was dropped and the bot answered nothing for four releases.
check(
    "(41) transport must not gate reading on client.connected()",
    "while (client.connected()" not in bot_src_check,
    "the read loop drops a response that arrives together with the FIN",
)
check(
    "(41b) an empty reply must be reported as transport, not as a parse failure",
    "empty body with HTTP %d" in bot_src_check
    and "no reply bytes at all" in bot_src_check,
    "an empty reply was reported as 'could not be parsed', pointing at the parser",
)
check(
    "(41c) every answered-but-unusable reply must be explained",
    "no reply bytes at all" in bot_src_check and "reply not parseable" in bot_src_check,
    "an empty raw excerpt was printed as 'Raw:' with nothing after it",
)

print("UI/UX consistency checks passed")

if fails:
    print("UI/UX consistency checks FAILED:")
    for f in fails:
        print("  -", f)
    sys.exit(1)
