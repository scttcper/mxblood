// Win32 transport only. All HID++ requests and decisions come from Blood.
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0a00
#include <windows.h>
#include <dbt.h>
#include <cfgmgr32.h>
#include <setupapi.h>
#include <hidsdi.h>
#include <stdint.h>
#include <stdbool.h>
#include <wchar.h>

typedef struct {
    HANDLE file;
    OVERLAPPED read;
    BYTE packet[20];
    WCHAR path[1024];
    bool pending, lost;
} Device;

// Distinct ranges keep per-device notifications separate from session events.
enum { DEVICE_COUNT = 4, READ_EVENT = 16, LOST_EVENT = 32 };
static Device devices[DEVICE_COUNT];
static HANDLE owner, stop, reload, mapping;
static volatile LONG64 *status;
static HWND window;
static HDEVNOTIFY notifications;
static bool changed, resumed;
static unsigned first;

// Manual reset events and stable buffers are required even if ReadFile
// completes inline. A completed packet must survive until Blood consumes it.
static void arm(Device *d) {
    HANDLE event = d->read.hEvent;
    d->read = (OVERLAPPED){ .hEvent = event };
    ResetEvent(event);
    if (ReadFile(d->file, d->packet, sizeof(d->packet), NULL, &d->read)) return;
    if (GetLastError() == ERROR_IO_PENDING) d->pending = true;
    else d->lost = true;
}

void mx_drop(uint64_t slot) {
    if (slot < 1 || slot > DEVICE_COUNT) return;
    Device *d = &devices[slot - 1];
    if (!d->file) return;
    if (d->pending) {
        DWORD ignored;
        CancelIoEx(d->file, &d->read);
        GetOverlappedResult(d->file, &d->read, &ignored, TRUE);
    }
    CloseHandle(d->file);
    CloseHandle(d->read.hEvent);
    *d = (Device){0};
}

bool mx_send(uint64_t slot, const BYTE *data, size_t len) {
    if (slot < 1 || slot > DEVICE_COUNT || len != 20) return false;
    Device *d = &devices[slot - 1];
    if (!d->file) return false;
    OVERLAPPED op = { .hEvent = CreateEventW(NULL, TRUE, FALSE, NULL) };
    if (!op.hEvent) return false;
    DWORD n = 0;
    BOOL ok = WriteFile(d->file, data, (DWORD)len, &n, &op);
    if (!ok && GetLastError() == ERROR_IO_PENDING) {
        if (WaitForSingleObject(op.hEvent, 500) != WAIT_OBJECT_0)
            CancelIoEx(d->file, &op);
        ok = GetOverlappedResult(d->file, &op, &n, TRUE);
    }
    CloseHandle(op.hEvent);
    return ok && n == len;
}

// Check the actual bus instead of accepting a matching name or a receiver.
// The standard mouse collection is owned by Windows. Only open the vendor
// collection for I/O after validating its metadata on a zero-access handle.
static int candidate(DEVINST node, const WCHAR *path, int vendor, const int *products, size_t count) {
    DEVINST parent;
    WCHAR name[MAX_DEVICE_ID_LEN];
    if (CM_Get_Parent(&parent, node, 0) != CR_SUCCESS ||
        CM_Get_Device_IDW(parent, name, MAX_DEVICE_ID_LEN, 0) != CR_SUCCESS ||
        (_wcsnicmp(name, L"BTHLEDEVICE\\", 12) && _wcsnicmp(name, L"BTHENUM\\", 8))) return 0;
    HANDLE file = CreateFileW(path, 0, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL);
    if (file == INVALID_HANDLE_VALUE) return 0;
    HIDD_ATTRIBUTES a = { .Size = sizeof(a) };
    int pid = 0;
    if (HidD_GetAttributes(file, &a) && a.VendorID == vendor) {
        for (size_t i = 0; i < count; ++i) if (a.ProductID == products[i]) pid = a.ProductID;
    }
    PHIDP_PREPARSED_DATA pp;
    if (pid && HidD_GetPreparsedData(file, &pp)) {
        HIDP_CAPS caps;
        if (HidP_GetCaps(pp, &caps) != HIDP_STATUS_SUCCESS || caps.UsagePage < 0xff00 ||
            caps.InputReportByteLength != 20 || caps.OutputReportByteLength != 20) pid = 0;
        HidD_FreePreparsedData(pp);
    } else pid = 0;
    CloseHandle(file);
    return pid;
}

