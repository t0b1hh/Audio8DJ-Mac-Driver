/**
 * @file midi_notes_test.c
 * @brief Unit test for plugin/midi_notes.h: held-note tracking, the release
 *        on switching a direction off, and the panic message.
 */

#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "midi_notes.h"

static uint8_t gOut[A8DJ_NOTES_RELEASE_MAX];

/**
 * Feeds bytes and returns the release.
 *
 * @param notes State.
 * @param bytes Stream bytes.
 * @param n     Number of bytes.
 * @return Bytes in gOut.
 */
static size_t Release(A8DJ_Notes *notes, const uint8_t *bytes, size_t n)
{
    A8DJ_NotesTrack(notes, bytes, n);
    return A8DJ_NotesRelease(notes, gOut, sizeof(gOut));
}

/** Checks that gOut ends with CC 123 = 0 on all 16 channels. */
static void AssertAllNotesOffTail(size_t used)
{
    assert(used >= 48);
    for (int ch = 0; ch < 16; ch++) {
        const uint8_t *m = gOut + used - 48 + ch * 3;
        assert(m[0] == (0xB0 | ch) && m[1] == 123 && m[2] == 0);
    }
}

/** Note on/off, velocity 0, running status, real time inside a message, SysEx. */
static void TestTrack(void)
{
    A8DJ_Notes notes = {0};
    const uint8_t onOff[] = { 0x90, 60, 100, 0x80, 60, 0 };
    assert(Release(&notes, onOff, sizeof(onOff)) == 48);                  // nothing held: CC 123 only

    const uint8_t held[] = { 0x91, 64, 90 };
    size_t used = Release(&notes, held, sizeof(held));
    assert(used == 3 + 48 && !memcmp(gOut, "\x81\x40\x00", 3));
    AssertAllNotesOffTail(used);

    const uint8_t velocityZero[] = { 0x90, 60, 100, 0x90, 60, 0 };
    assert(Release(&notes, velocityZero, sizeof(velocityZero)) == 48);

    // Running status, split across calls, with a clock byte inside a message.
    const uint8_t a[] = { 0x92, 1, 10, 2 }, b[] = { 0xF8, 20, 3, 30 };
    A8DJ_NotesTrack(&notes, a, sizeof(a));
    used = Release(&notes, b, sizeof(b));
    assert(used == 9 + 48 && !memcmp(gOut, "\x82\x01\x00\x82\x02\x00\x82\x03\x00", 9));

    // SysEx ends running status: its contents and data after F7 are no notes.
    const uint8_t sysex[] = { 0x90, 60, 1, 0xF0, 61, 100, 0xF7, 62, 100, 0x93, 5, 50 };
    used = Release(&notes, sysex, sizeof(sysex));
    assert(used == 6 + 48 && !memcmp(gOut, "\x80\x3C\x00\x83\x05\x00", 6));

    // Data bytes without a status are ignored; program change has one data byte.
    const uint8_t loose[] = { 60, 100, 0xC0, 5, 0x90, 70, 1 };
    used = Release(&notes, loose, sizeof(loose));
    assert(used == 3 + 48 && !memcmp(gOut, "\x80\x46\x00", 3));
}

/** Pedal down: note offs first, then CC 64 = 0 on that channel, then CC 123. */
static void TestSustain(void)
{
    A8DJ_Notes notes = {0};
    const uint8_t pedal[] = { 0xB4, 64, 127, 0x94, 50, 80, 0x84, 50, 0 };   // note released, pedal still holds it
    size_t used = Release(&notes, pedal, sizeof(pedal));
    assert(used == 3 + 48 && !memcmp(gOut, "\xB4\x40\x00", 3));

    const uint8_t pedalUp[] = { 0xB4, 64, 127, 0xB4, 64, 0 };
    assert(Release(&notes, pedalUp, sizeof(pedalUp)) == 48);
}

/** Release order, the cleared state and the size bound. */
static void TestRelease(void)
{
    A8DJ_Notes notes = {0};
    const uint8_t two[] = { 0x9F, 127, 1, 0x90, 0, 1, 0xBF, 64, 64 };
    size_t used = Release(&notes, two, sizeof(two));
    assert(used == 9 + 48);
    assert(!memcmp(gOut, "\x80\x00\x00\x8F\x7F\x00\xBF\x40\x00", 9));    // channel order, then the pedal
    assert(A8DJ_NotesRelease(&notes, gOut, sizeof(gOut)) == 48);           // a second release: CC 123 only

    for (int ch = 0; ch < 16; ch++) {                                      // everything held, all pedals down
        uint8_t m[3] = { (uint8_t)(0xB0 | ch), 64, 127 };
        A8DJ_NotesTrack(&notes, m, 3);
        for (int k = 0; k < 128; k++) {
            uint8_t on[3] = { (uint8_t)(0x90 | ch), (uint8_t)k, 1 };
            A8DJ_NotesTrack(&notes, on, 3);
        }
    }
    used = A8DJ_NotesRelease(&notes, gOut, sizeof(gOut));
    assert(used == A8DJ_NOTES_RELEASE_MAX);
    AssertAllNotesOffTail(used);

    uint8_t small[10];
    const uint8_t one[] = { 0x90, 60, 1 };
    A8DJ_NotesTrack(&notes, one, sizeof(one));
    assert(A8DJ_NotesRelease(&notes, small, sizeof(small)) == 9);          // whole messages only
}

/** Panic: size, running status per channel, controller order. */
static void TestPanic(void)
{
    static uint8_t panic[A8DJ_NOTES_PANIC_SIZE];
    assert(A8DJ_NotesPanic(panic, sizeof(panic) - 1) == 0);
    assert(A8DJ_NotesPanic(panic, sizeof(panic)) == 4304);
    for (int ch = 0; ch < 16; ch++) {
        const uint8_t *p = panic + ch * 269;
        assert(p[0] == (0x80 | ch));
        for (int k = 0; k < 128; k++) assert(p[1 + k * 2] == k && p[2 + k * 2] == 0);
        const uint8_t cc[4] = { 64, 120, 121, 123 };
        for (int c = 0; c < 4; c++)
            assert(p[257 + c * 3] == (0xB0 | ch) && p[258 + c * 3] == cc[c] && p[259 + c * 3] == 0);
    }
}

/** Runs all held-note tests. */
int main(void)
{
    TestTrack();
    TestSustain();
    TestRelease();
    TestPanic();
    printf("PASS: MIDI held notes (running status, velocity 0, sustain, SysEx), release order and panic message\n");
    return 0;
}
