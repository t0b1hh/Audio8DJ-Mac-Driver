/**
 * @file midi_notes.h
 * @brief Held-note tracking and the MIDI panic message, used by the MIDI
 *        agent (tools/a8dj-midid.c), a8dj-ctl midiburst and the unit test
 *        (tests/midi_notes_test.c).
 *
 * A8DJ_NotesTrack follows a MIDI byte stream (running status, real-time bytes
 * anywhere, SysEx skipped) and remembers which notes are held and on which
 * channels the sustain pedal is down. A8DJ_NotesRelease turns that into the
 * messages that end exactly those notes, so switching a direction off leaves
 * nothing hanging. One state per stream; not thread-safe.
 */

#ifndef A8DJ_MIDI_NOTES_H
#define A8DJ_MIDI_NOTES_H

#include <stddef.h>
#include <stdint.h>
#include <string.h>

/** Bytes A8DJ_NotesRelease writes at most: every note off, 16 pedals, 16 × CC 123. */
#define A8DJ_NOTES_RELEASE_MAX (16 * 128 * 3 + 16 * 3 + 16 * 3)
/** Bytes of A8DJ_NotesPanic: per channel 8n + 128 × (kk 00) and four controllers. */
#define A8DJ_NOTES_PANIC_SIZE  (16 * (1 + 128 * 2 + 4 * 3))

/** Held notes and parser state of one MIDI stream. */
typedef struct {
    uint8_t  held[16][16];   ///< bit k of held[ch][k / 8]: note k held on channel ch
    uint16_t sustain;        ///< bit ch: sustain pedal (CC 64 >= 64) down on channel ch
    uint8_t  status;         ///< running status, 0 if none
    uint8_t  data[2];        ///< data bytes collected for status
    int      have;           ///< number of bytes in data
    int      inSysex;        ///< nonzero between F0 and its end
} A8DJ_Notes;

/**
 * Applies one complete channel message.
 *
 * @param notes  State.
 * @param status Status byte 0x80..0xEF.
 * @param d1     First data byte.
 * @param d2     Second data byte (0 for one-byte messages).
 */
static inline void A8DJ_NotesApply(A8DJ_Notes *notes, uint8_t status, uint8_t d1, uint8_t d2)
{
    int ch = status & 0x0F;
    uint8_t bit = (uint8_t)(1u << (d1 & 7));
    switch (status & 0xF0) {
    case 0x90:
        if (d2) { notes->held[ch][d1 >> 3] |= bit; break; }
        /* fall through: velocity 0 is a note off */
    case 0x80:
        notes->held[ch][d1 >> 3] &= (uint8_t)~bit;
        break;
    case 0xB0:
        if (d1 == 64) {
            if (d2 >= 64) notes->sustain |= (uint16_t)(1u << ch);
            else notes->sustain &= (uint16_t)~(1u << ch);
        }
        break;
    default:
        break;
    }
}

/**
 * Follows a chunk of a MIDI byte stream; state carries over between calls.
 *
 * @param notes State.
 * @param bytes Raw MIDI bytes.
 * @param count Number of bytes.
 */
static inline void A8DJ_NotesTrack(A8DJ_Notes *notes, const uint8_t *bytes, size_t count)
{
    for (size_t i = 0; i < count; i++) {
        uint8_t b = bytes[i];
        if (b >= 0xF8) continue;                          // real time, allowed anywhere
        if (b >= 0xF0) {                                  // system common clears running status
            notes->inSysex = b == 0xF0;
            notes->status = 0;
            notes->have = 0;
            continue;
        }
        if (b & 0x80) {
            notes->inSysex = 0;
            notes->status = b;
            notes->have = 0;
            continue;
        }
        if (notes->inSysex || !notes->status) continue;
        notes->data[notes->have++] = b;
        int need = (notes->status & 0xE0) == 0xC0 ? 1 : 2;   // C0/D0 carry one data byte
        if (notes->have == need) {
            A8DJ_NotesApply(notes, notes->status, notes->data[0], need == 2 ? notes->data[1] : 0);
            notes->have = 0;
        }
    }
}

/**
 * Writes the messages that end everything the state holds, then clears it:
 * a note off (8n kk 00) per held note, CC 64 = 0 on channels with the pedal
 * down, and CC 123 = 0 on all 16 channels as a fallback. Full three-byte
 * messages, no running status.
 *
 * @param notes State; cleared afterwards, parser state included.
 * @param out   Receives the messages.
 * @param size  Size of out; A8DJ_NOTES_RELEASE_MAX always fits.
 * @return Bytes written; messages that do not fit are left out.
 */
static inline size_t A8DJ_NotesRelease(A8DJ_Notes *notes, uint8_t *out, size_t size)
{
    size_t used = 0;
    for (int ch = 0; ch < 16; ch++)
        for (int k = 0; k < 128; k++)
            if ((notes->held[ch][k >> 3] >> (k & 7)) & 1 && used + 3 <= size) {
                out[used++] = (uint8_t)(0x80 | ch);
                out[used++] = (uint8_t)k;
                out[used++] = 0;
            }
    for (int ch = 0; ch < 16; ch++)
        if ((notes->sustain >> ch) & 1 && used + 3 <= size) {
            out[used++] = (uint8_t)(0xB0 | ch);
            out[used++] = 64;
            out[used++] = 0;
        }
    for (int ch = 0; ch < 16 && used + 3 <= size; ch++) {
        out[used++] = (uint8_t)(0xB0 | ch);
        out[used++] = 123;
        out[used++] = 0;
    }
    memset(notes, 0, sizeof(*notes));
    return used;
}

/**
 * Writes the panic message, independent of any state. Per channel n, with
 * running status: 8n and a note off for all 128 notes, then CC 64 (sustain
 * off), CC 120 (all sound off), CC 121 (reset all controllers) and CC 123
 * (all notes off), each 0.
 *
 * @param out  Receives the bytes.
 * @param size Size of out.
 * @return A8DJ_NOTES_PANIC_SIZE, or 0 if out is too small.
 */
static inline size_t A8DJ_NotesPanic(uint8_t *out, size_t size)
{
    static const uint8_t controllers[4] = { 64, 120, 121, 123 };
    if (size < A8DJ_NOTES_PANIC_SIZE) return 0;
    size_t used = 0;
    for (int ch = 0; ch < 16; ch++) {
        out[used++] = (uint8_t)(0x80 | ch);
        for (int k = 0; k < 128; k++) { out[used++] = (uint8_t)k; out[used++] = 0; }
        for (int c = 0; c < 4; c++) {
            out[used++] = (uint8_t)(0xB0 | ch);
            out[used++] = controllers[c];
            out[used++] = 0;
        }
    }
    return used;
}

#endif