bool mx_scan(int vendor, const int *products, size_t count, int *attached, size_t slots) {
    if (slots != DEVICE_COUNT) return false;
    GUID guid;
    HidD_GetHidGuid(&guid);
    HDEVINFO list = SetupDiGetClassDevsW(&guid, NULL, NULL, DIGCF_DEVICEINTERFACE | DIGCF_PRESENT);
    if (list == INVALID_HANDLE_VALUE) return false;
    SP_DEVICE_INTERFACE_DATA iface = { .cbSize = sizeof(iface) };
    bool ok = true;
    for (DWORD i = 0; ; ++i) {
        size_t slot = 0;
        while (slot < slots && devices[slot].file) ++slot;
        if (slot == slots) break;
        if (!SetupDiEnumDeviceInterfaces(list, NULL, &guid, i, &iface)) {
            if (GetLastError() != ERROR_NO_MORE_ITEMS) ok = false;
            break;
        }
        union { SP_DEVICE_INTERFACE_DETAIL_DATA_W detail; BYTE bytes[4096]; } buffer;
        buffer.detail.cbSize = sizeof(buffer.detail);
        SP_DEVINFO_DATA info = { .cbSize = sizeof(info) };
        if (!SetupDiGetDeviceInterfaceDetailW(list, &iface, &buffer.detail, sizeof(buffer), NULL, &info)) continue;
        const WCHAR *path = buffer.detail.DevicePath;
        if (wcslen(path) >= ARRAYSIZE(devices[slot].path)) continue;
        bool open = false;
        for (size_t j = 0; j < slots; ++j)
            if (devices[j].file && !_wcsicmp(path, devices[j].path)) open = true;
        if (open) continue;
        int pid = candidate(info.DevInst, path, vendor, products, count);
        if (!pid) continue;
        Device *d = &devices[slot];
        HANDLE file = CreateFileW(path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                  NULL, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, NULL);
        if (file == INVALID_HANDLE_VALUE) { ok = false; continue; }
        d->read.hEvent = CreateEventW(NULL, TRUE, FALSE, NULL);
        if (!d->read.hEvent) { CloseHandle(file); ok = false; continue; }
        d->file = file;
        wcscpy_s(d->path, ARRAYSIZE(d->path), path);
        attached[slot] = pid;
        arm(d);
    }
    SetupDiDestroyDeviceInfoList(list);
    for (size_t i = 0; i < slots; ++i) if (devices[i].file) return true;
    return ok;
}

static LRESULT CALLBACK messages(HWND hwnd, UINT msg, WPARAM w, LPARAM l) {
    if (msg == WM_CLOSE || (msg == WM_ENDSESSION && w)) { SetEvent(stop); return 0; }
    if (msg == WM_QUERYENDSESSION) return TRUE;
    if (msg == WM_POWERBROADCAST && w == PBT_APMRESUMEAUTOMATIC) resumed = true;
    if (msg == WM_DEVICECHANGE && (w == DBT_DEVICEARRIVAL || w == DBT_DEVICEREMOVECOMPLETE)) {
        DEV_BROADCAST_DEVICEINTERFACE_W *info = (void *)l;
        if (info && info->dbcc_devicetype == DBT_DEVTYP_DEVICEINTERFACE) {
            changed = true;
            if (w == DBT_DEVICEREMOVECOMPLETE) {
                for (int i = 0; i < DEVICE_COUNT; ++i)
                    if (!_wcsicmp(devices[i].path, info->dbcc_name)) devices[i].lost = true;
            }
        }
    }
    return DefWindowProcW(hwnd, msg, w, l);
}

void mx_close(void) {
    for (uint64_t slot = 1; slot <= DEVICE_COUNT; ++slot) mx_drop(slot);
    if (notifications) UnregisterDeviceNotification(notifications);
    if (window) DestroyWindow(window);
    if (status) UnmapViewOfFile((const void *)status);
    if (mapping) CloseHandle(mapping);
    if (stop) CloseHandle(stop);
    if (reload) CloseHandle(reload);
    if (owner) CloseHandle(owner);
}

void mx_status(uint64_t word) {
    if (status) InterlockedExchange64(status, (LONG64)word);
}

#define TEST_OWNER L"Local\\MXBlood.Test.Owner"
#define TEST_STOP L"Local\\MXBlood.Test.Stop"

int mx_test(int cmd) {
    HANDLE h = cmd ? OpenEventW(EVENT_MODIFY_STATE, FALSE, TEST_STOP)
                   : OpenMutexW(SYNCHRONIZE, FALSE, TEST_OWNER);
    if (!h) return 1;
    bool ok = !cmd || SetEvent(h);
    CloseHandle(h);
    return ok ? 0 : 1;
}

