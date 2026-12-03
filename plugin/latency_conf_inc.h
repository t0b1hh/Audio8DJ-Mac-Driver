/**
 * @file latency_conf_inc.h
 * @brief Latency lines of audio8dj.conf, included by a8dj-ctl and the unit
 *        test (tests/latency_conf_test.c).
 *
 *   # profile: low in_nbuf=6    written by a8dj-ctl, for people reading the file
 *   preset=low                  safe | mid | low | fast
 *   in_nbuf=6                   overrides follow the preset
 *
 * The driver applies presets before single keys (usb_engine.c LoadConfig), so
 * overrides always win. The limits match usb_engine.c ApplyProfile / ApplyKey;
 * keep them in sync. Only works on text: file access is the caller's job.
 */

#ifndef A8DJ_LATENCY_CONF_INC_H
#define A8DJ_LATENCY_CONF_INC_H

#include <stdlib.h>
#include "device_name_inc.h"

/** Keys that make up a latency setting; a8dj-ctl latency replaces all of them. */
static const char *const kA8DJLatencyKeys[] = { "preset", "uframes", "nbuf", "in_nbuf", "in_margin_us", "out_margin_us" };

/** fast, spelled out so drivers that predate preset=fast still apply it. */
#define A8DJ_FAST_LINES "uframes=8\nnbuf=3\nin_margin_us=500\n"

/**
 * @param name Preset name.
 * @return Nonzero for safe, mid, low or fast.
 */
static inline int A8DJ_LatencyPresetValid(const char *name)
{
    return !strcmp(name, "safe") || !strcmp(name, "mid") || !strcmp(name, "low") || !strcmp(name, "fast");
}

/**
 * @param key Key without '='.
 * @param n   Key length.
 * @return Nonzero if key is one of kA8DJLatencyKeys.
 */
static inline int A8DJ_IsLatencyKey(const char *key, size_t n)
{
    for (size_t i = 0; i < sizeof(kA8DJLatencyKeys) / sizeof(kA8DJLatencyKeys[0]); i++)
        if (strlen(kA8DJLatencyKeys[i]) == n && !memcmp(key, kA8DJLatencyKeys[i], n)) return 1;
    return 0;
}

/**
 * Checks one override as given on the command line, e.g. "in_nbuf=6".
 *
 * @param arg "key=value" without spaces.
 * @return Nonzero if the key is a tuning key (not preset) and the value is in
 *         the range the driver accepts.
 */
static inline int A8DJ_LatencyOverrideValid(const char *arg)
{
    const char *eq = strchr(arg, '=');
    if (!eq || eq == arg || !eq[1]) return 0;
    char *end;
    long v = strtol(eq + 1, &end, 10);
    if (*end) return 0;
    size_t n = (size_t)(eq - arg);
    if (n == 7 && !memcmp(arg, "uframes", 7)) return v >= 8 && v <= 32 && v % 8 == 0;
    if (n == 4 && !memcmp(arg, "nbuf", 4)) return v >= 2 && v <= 5;
    if (n == 7 && !memcmp(arg, "in_nbuf", 7)) return v >= 2 && v <= 8;
    if ((n == 12 && !memcmp(arg, "in_margin_us", 12)) || (n == 13 && !memcmp(arg, "out_margin_us", 13)))
        return v >= 0 && v <= 100000;
    return 0;
}

/**
 * Appends a NUL-terminated string to out.
 *
 * @param out  Output buffer.
 * @param size Size of out.
 * @param used Bytes already in out; advanced.
 * @param s    Text to append.
 * @return 0, or -1 if it does not fit.
 */
static inline int A8DJ_LatencyAppend(char *out, size_t size, size_t *used, const char *s)
{
    size_t n = strlen(s);
    if (*used + n + 1 > size) return -1;
    memcpy(out + *used, s, n + 1);
    *used += n;
    return 0;
}

/**
 * Rewrites config text to the given latency setting: drops every latency line
 * and "# profile:" comment, then appends "# profile: ...", the preset (fast
 * spelled out) and the overrides. Other lines stay as they are.
 *
 * @param text      Config file contents, NULL for no file.
 * @param preset    A valid preset name.
 * @param overrides Valid overrides ("in_nbuf=6"), written in this order.
 * @param count     Number of overrides.
 * @param out       Receives the new contents.
 * @param size      Size of out.
 * @return 0, or -1 if out is too small.
 */
