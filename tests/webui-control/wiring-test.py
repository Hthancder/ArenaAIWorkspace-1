from pathlib import Path
import sys
root = Path(sys.argv[1])
web = (root / 'src/core/wifi/webInterface.cpp').read_text()
menu = (root / 'src/core/menu_items/ConfigMenu.cpp').read_text()
settings = (root / 'src/core/settings.cpp').read_text()
quick = (root / 'src/core/menu_items/QuickMenu.cpp').read_text()
wifi = (root / 'src/core/menu_items/WifiMenu.cpp').read_text()
assert 's_webUiCancelRequested && isWebUIActive) stopWebUi()' in web
assert 'if (server || isWebUIActive) { s_webUiQueued = false; return true; }' in web
assert 'xTaskCreate(wifiSwitchStaTask' in web and 'Unable to start WiFi switch task' in web
assert 'xTaskCreate(webUiAutoStartTask' in web and 's_webUiQueued = false;' in web[web.index('void startWebUiBackgroundTask'):]
assert 'bruceConfig.webUiAutoStart || bruceConfig.startupApp == "WebUI"' in menu
assert 'if (bruceConfig.startupApp == "WebUI") bruceConfig.setStartupApp("")' in web
assert 'toggleWebUiAutoStartFromMenu()' in menu
assert 'if (appName == "WebUI") continue;' in settings
assert 'case 4: loopOptionsWebUi();' in quick
assert 'stopWebUiFromMenu(true)' in wifi
assert 'static std::atomic<bool> sdProbeAttempted{false};' in web
assert '!sdProbeAttempted.exchange(true)' in web
assert 'if (!fs && LittleFS.exists("/BruceWebUI/" + filename)) fs = &LittleFS;' in web
mdns_start = web[web.index('static bool startMdnsResponder() {'):]
mdns_board_guard = mdns_start[:mdns_start.index('void configureWebServer()')]
assert '#if defined(DSOLUTION_183_2MIC)' in mdns_board_guard
assert 'mDNS disabled on DSolution; use the displayed LAN IP' in mdns_board_guard
assert mdns_board_guard.index('return false;') < mdns_board_guard.index('#else') < mdns_board_guard.index('MDNS.begin(')
portal = (root / 'src/modules/wifi/evil_portal.cpp').read_text()
assert 'printFootnote("Deauth not configured")' in portal
assert 'printFootnote("Deauth paused")' in portal
print('WebUI startup and entry-point wiring regression checks passed')