int mx_open(bool idle, bool probe) {
    owner = CreateMutexW(NULL, FALSE, idle ? TEST_OWNER : L"Local\\MXBlood.Owner");
    if (!owner) return -1;
    if (GetLastError() == ERROR_ALREADY_EXISTS) { CloseHandle(owner); return 1; }
    stop = CreateEventW(NULL, TRUE, FALSE, idle ? TEST_STOP : probe ? NULL : L"Local\\MXBlood.Stop");
    reload = CreateEventW(NULL, FALSE, FALSE, idle || probe ? NULL : L"Local\\MXBlood.Reload");
    if (!stop || !reload) goto failed;
    if (!idle && !probe) {
        mapping = CreateFileMappingW(INVALID_HANDLE_VALUE, NULL, PAGE_READWRITE, 0, 8, L"Local\\MXBlood.Status");
        if (!mapping) goto failed;
        status = MapViewOfFile(mapping, FILE_MAP_WRITE, 0, 0, 8);
        if (!status) goto failed;
    }
    WNDCLASSW wc = { .lpfnWndProc = messages, .hInstance = GetModuleHandleW(NULL),
                     .lpszClassName = idle ? L"MXBlood.Test.Shortcuts" : L"MXBlood.Shortcuts" };
    if (!RegisterClassW(&wc)) goto failed;
    // A hidden top-level window receives session and power broadcasts.
    window = CreateWindowExW(WS_EX_TOOLWINDOW, wc.lpszClassName, L"MXBlood Shortcuts", WS_POPUP,
                             0, 0, 0, 0, NULL, NULL, wc.hInstance, NULL);
    if (!window) goto failed;
    // Exercise the installer's WM_CLOSE path without opening a mouse.
    if (idle) return 0;
    DEV_BROADCAST_DEVICEINTERFACE_W filter = { .dbcc_size = sizeof(filter),
                                               .dbcc_devicetype = DBT_DEVTYP_DEVICEINTERFACE };
    HidD_GetHidGuid(&filter.dbcc_classguid);
    notifications = RegisterDeviceNotificationW(window, &filter, DEVICE_NOTIFY_WINDOW_HANDLE);
    if (!notifications) goto failed;
    return 0;
failed:
    mx_close();
    return -1;
}

// Return one event at a time. Never retain a pointer into a Blood slice.
// Stop/reload precede input, then rotate the first mouse to prevent starvation.
int mx_wait(uint32_t ms, BYTE *out, size_t len) {
    if (len != 20) return -1;
    MSG msg;
    while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) {
        if (msg.message == WM_QUIT) return 3;
        DispatchMessageW(&msg);
    }
    if (WaitForSingleObject(stop, 0) == WAIT_OBJECT_0) return 3;
    if (resumed) { resumed = false; return 8; }
    HANDLE handles[2 + DEVICE_COUNT] = {stop, reload};
    int ids[2 + DEVICE_COUNT] = {3, 4};
    DWORD count = 2;
    for (unsigned j = 0; j < DEVICE_COUNT; ++j) {
        int i = (first + j) % DEVICE_COUNT;
        if (devices[i].lost) return LOST_EVENT + i;
        if (devices[i].file) {
            ids[count] = READ_EVENT + i;
            handles[count++] = devices[i].read.hEvent;
        }
    }
    if (changed) { changed = false; return 5; }
    DWORD n = MsgWaitForMultipleObjectsEx(count, handles, ms, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
    if (n == WAIT_TIMEOUT || n == count) return 0;
    if (n >= count) return -1;
    if (n < 2) return ids[n];
    int i = ids[n] - READ_EVENT;
    Device *d = &devices[i];
    DWORD received = 0;
    if (!GetOverlappedResult(d->file, &d->read, &received, FALSE)) return LOST_EVENT + i;
    d->pending = false;
    bool valid = received == 20 || (received == 7 && d->packet[0] == 16);
    if (valid) memcpy(out, d->packet, received);
    arm(d);
    first = (i + 1) % DEVICE_COUNT;
    return valid ? ids[n] : 0;
}

static INPUT key_event(WORD key, bool up) {
    INPUT e = { .type = INPUT_KEYBOARD };
    e.ki.wVk = key;
    if (up) e.ki.dwFlags |= KEYEVENTF_KEYUP;
    if (key == VK_LWIN || key == VK_LEFT || key == VK_RIGHT) e.ki.dwFlags |= KEYEVENTF_EXTENDEDKEY;
    return e;
}

bool mx_keys(WORD a, WORD b, WORD key, bool middle) {
    INPUT events[6] = {0};
    UINT n = 0;
    if (middle) {
        events[n++].mi.dwFlags = MOUSEEVENTF_MIDDLEDOWN;
        events[n++].mi.dwFlags = MOUSEEVENTF_MIDDLEUP;
    } else {
        if (!key) return false;
        // Never release a modifier the user is already holding.
        if (a && (GetAsyncKeyState(a) & 0x8000)) a = 0;
        if (b && (GetAsyncKeyState(b) & 0x8000)) b = 0;
        if (a) events[n++] = key_event(a, false);
        if (b) events[n++] = key_event(b, false);
        events[n++] = key_event(key, false);
        events[n++] = key_event(key, true);
        if (b) events[n++] = key_event(b, true);
        if (a) events[n++] = key_event(a, true);
    }
    UINT sent = SendInput(n, events, sizeof(INPUT));
    if (sent == n) return true;
    // On a partial insert, send only the unmatched releases.
    if (sent) {
        UINT start = sent < n / 2 ? n - sent : sent;
        SendInput(n - start, events + start, sizeof(INPUT));
    }
    return false;
}
