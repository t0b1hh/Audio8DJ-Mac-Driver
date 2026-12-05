/**
 * @file a8dj-midid.c
 * @brief Per-user CoreMIDI agent. The HAL plug-in owns USB; FIFOs carry MIDI bytes.
 *
 * Publishes the virtual source "<device name> MIDI In" (bytes read from
 * FIFO_TO_HOST, reassembled into whole messages by midi_parser_inc.h) and the
 * virtual destination "<device name> MIDI Out" (packets queued and written to
 * FIFO_TO_DEV). The device name is the CoreAudio name of the driver's device,
 * checked every few seconds; the ports keep fixed unique IDs (midi_ports.h).
 *
 * Every few seconds the config file is read as well: midi_in=0 / midi_out=0
 * stop the data of one direction while the ports stay visible, and notes still
 * held are ended first (midi_notes.h). midi_out_rate brakes the output to the
 * device, which loses bytes when it gets them faster than it plays them out.
 * SIGUSR1 sends the MIDI panic to the device, past a disabled MIDI Out.
 *
 *   a8dj-midid [-v]        (-v logs every message in both directions)
 *
 * Runs until SIGINT or SIGTERM, or until a FIFO fails.
 */

#include <CoreAudio/CoreAudio.h>
#include <CoreMIDI/CoreMIDI.h>
#include <os/lock.h>
#include <stdatomic.h>
#include "midi_fifo.h"
#include "midi_notes.h"
#include "midi_queue.h"
#include "midi_ports.h"
#include "device_name_inc.h"
#include <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <mach/mach_time.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define FIFO_TO_HOST "/tmp/a8dj-midi-tohost"
#define FIFO_TO_DEV  "/tmp/a8dj-midi-todev"
#define kDeviceUID   "hnAudio8DJ:0"           ///< CoreAudio UID of the driver's device
#define NAME_CHECK_SECONDS 2                  ///< how often the device name and the config are read
#define OUT_BURST  64                         ///< bytes the brake lets through at once after a pause
#define OUT_CHUNK  48                         ///< bytes the brake waits for before a write during a burst

static MIDIClientRef   gClient;
static MIDIEndpointRef gSource;      // device -> host
static MIDIEndpointRef gDest;        // host -> device
static int             gToHostFd = -1;
static int             gToDevFd  = -1;
static int             gVerbose;
/** Bytes read from FIFO_TO_HOST. */
static unsigned long gInBytes;
/** Bytes written to FIFO_TO_DEV. */
static _Atomic unsigned long gOutBytes;
/** Host packets dropped because the output queue was full. */
static _Atomic unsigned long gDroppedPackets;
/** Packets from CoreMIDI clients waiting to be written to FIFO_TO_DEV. */
static A8DJ_MidiQueue gOutputQueue = { .mutex = PTHREAD_MUTEX_INITIALIZER };
/** Host time at which the bytes being parsed were read from the FIFO. */
static MIDITimeStamp gStamp;
/** Self-pipe that wakes the main loop's poll() when output was queued. */
static int gWake[2] = {-1, -1};
/** midi_in=0: device data does not reach the apps. Main loop only. */
static int gMidiInOff;
/** midi_out=0: app data does not reach the device. Guarded by gOutLock. */
static int gMidiOutOff;
/** Guards gMidiOutOff and gOutNotes between DestReadProc and the main loop. */
static os_unfair_lock gOutLock = OS_UNFAIR_LOCK_INIT;
/** Notes the apps hold on the device. Guarded by gOutLock. */
static A8DJ_Notes gOutNotes;
/** Notes the device holds in the apps. Main loop only. */
static A8DJ_Notes gInNotes;
/** Set by OnPanic(); the main loop queues the panic message. */
static volatile sig_atomic_t gPanic;
/** Output brake in bytes/s, 0 = off (midi_out_rate). Main loop only. */
static long gRate = A8DJ_MIDI_RATE_DEFAULT;
/** Bytes the brake allows right now, at most OUT_BURST. Main loop only. */
static double gCredit = OUT_BURST;
/** Host time gCredit was last updated. */
static uint64_t gCreditStamp;
static mach_timebase_info_data_t gTimebase;

/**
 * Parser output: delivers one complete MIDI message to the virtual source.
 *
 * Used as EMIT_FN by midi_parser_inc.h. Does nothing before the source exists
 * or for an empty message.
 *
 * @param bytes Message bytes.
 * @param n     Number of bytes.
 */