static inline int A8DJ_RenderLatency(const char *text, const char *preset, const char *const *overrides, int count,
                                     char *out, size_t size)
{
    if (size == 0) return -1;
    size_t used = 0;
    out[0] = 0;
    for (const char *p = text; p && *p; ) {
        const char *end = strchr(p, '\n');
        if (!end) end = p + strlen(p);
        const char *k, *v, *s = p + strspn(p, " \t");
        size_t kLen;
        int drop = !strncmp(s, "# profile:", 10) ||
                   (A8DJ_NameSplit(p, end, &k, &kLen, &v) && A8DJ_IsLatencyKey(k, kLen));
        if (!drop && A8DJ_NameAppend(out, size, &used, p, (size_t)(end - p))) return -1;
        p = *end ? end + 1 : end;
    }
    if (A8DJ_LatencyAppend(out, size, &used, "# profile: ") || A8DJ_LatencyAppend(out, size, &used, preset)) return -1;
    for (int i = 0; i < count; i++)
        if (A8DJ_LatencyAppend(out, size, &used, " ") || A8DJ_LatencyAppend(out, size, &used, overrides[i])) return -1;
    if (A8DJ_LatencyAppend(out, size, &used, "\n")) return -1;
    if (!strcmp(preset, "fast")) {
        if (A8DJ_LatencyAppend(out, size, &used, A8DJ_FAST_LINES)) return -1;
    } else if (A8DJ_LatencyAppend(out, size, &used, "preset=") || A8DJ_LatencyAppend(out, size, &used, preset) ||
               A8DJ_LatencyAppend(out, size, &used, "\n")) {
        return -1;
    }
    for (int i = 0; i < count; i++)
        if (A8DJ_LatencyAppend(out, size, &used, overrides[i]) || A8DJ_LatencyAppend(out, size, &used, "\n")) return -1;
    return 0;
}

/**
 * Describes the latency setting in config text: "low (default)" without
 * latency lines, the preset name for a single preset (or fast spelled out),
 * otherwise "custom: " and the lines in file order, fast shown as preset=fast.
 *
 * @param text Config file contents, NULL for no file.
 * @param out  Receives the description, cut to size.
 * @param size Size of out.
 */
static inline void A8DJ_DescribeLatency(const char *text, char *out, size_t size)
{
    char lines[512] = "", value[A8DJ_NAME_MAX];
    size_t used = 0;
    for (const char *p = text; p && *p; ) {
        const char *end = strchr(p, '\n');
        if (!end) end = p + strlen(p);
        const char *k, *v;
        size_t kLen;
        if (A8DJ_NameSplit(p, end, &k, &kLen, &v) && A8DJ_IsLatencyKey(k, kLen)) {
            A8DJ_NameCopy(v, (size_t)(end - v), value, sizeof(value));
            int n = snprintf(lines + used, sizeof(lines) - used, "%.*s=%s\n", (int)kLen, k, value);
            if (n > 0 && (size_t)n < sizeof(lines) - used) used += (size_t)n;
        }
        p = *end ? end + 1 : end;
    }
    if (!lines[0]) { snprintf(out, size, "low (default)"); return; }
    const char *rest = lines;
    char preset[16] = "";
    if (!strncmp(lines, A8DJ_FAST_LINES, strlen(A8DJ_FAST_LINES))) {
        strcpy(preset, "fast");
        rest += strlen(A8DJ_FAST_LINES);
    } else if (!strncmp(lines, "preset=", 7)) {
        const char *nl = strchr(lines, '\n');
        snprintf(preset, sizeof(preset), "%.*s", (int)(nl - lines - 7), lines + 7);
        if (A8DJ_LatencyPresetValid(preset)) rest = nl + 1;
        else preset[0] = 0;
    }
    if (preset[0] && !*rest) { snprintf(out, size, "%s", preset); return; }
    size_t o = (size_t)snprintf(out, size, "custom:%s%s", preset[0] ? " preset=" : "", preset);
    for (const char *p = rest; *p && o < size; ) {
        const char *nl = strchr(p, '\n');
        o += (size_t)snprintf(out + o, size - o, " %.*s", (int)(nl - p), p);
        p = nl + 1;
    }
}

#endif
