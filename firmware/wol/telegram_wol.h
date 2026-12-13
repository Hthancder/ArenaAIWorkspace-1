#ifndef __TELEGRAM_WOL_BOT_H__
#define __TELEGRAM_WOL_BOT_H__
#if !defined(LITE_VERSION)

#include <Arduino.h>

/**
 * Telegram bot that wakes machines on the local network.
 *
 * Why a bot and not port forwarding: a Wake-on-LAN packet is a layer-2
 * broadcast and cannot cross a router, and this board sits behind whatever NAT
 * the ISP provides (CGNAT included). Instead the board DIALS OUT to
 * api.telegram.org over HTTPS, so nothing on the home network is exposed and no
 * inbound port is needed. Phone anywhere -> Telegram -> board -> magic packet.
 *
 * Menu entry: telegramMenu() in WifiMenu. The worker lives in its own task so
 * the screen keeps responding; TLS needs roughly 8 KB of stack.
 */
namespace wolbot {

/** Long-poll window asked of Telegram. Telegram holds the request open that long. */
constexpr uint16_t kPollSeconds = 20;

/** Extra task stack. TLS handshake for api.telegram.org needs the headroom. */
constexpr uint32_t kTaskStack = 10240;

/** Task priority. Lower than the UI task: the bot must never starve the screen. */
constexpr uint8_t kTaskPriority = 1;

/** Refuse to start below this much free heap; a TLS session would fail anyway. */
constexpr uint32_t kMinFreeHeap = 80000;

/** MAC parsing and magic packet building are shared with the LAN menu. */
bool isRunning();
void stop();

/**
 * Menu: configure the token and chat id, start and stop the worker.
 * The token is not printed back on screen; only its length is shown.
 */
void telegramMenu();

} // namespace wolbot

#endif // LITE_VERSION
#endif
