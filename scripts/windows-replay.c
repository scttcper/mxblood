// Linked ONLY into the throwaway test workspace. Exercise the real Blood
// event loop and Win32 INPUT builder, with no HID I/O or desktop input.
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0a00
#include <windows.h>
#include <stdint.h>
#include <stdbool.h>
#define CHECK(condition) do { if (!(condition)) ExitProcess(__LINE__); } while (0)

static unsigned batch, request, step;
static uint64_t last_status;
static SHORT held(int key) {
    // Holding Control during a Copy action must not generate Control-up.
    return batch == 3 && key == VK_CONTROL ? (SHORT)0x8000 : 0;
}
static UINT capture(UINT n, INPUT *data, int size) {
    CHECK(size == sizeof(INPUT));
    if (batch == 5) { ++batch; return 0; } // Windows refuses one shortcut
    if (batch == 4 || batch == 6) {
        CHECK(n == 2 && data[0].type == INPUT_MOUSE && data[1].type == INPUT_MOUSE);
        CHECK(data[0].mi.dwFlags == MOUSEEVENTF_MIDDLEDOWN && data[1].mi.dwFlags == MOUSEEVENTF_MIDDLEUP);
    } else {
        static const WORD expected[][3] = {
            { VK_MENU, VK_LEFT }, { VK_LWIN, VK_TAB }, { VK_LWIN, VK_CONTROL, VK_RIGHT }, { 'C' }
        };
        CHECK(batch < ARRAYSIZE(expected));
        CHECK(n == (batch == 3 ? 2 : batch == 2 ? 6 : 4));
        for (UINT i = 0; i < n; ++i) {
            WORD key = expected[batch][i < n / 2 ? i : n - i - 1];
            DWORD flags = i < n / 2 ? 0 : KEYEVENTF_KEYUP;
            if (key == VK_LWIN || key == VK_LEFT || key == VK_RIGHT) flags |= KEYEVENTF_EXTENDEDKEY;
            CHECK(data[i].type == INPUT_KEYBOARD && data[i].ki.wVk == key && data[i].ki.dwFlags == flags);
        }
    }
    ++batch;
    return n;
}

// Keep the production key builder. Replace the transport at its FFI boundary.
#define SendInput capture
#define GetAsyncKeyState held
#define mx_scan unused_scan
#define mx_send unused_send
#define mx_wait unused_wait
#define mx_open unused_open
#define mx_close unused_close
#define mx_status unused_status
#include "transport.h"
#undef mx_scan
#undef mx_send
#undef mx_wait
#undef mx_open
#undef mx_close
#undef mx_status

int mx_open(bool idle, bool probe) { CHECK(!idle && !probe); return 0; }
void mx_status(uint64_t word) { last_status = word; }

bool mx_scan(int vendor, const int *ids, size_t count, int *attached, size_t slots) {
    CHECK(vendor == 0x046d && slots == DEVICE_COUNT);
    for (size_t i = 0; i < count; ++i) if (ids[i] == 0xb034) attached[3] = ids[i];
    CHECK(attached[3] == 0xb034);
    return true;
}

static BYTE reply[20];
bool mx_send(uint64_t slot, const BYTE *data, size_t len) {
    // ReprogControlsV4 lookup, count, control table, default buttons, unified battery, restore.
    static const BYTE sequence[][5] = {
        {0,9,27,4}, {9,9}, {9,17,0}, {9,18,1}, {9,19,2}, {9,20,3},
        {9,21,4}, {9,22,5}, {9,23,6}, {9,24,7}, {9,57,0,83,3}, {9,57,0,86,3}, {9,57,0,195,51},
        {0,10,16,4}, {12,26}, {9,57,0,83,2}, {9,57,0,86,2}, {9,57,0,195,34}
    };
    CHECK(slot == 4 && len == 20 && data[0] == 17 && data[1] == 255);
    CHECK(request < ARRAYSIZE(sequence) && !memcmp(data + 2, sequence[request], 5));
    memcpy(reply, data, len);
    if (request == 0) reply[4] = 9;
    if (request == 1) reply[4] = 8;
    if (request >= 2 && request < 10) {
        static const BYTE ids[] = {0x50, 0x51, 0x52, 0x53, 0x56, 0xc3, 0xc4, 0xd7};
        unsigned row = request - 2;
        reply[4] = 0;
        reply[5] = ids[row];
        reply[8] = row < 2 ? 1 : row == 7 ? 0xa0 : 0x31;
        reply[12] = 1;
    }
    if (request == 13) reply[4] = 12;
    if (request == 14) reply[4] = 55;
    ++request;
    return true;
}

int mx_wait(uint32_t ms, BYTE *out, size_t len) {
    CHECK(len == 20);
    if (reply[0]) {
        memcpy(out, reply, 20);
        reply[0] = 0;
        return READ_EVENT + 3;
    }
    CHECK(ms == INFINITE && request == 15 && ((last_status >> 32) & 15) == 3);
    CHECK((last_status & 15) == 4 && ((last_status >> 4) & 127) == 55 && (last_status & (1u << 18)));
    memset(out, 0, len);
    out[0] = 17;
    out[1] = 255;
    out[2] = 9;
    // On thumb-down the mouse can report motion from before the press.
    // Replay a noisy click, then a right swipe with a spurious left start.
    static unsigned noise;
    if ((step == 4 || step == 6) && noise < 4) {
        ++noise;
        out[3] = 16;
        out[4] = 255;
        out[5] = 181; // -75
        return READ_EVENT + 3;
    }
    noise = 0;
    switch (step++) {
        case 0: case 1: out[5] = 83; break; // press + duplicate
        case 2: case 4: case 8: case 11: case 13: break; // release
        case 3: case 5: out[5] = 195; break;
        case 6: case 7: out[3] = 16; out[5] = 55; break; // one swipe
        case 9:
            CHECK(batch == 3);
            CHECK(MoveFileW(L"next", L"MXBlood\\profiles"));
            return 4; // live reload without another device handshake
        case 10: out[5] = 83; break;
        case 12: out[5] = 86; break;
        case 14: out[5] = 86; break;
        case 15: CHECK(last_status & (1u << 17)); break;
        case 16: out[5] = 86; break;
        case 17: CHECK(!(last_status & (1u << 17))); break;
        case 18: return 3; // pause
        default: ExitProcess(200);
    }
    return READ_EVENT + 3;
}

void mx_close(void) { CHECK(step == 19 && batch == 7 && request == 18); }
