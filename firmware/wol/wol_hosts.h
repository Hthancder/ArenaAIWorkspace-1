#ifndef __WOL_HOSTS_H__
#define __WOL_HOSTS_H__
#if !defined(LITE_VERSION)

#include <Arduino.h>

/**
 * Named machines for Wake-on-LAN.
 *
 * The owner should never have to read a MAC address off a laptop and type it
 * into Telegram. Instead a machine is saved once with a short name ("desktop",
 * "nas") and the bot works from that name: /wake desktop.
 *
 * The list lives in bruceConfig.wolHosts as JSON text:
 *   [{"name":"desktop","mac":"AA:BB:CC:DD:EE:FF"}, ...]
 * JSON keeps it one config field, survives reordering, and is easy for the WebUI
 * to read and write.
 *
 * Everything in this file is pure string work: no radio, no flash, no display.
 * That is deliberate so the parsing can be tested on a host.
 */
namespace wolhosts {

/** Longest accepted name. Short enough to type on a phone, long enough to read. */
constexpr size_t kMaxNameLen = 20;

/** Most machines we keep. Bounds the JSON size and the reply length. */
constexpr uint8_t kMaxHosts = 8;

/** Parsed entry. `mac` is the canonical AA:BB:CC:DD:EE:FF form. */
struct Host {
    char name[kMaxNameLen + 1];
    char mac[18];
};

/**
 * Reject names that would confuse the bot parser.
 *
 * Rules: 1..kMaxNameLen chars, ASCII letters/digits/dash/underscore only, and it
 * must not look like a MAC. Spaces are refused because /wake takes one argument
 * separated by spaces, so a name with a space could never be typed back.
 *
 * @param lower When true the name is also rejected if it is not lowercase, so
 *              "Desktop" and "desktop" can never both be saved.
 */
bool isValidName(const char *name, size_t length, bool requireLower = false);

/** Lowercase a name into `out` (ASCII only). Always NUL-terminates. */
void normalizeName(const char *in, char *out, size_t outSize);

/**
 * Parse the stored JSON into `out`.
 *
 * Tolerant by design: a malformed entry is skipped instead of failing the whole
 * list, because a corrupt config must not brick the bot. Duplicate names keep
 * the first one, so an old entry cannot be shadowed by a new one silently.
 *
 * @return how many entries were written to `out` (at most maxHosts).
 */
uint8_t parseHosts(const char *json, Host *out, uint8_t maxHosts);

/** Serialize `count` entries back to JSON. */
String hostsToJson(const Host *hosts, uint8_t count);

/**
 * Add or replace one entry, keeping the list sorted by name for a stable reply.
 *
 * @param json     Current stored JSON (may be empty or malformed).
 * @param name     Name to add; must already be normalized.
 * @param mac      Canonical MAC string.
 * @param replaced Set to true when an entry with this name already existed.
 * @return the new JSON, or the input unchanged when the list is full and the
 *         name is new. Callers must surface that case instead of pretending.
 */
String setHost(const String &json, const char *name, const char *mac, bool &replaced);

/** Remove one entry by name. @return the new JSON; unchanged when not found. */
String removeHost(const String &json, const char *name);

/**
 * Look a name up.
 *
 * @param uniqueWhenOne When true and `name` is empty, a single saved host is
 *        returned: that is what makes a bare "/wake" work on a setup with one
 *        machine. With two or more hosts an empty name matches nothing, so the
 *        bot asks instead of waking a random machine.
 * @return true when a MAC was found and copied into `macOut`.
 */
bool findHost(const Host *hosts, uint8_t count, const char *name, char *macOut, size_t macSize, bool uniqueWhenOne);

/**
 * Human-readable list for a Telegram reply.
 *
 * @param markDefault Name to prefix with ">" so the owner sees which machine a
 *        bare /wake would hit.
 */
String formatHostList(const Host *hosts, uint8_t count, const char *markDefault);

} // namespace wolhosts

#endif // LITE_VERSION
#endif