static void Emit(const uint8_t *bytes, int n)
{
    if (!gSource || n <= 0) return;
    union { max_align_t alignment; Byte bytes[4096 + 64]; } storage;
    MIDIPacketList *list = (MIDIPacketList *)storage.bytes;
    MIDIPacket *pkt = MIDIPacketListInit(list);
    // A real host time, never 0. MIDISend treats 0 as "now", but a source's
    // MIDIReceived passes the value through to every client untouched, and
    // DAWs place a recorded event by it: Cubase put every note of a take at
    // the same instant (the start), and notes still held at stop became long
    // notes up to the stop point.
    pkt = MIDIPacketListAdd(list, sizeof(storage), pkt, gStamp ? gStamp : mach_absolute_time(),
                            (ByteCount)n, bytes);
    if (pkt) MIDIReceived(gSource, list);
    if (gVerbose) {
        printf("  -> host :");
        for (int i = 0; i < n && i < 16; i++) printf(" %02X", bytes[i]);
        printf("%s\n", n > 16 ? " ..." : "");
        fflush(stdout);
    }
}

/**
 * Parser output: tracks held notes and forwards the message, unless MIDI In is off.
 *
 * @param bytes Message bytes.
 * @param n     Number of bytes.
 */
static void EmitFromDevice(const uint8_t *bytes, int n)
{
    if (gMidiInOff) return;
    A8DJ_NotesTrack(&gInNotes, bytes, (size_t)n);
    Emit(bytes, n);
}

#define EMIT_FN EmitFromDevice
#include "midi_parser_inc.h"

/**
 * CoreMIDI read proc of the virtual destination: queues host packets for the device.
 *
 * Runs on a CoreMIDI thread, so it only pushes whole packets onto
 * gOutputQueue and wakes the main loop; the FIFO write happens there. A packet
 * that does not fit is counted in gDroppedPackets. While MIDI Out is off,
 * packets are dropped; queued ones are tracked for the release on switching off.
 *
 * @param pktlist Packets sent by a client.
 * @param a       Endpoint reference context (unused).
 * @param b       Source connection context (unused).
 */
static void DestReadProc(const MIDIPacketList *pktlist, void *a, void *b)
{
    (void)a; (void)b;
    if (!pktlist) return;
    const MIDIPacket *pkt = &pktlist->packet[0];
    for (unsigned i = 0; i < pktlist->numPackets; i++) {
        if (gToDevFd >= 0 && pkt->length) {
            // One lock around check, push and tracking: the release on switching
            // off can then never be overtaken by a packet queued behind it.
            os_unfair_lock_lock(&gOutLock);
            int off = gMidiOutOff;
            int queued = !off && A8DJ_MidiQueuePush(&gOutputQueue, pkt->data, pkt->length);
            if (queued) A8DJ_NotesTrack(&gOutNotes, pkt->data, pkt->length);
            os_unfair_lock_unlock(&gOutLock);
            if (queued) {
                uint8_t wake = 1;
                // A full wake pipe is already readable; no additional wake is needed.
                (void)write(gWake[1], &wake, 1);
            } else if (!off) gDroppedPackets++;
            if (gVerbose) {
                printf("  <- host :");
                for (unsigned k = 0; k < pkt->length && k < 16; k++)
                    printf(" %02X", pkt->data[k]);
                printf("%s%s\n", pkt->length > 16 ? " ..." : "", off ? "  (MIDI Out off, dropped)" : "");
                fflush(stdout);
            }
        }
        pkt = MIDIPacketNext(pkt);
    }
}

/**
 * Creates (if needed) and opens a MIDI FIFO, logging the error on failure.
 *
 * @param path FIFO path.
 * @return File descriptor (non-blocking), or -1 on error.
 */
static int OpenFifo(const char *path)
{
    int fd = A8DJ_OpenMidiFifo(path);
    if (fd < 0) fprintf(stderr, "open FIFO %s: %s\n", path, strerror(errno));
    return fd;
}

/** Set by OnSignal() to end the main loop. */
static volatile sig_atomic_t gStop;

/**
 * Reads the CoreAudio name of the driver's device.
 *
 * @param out  Receives the name; left unchanged if the device is not published.
 * @param size Size of out.
 */
static void ReadDeviceName(char *out, size_t size)
{
    AudioObjectPropertyAddress a = { kAudioHardwarePropertyTranslateUIDToDevice,
        kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    CFStringRef uid = CFSTR(kDeviceUID);
    AudioObjectID dev = kAudioObjectUnknown;
    UInt32 sz = sizeof(dev);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, sizeof(uid), &uid, &sz, &dev) != noErr ||
        dev == kAudioObjectUnknown) return;
    a.mSelector = kAudioObjectPropertyName;
    CFStringRef name = NULL;
    sz = sizeof(name);
    if (AudioObjectGetPropertyData(dev, &a, 0, NULL, &sz, &name) != noErr || !name) return;
    char buf[A8DJ_NAME_MAX];
    if (CFStringGetCString(name, buf, sizeof(buf), kCFStringEncodingUTF8) && buf[0])
        snprintf(out, size, "%s", buf);
    CFRelease(name);
}

