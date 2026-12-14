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
 * the screen keeps responding; its stack prefers PSRAM on supported boards.
 */
namespace wolbot {

/** Long-poll window asked of Telegram. Telegram holds the request open that long. */
constexpr uint16_t kPollSeconds = 20;

/** HTTP read timeout must outlast Telegram's long-poll plus TLS/transfer overhead. */
constexpr uint16_t kReadTimeoutSeconds = kPollSeconds + 20;

/** Extra task stack. Placed in PSRAM when available to preserve internal TLS heap. */
constexpr uint32_t kTaskStack = 10240;

/** Task priority. Lower than the UI task: the bot must never starve the screen. */
constexpr uint8_t kTaskPriority = 1;

/** Refuse to start below this much free heap; a TLS session would fail anyway. */
constexpr uint32_t kMinFreeHeap = 80000;

/** MAC parsing and magic packet building are shared with the LAN menu. */
bool isRunning();

/** Short one-word worker state for the WebUI ("polling", "ok", "waiting wifi"). */
const char *statusText();

/**
 * Start the worker with the stored token and chat id.
 *
 * @return false when the token or chat id is missing, RAM is too low, or the
 *         task could not be created. Does not touch the radio: the caller is
 *         responsible for being on Wi-Fi. Idempotent while already running.
 */
bool start();

/**
 * Tell a running worker that the token or chat id changed, so it re-reads them
 * on its next loop instead of polling with the old token until restarted.
 * Safe to call from the HTTP task: it only sets a flag.
 */
void applyConfig();

/**
 * Ask the worker to stop without waiting. Returns immediately.
 *
 * This is the one the HTTP handler uses: blocking the AsyncTCP task for a
 * second stalls every other request, including the OTA uploads.
 */
void requestStop();

/**
 * Ask the worker to stop and wait briefly for the ACK. Returns as soon as the worker ACKs (<= about 1 s) or
 * after a short timeout; the worker may still be finishing an in-flight poll,
 * so isRunning() can be true for a moment afterwards. Never call from an ISR.
 */
void stop();

/** True once the worker has acknowledged a stop and is about to exit. */
bool stopAcked();

/** Increments on every stop(), so the UI can tell "stopped again" from "still stopped". */
uint32_t stopEpoch();

/**
 * Menu: configure the token and chat id, start and stop the worker.
 * The token is not printed back on screen; only its length is shown.
 */
void telegramMenu();

} // namespace wolbot

#endif // LITE_VERSION
#endif
