/**
 * @file latency_conf_test.c
 * @brief Unit tests for plugin/latency_conf_inc.h: rewriting the latency
 *        lines of audio8dj.conf and describing the active setting.
 */
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "latency_conf_inc.h"

/** Renders a setting into text and returns the result in a static buffer. */
static const char *Render(const char *text, const char *preset, const char *const *overrides, int count)
{
    static char out[1024];
    assert(A8DJ_RenderLatency(text, preset, overrides, count, out, sizeof(out)) == 0);
    return out;
}

/** Describes text and returns the result in a static buffer. */
static const char *Describe(const char *text)
{
    static char out[256];
    A8DJ_DescribeLatency(text, out, sizeof(out));
    return out;
}

/** Latency lines are replaced, other lines stay, fast is spelled out, overrides follow. */
static void TestRender(void)
{
    assert(!strcmp(Render(NULL, "mid", NULL, 0), "# profile: mid\npreset=mid\n"));
    assert(!strcmp(Render("", "low", NULL, 0), "# profile: low\npreset=low\n"));
    assert(!strcmp(Render("# keep\npreset=low\nhw_latency_in_us=1200\nname=Live\nin_nbuf=6\n# profile: low\n",
                          "safe", NULL, 0),
                   "# keep\nhw_latency_in_us=1200\nname=Live\n# profile: safe\npreset=safe\n"));
    assert(!strcmp(Render("uframes=16\n nbuf = 3\nin_margin_us=1\nout_margin_us=2\nmidi_in=0\n", "fast", NULL, 0),
                   "midi_in=0\n# profile: fast\nuframes=8\nnbuf=3\nin_margin_us=500\n"));
    const char *one[] = { "in_nbuf=6" };
    assert(!strcmp(Render("preset=mid\n", "low", one, 1), "# profile: low in_nbuf=6\npreset=low\nin_nbuf=6\n"));
    const char *two[] = { "nbuf=4", "in_margin_us=300" };
    assert(!strcmp(Render(NULL, "fast", two, 2),
                   "# profile: fast nbuf=4 in_margin_us=300\nuframes=8\nnbuf=3\nin_margin_us=500\nnbuf=4\nin_margin_us=300\n"));
    assert(!strcmp(Render("# preset=mid\nname=A\n", "low", NULL, 0), "# preset=mid\nname=A\n# profile: low\npreset=low\n"));
    char tiny[16];
    assert(A8DJ_RenderLatency("name=A\n", "low", NULL, 0, tiny, sizeof(tiny)) == -1);
}

/** Presets, keys and their limits as the driver's ApplyKey accepts them. */
static void TestValid(void)
{
    assert(A8DJ_LatencyPresetValid("safe") && A8DJ_LatencyPresetValid("fast"));
    assert(!A8DJ_LatencyPresetValid("slow") && !A8DJ_LatencyPresetValid(""));
    const char *good[] = { "uframes=8", "uframes=32", "nbuf=2", "nbuf=4", "in_nbuf=2", "in_nbuf=8",
                           "in_margin_us=0", "out_margin_us=100000" };
    for (size_t i = 0; i < sizeof(good) / sizeof(good[0]); i++) assert(A8DJ_LatencyOverrideValid(good[i]));
    const char *bad[] = { "uframes=12", "uframes=40", "nbuf=1", "nbuf=5", "in_nbuf=1", "in_nbuf=9",
                          "in_margin_us=-1", "out_margin_us=100001", "preset=low", "hw_latency_in_us=5",
                          "name=x", "in_nbuf", "in_nbuf=", "in_nbuf=6x", "=6", "in_nbuf=6\nname=x" };
    for (size_t i = 0; i < sizeof(bad) / sizeof(bad[0]); i++) assert(!A8DJ_LatencyOverrideValid(bad[i]));
}

/** The description round-trips what Render writes and reads hand-made files. */
static void TestDescribe(void)
{
    assert(!strcmp(Describe(NULL), "low (default)"));
    assert(!strcmp(Describe("name=A\n# preset=mid\n"), "low (default)"));
    assert(!strcmp(Describe(Render(NULL, "mid", NULL, 0)), "mid"));
    assert(!strcmp(Describe(Render(NULL, "fast", NULL, 0)), "fast"));
    const char *one[] = { "in_nbuf=6" };
    assert(!strcmp(Describe(Render(NULL, "low", one, 1)), "custom: preset=low in_nbuf=6"));
    assert(!strcmp(Describe(Render(NULL, "fast", one, 1)), "custom: preset=fast in_nbuf=6"));
    assert(!strcmp(Describe("in_nbuf = 6\n"), "custom: in_nbuf=6"));
    assert(!strcmp(Describe("uframes=16\npreset=low\n"), "custom: uframes=16 preset=low"));
}

/** Runs all latency config tests. */
int main(void)
{
    TestRender();
    TestValid();
    TestDescribe();
    printf("PASS: latency config render, limits and description\n");
    return 0;
}