/**
 * Names an endpoint "<device> <suffix>".
 *
 * @param endpoint Port to rename; ignored if 0.
 * @param device   Device name.
 * @param suffix   "MIDI In" or "MIDI Out".
 */
static void NamePort(MIDIEndpointRef endpoint, const char *device, const char *suffix)
{
    if (!endpoint) return;
    CFStringRef name = CFStringCreateWithFormat(NULL, NULL, CFSTR("%s %s"), device, suffix);
    if (!name) return;
    MIDIObjectSetStringProperty(endpoint, kMIDIPropertyName, name);
    CFRelease(name);
}

/**
 * Renames both ports if the device name changed since the last call.
 *
 * @param current Name the ports have now; updated.
 * @param size    Size of current.
 */
static void SyncPortNames(char *current, size_t size)
{
    char name[A8DJ_NAME_MAX];
    snprintf(name, sizeof(name), "%s", current);
    ReadDeviceName(name, sizeof(name));
    if (!strcmp(name, current)) return;
    snprintf(current, size, "%s", name);
    NamePort(gSource, current, "MIDI In");
    NamePort(gDest, current, "MIDI Out");
    printf("  virtual ports : %s MIDI In / %s MIDI Out\n", current, current);
    fflush(stdout);
}

/**
 * SIGINT/SIGTERM handler: requests a clean shutdown.
 *
 * @param s Signal number (unused).
 */
static void OnSignal(int s) { (void)s; gStop = 1; }

/**
 * SIGUSR1 handler: requests the MIDI panic and wakes the main loop.
 *
 * @param s Signal number (unused).
 */
static void OnPanic(int s)
{
    (void)s;
    int saved = errno;
    gPanic = 1;
    uint8_t wake = 1;
    if (gWake[1] >= 0) (void)!write(gWake[1], &wake, 1);
    errno = saved;
}

/**
 * Queues bytes for the device from the main loop, past the MIDI Out switch.
 *
 * @param bytes MIDI bytes.
 * @param count Number of bytes.
 * @param what  Label for the log if the queue is full.
 */
static void QueueToDevice(const uint8_t *bytes, size_t count, const char *what)
{
    if (count && !A8DJ_MidiQueuePush(&gOutputQueue, bytes, count))
        printf("  %s: output queue full, %zu bytes dropped\n", what, count);
}

/**
 * Reads midi_in, midi_out and midi_out_rate from the config file.
 *
 * Switching a direction off first ends the notes still held in it: towards
 * the apps through the virtual source, towards the device through the output
 * queue. Switching on sends nothing, and neither does the first call: at
 * start nothing can be held yet. Changes go to the log.
 */
static void ApplyConfig(void)
{
    static int started;
    static char text[16384];
    static char lastRate[16];
    static uint8_t release[A8DJ_NOTES_RELEASE_MAX];
    text[0] = 0;
    FILE *f = fopen(A8DJ_ConfigPath(), "r");
    if (f) {
        size_t n = fread(text, 1, sizeof(text) - 1, f);
        text[n] = 0;
        fclose(f);
    }

    int inOff = A8DJ_ConfFlagOff(text, "midi_in");
    if (inOff != gMidiInOff) {
        if (inOff && started) {
            size_t n = A8DJ_NotesRelease(&gInNotes, release, sizeof(release));
            gStamp = mach_absolute_time();
            for (size_t i = 0; i < n; i += 3) Emit(release + i, 3);
        }
        gMidiInOff = inOff;
        printf("  MIDI In       : %s\n", inOff ? "off" : "on");
    }

    int outOff = A8DJ_ConfFlagOff(text, "midi_out");
    os_unfair_lock_lock(&gOutLock);
    int outChanged = outOff != gMidiOutOff;
    if (outChanged && outOff && started)
        QueueToDevice(release, A8DJ_NotesRelease(&gOutNotes, release, sizeof(release)), "MIDI Out release");
    gMidiOutOff = outOff;
    os_unfair_lock_unlock(&gOutLock);
    if (outChanged) printf("  MIDI Out      : %s\n", outOff ? "off" : "on");

    char value[16];
    long rate = A8DJ_MIDI_RATE_DEFAULT;
    if (A8DJ_ConfValue(text, "midi_out_rate", value, sizeof(value))) {
        rate = A8DJ_MidiRateParse(value);
        if (rate < 0) {
            if (strcmp(value, lastRate))
                printf("  midi_out_rate=%s invalid (0 or %d..%d), using %d\n", value,
                       A8DJ_MIDI_RATE_MIN, A8DJ_MIDI_RATE_MAX, A8DJ_MIDI_RATE_DEFAULT);
            rate = A8DJ_MIDI_RATE_DEFAULT;
        }
    } else value[0] = 0;
    snprintf(lastRate, sizeof(lastRate), "%s", value);
    if (rate != gRate) {
        gRate = rate;
        if (rate) printf("  MIDI Out brake: %ld bytes/s\n", rate);
        else printf("  MIDI Out brake: off\n");
    }
    started = 1;
    fflush(stdout);
}

/**
 * Queues the panic message for the device, past a disabled MIDI Out, and
 * forgets the notes tracked towards the device.
 */
static void SendPanic(void)
{
    uint8_t bytes[A8DJ_NOTES_PANIC_SIZE];
    size_t n = A8DJ_NotesPanic(bytes, sizeof(bytes));
    os_unfair_lock_lock(&gOutLock);
    QueueToDevice(bytes, n, "panic");
    memset(gOutNotes.held, 0, sizeof(gOutNotes.held));
    gOutNotes.sustain = 0;
    os_unfair_lock_unlock(&gOutLock);
    printf("  panic         : %zu bytes queued\n", n);
    fflush(stdout);
}

/**
 * Bytes the output brake allows to be written now.
 *
 * The credit grows with gRate while nothing is sent, up to OUT_BURST, so
 * single messages and chords go out at once and only longer bursts (panic,
 * release, SysEx) are paced.
 *
 * ponytail: rate measured on one device (plays out about 1.3 KB/s, loses
 * ~100-byte blocks when it gets more); midi_out_rate is the knob for others.
 *
 * @return Allowed bytes; SIZE_MAX with the brake off.
 */
static size_t OutAllowance(void)
{
    uint64_t now = mach_absolute_time();
    if (gRate) {
        double seconds = (double)(now - gCreditStamp) * gTimebase.numer / gTimebase.denom / 1e9;
        gCredit += seconds * (double)gRate;
        if (gCredit > OUT_BURST) gCredit = OUT_BURST;
    }
    gCreditStamp = now;
    return gRate ? (size_t)gCredit : SIZE_MAX;
}

/**
 * Opens both FIFOs, creates the virtual MIDI ports and pumps bytes until stopped.
 *
 * @param argc Argument count.
 * @param argv "-v" enables verbose logging; other arguments are ignored.
 * @return 0 after a normal shutdown or a FIFO error inside the loop, 1 if
 *         setup fails (FIFOs, wake pipe, MIDI client, or neither port created).
 */
int main(int argc, char **argv)
{
    for (int i = 1; i < argc; i++)
        if (!strcmp(argv[i], "-v")) gVerbose = 1;

    signal(SIGINT,  OnSignal);
    signal(SIGTERM, OnSignal);
    signal(SIGUSR1, OnPanic);
    signal(SIGPIPE, SIG_IGN);

    gToHostFd = OpenFifo(FIFO_TO_HOST);
    gToDevFd  = OpenFifo(FIFO_TO_DEV);
    if (gToHostFd < 0 || gToDevFd < 0) return 1;

    if (pipe(gWake) != 0) { perror("MIDI wake pipe"); return 1; }
    for (int i = 0; i < 2; i++) {
        if (fcntl(gWake[i], F_SETFL, O_NONBLOCK) < 0 ||
            fcntl(gWake[i], F_SETFD, FD_CLOEXEC) < 0) return 1;
    }

    OSStatus e = MIDIClientCreate(CFSTR("hn Audio 8 DJ"), NULL, NULL, &gClient);
    if (e != noErr) {
        fprintf(stderr, "MIDIClientCreate failed: %d\n", (int)e);
        return 1;
    }
    char portName[A8DJ_NAME_MAX] = A8DJ_DEFAULT_NAME;
    ReadDeviceName(portName, sizeof(portName));
    CFStringRef inName = CFStringCreateWithFormat(NULL, NULL, CFSTR("%s MIDI In"), portName);
    CFStringRef outName = CFStringCreateWithFormat(NULL, NULL, CFSTR("%s MIDI Out"), portName);
    e = MIDISourceCreate(gClient, inName, &gSource);
    if (e != noErr) fprintf(stderr, "MIDISourceCreate failed: %d\n", (int)e);
    e = MIDIDestinationCreate(gClient, outName,
                              DestReadProc, NULL, &gDest);
    if (e != noErr) fprintf(stderr, "MIDIDestinationCreate failed: %d\n", (int)e);
    CFRelease(inName);
    CFRelease(outName);
    if (!gSource && !gDest) return 1;
    // Fixed IDs: tools find the ports by them, hosts keep their routing
    // when the device is renamed.
    if (gSource) MIDIObjectSetIntegerProperty(gSource, kMIDIPropertyUniqueID, A8DJ_MIDI_IN_UNIQUE_ID);
    if (gDest) MIDIObjectSetIntegerProperty(gDest, kMIDIPropertyUniqueID, A8DJ_MIDI_OUT_UNIQUE_ID);

    ParserReset();
    printf("hn Audio 8 DJ MIDI agent started\n");
    printf("  virtual ports : %s MIDI In / %s MIDI Out\n", portName, portName);
    printf("  FIFO          : %s (receive) / %s (send)\n", FIFO_TO_HOST, FIFO_TO_DEV);
    fflush(stdout);

    // CoreMIDI callbacks enqueue whole packets. This ordinary thread retries
    // FIFO backpressure/partial writes instead of silently dropping a suffix.
    uint64_t nextNameCheck = 0;
    mach_timebase_info(&gTimebase);
    gCreditStamp = mach_absolute_time();
    const uint64_t nameCheckTicks = NAME_CHECK_SECONDS * 1000000000ull * gTimebase.denom / gTimebase.numer;
    while (!gStop) {
        uint64_t now = mach_absolute_time();
        if (now >= nextNameCheck) {
            SyncPortNames(portName, sizeof(portName));
            ApplyConfig();
            nextNameCheck = now + nameCheckTicks;
        }
        if (gPanic) { gPanic = 0; SendPanic(); }
        // During a burst the brake waits for OUT_CHUNK bytes of credit, so the
        // FIFO gets few medium writes instead of many tiny ones.
        size_t queued = A8DJ_MidiQueueSize(&gOutputQueue);
        size_t need = queued < OUT_CHUNK ? queued : OUT_CHUNK;
        int canSend = queued && OutAllowance() >= need;
        int timeout = 500;
        if (queued && !canSend) timeout = (int)(((double)need - gCredit) * 1000.0 / (double)gRate) + 1;
        struct pollfd fds[3] = {
            { .fd = gToHostFd, .events = POLLIN },
            { .fd = gWake[0], .events = POLLIN },
            { .fd = gToDevFd, .events = canSend ? POLLOUT : 0 },
        };
        int r = poll(fds, 3, timeout);
        if (r < 0) { if (errno == EINTR) continue; break; }
        if (fds[1].revents & POLLIN) {
            uint8_t wake[256];
            while (read(gWake[0], wake, sizeof(wake)) > 0) {}
        }
        uint8_t outgoing[512];
        size_t allowed = OutAllowance();
        queued = A8DJ_MidiQueueSize(&gOutputQueue);
        need = queued < OUT_CHUNK ? queued : OUT_CHUNK;
        size_t count = queued && allowed >= need
            ? A8DJ_MidiQueuePeek(&gOutputQueue, outgoing, allowed < sizeof(outgoing) ? allowed : sizeof(outgoing))
            : 0;
        if (count) {
            ssize_t written = write(gToDevFd, outgoing, count);
            if (written > 0) {
                A8DJ_MidiQueueConsume(&gOutputQueue, (size_t)written);
                gOutBytes += (unsigned long)written;
                if (gRate) gCredit -= (double)written;
            } else if (written < 0 && errno != EAGAIN && errno != EINTR) break;
        }
        if (fds[0].revents & (POLLERR | POLLNVAL)) break;
        if (!(fds[0].revents & POLLIN)) continue;
        uint8_t buf[512];
        ssize_t n = read(gToHostFd, buf, sizeof(buf));
        if (n > 0) {
            gInBytes += (unsigned long)n;
            gStamp = mach_absolute_time();
            ParseBytes(buf, (int)n);
        } else if (n < 0 && errno != EAGAIN && errno != EINTR) break;
    }

    printf("\nexit (received %lu bytes / sent %lu bytes / send drops %lu packets)\n",
           gInBytes, (unsigned long)gOutBytes, (unsigned long)gDroppedPackets);
    if (gSource) MIDIEndpointDispose(gSource);
    if (gDest)   MIDIEndpointDispose(gDest);
    if (gClient) MIDIClientDispose(gClient);
    close(gWake[0]); close(gWake[1]);
    close(gToHostFd); close(gToDevFd);
    return 0;
}
