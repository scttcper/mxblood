// Native dialogs, PnP inventory and per-user startup integration for Blood UI.
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0a00
#include <windows.h>
#include <shellapi.h>
#include <setupapi.h>
#include <cfgmgr32.h>
#include <stdint.h>
#include <stdbool.h>
#include <wchar.h>

static bool directory(WCHAR *path, DWORD count) {
    DWORD n = GetModuleFileNameW(NULL, path, count);
    if (!n || n >= count) return false;
    WCHAR *end = wcsrchr(path, L'\\');
    if (!end) return false;
    *end = 0;
    return true;
}

uint64_t mx_directory(char *out, size_t len) {
    WCHAR path[4096];
    if (!directory(path, ARRAYSIZE(path))) return 0;
    return WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, path, (int)wcslen(path), out, (int)len, NULL, NULL);
}

static bool helper(WCHAR *path, DWORD count) {
    if (!directory(path, count) || wcslen(path) + 13 >= count) return false;
    return wcscat_s(path, count, L"\\mxagent.exe") == 0;
}

bool mx_launch(void) {
    WCHAR path[4096];
    if (!helper(path, ARRAYSIZE(path))) return false;
    WCHAR command[4100];
    swprintf_s(command, ARRAYSIZE(command), L"\"%ls\"", path);
    STARTUPINFOW startup = { .cb = sizeof(startup) };
    PROCESS_INFORMATION process;
    if (!CreateProcessW(path, command, NULL, NULL, FALSE, 0, NULL, NULL, &startup, &process)) return false;
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    return true;
}

// Only the helper keeps this mapping open. No status file can outlive a
// crash. A single aligned 64-bit load snapshots status and device readings.
uint64_t mx_state(void) {
    HANDLE mapping = OpenFileMappingW(FILE_MAP_READ, FALSE, L"Local\\MXBlood.Status");
    if (!mapping) return 0;
    const volatile uint64_t *p = MapViewOfFile(mapping, FILE_MAP_READ, 0, 0, 8);
    uint64_t word = p ? *p : 0;
    if (p) UnmapViewOfFile((const void *)p);
    CloseHandle(mapping);
    return word;
}

bool mx_signal(bool stop) {
    HANDLE event = OpenEventW(EVENT_MODIFY_STATE, FALSE, stop ? L"Local\\MXBlood.Stop" : L"Local\\MXBlood.Reload");
    if (!event) return false;
    BOOL ok = SetEvent(event);
    CloseHandle(event);
    return ok;
}

int64_t mx_login(int change) {
    static const WCHAR key[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
    static const WCHAR name[] = L"MXBlood Shortcuts";
    WCHAR path[4096], command[4100], current[4100];
    if (!helper(path, ARRAYSIZE(path))) return -1;
    swprintf_s(command, ARRAYSIZE(command), L"\"%ls\"", path);
    DWORD size = sizeof(current);
    LSTATUS rc = RegGetValueW(HKEY_CURRENT_USER, key, name, RRF_RT_REG_SZ, NULL, current, &size);
    if (rc != ERROR_SUCCESS && rc != ERROR_FILE_NOT_FOUND) return -1;
    bool enabled = rc == ERROR_SUCCESS && !_wcsicmp(current, command);
    if (change < 0 || enabled == (change != 0)) return enabled;
    if (change) {
        if (GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES || wcslen(command) >= MAX_PATH) return 0;
        rc = RegSetKeyValueW(HKEY_CURRENT_USER, key, name, REG_SZ, command, (DWORD)((wcslen(command) + 1) * sizeof(WCHAR)));
    } else {
        rc = RegDeleteKeyValueW(HKEY_CURRENT_USER, key, name);
    }
    return rc == ERROR_SUCCESS ? change : enabled;
}

bool mx_bluetooth(void) {
    return (INT_PTR)ShellExecuteW(GetActiveWindow(), L"open", L"ms-settings:bluetooth", NULL, NULL, SW_SHOWNORMAL) > 32;
}

// Enumerate each bus once, even when multiple PIDs share a model. Keep
// the connected state if an older pairing is encountered later.
bool mx_inventory(int vendor, const int *products, size_t count, int *states, size_t slots) {
    if (slots != count) return false;
    WCHAR prefix[32];
    int n = swprintf_s(prefix, ARRAYSIZE(prefix), L"_VID&02%04X_PID&", vendor);
    if (n < 0) return false;
    const WCHAR *buses[] = {L"BTHLEDEVICE", L"BTHENUM"};
    for (size_t b = 0; b < ARRAYSIZE(buses); ++b) {
        HDEVINFO list = SetupDiGetClassDevsW(NULL, buses[b], NULL, DIGCF_ALLCLASSES);
        if (list == INVALID_HANDLE_VALUE) return false;
        SP_DEVINFO_DATA info = { .cbSize = sizeof(info) };
        for (DWORD i = 0; SetupDiEnumDeviceInfo(list, i, &info); ++i) {
            WCHAR id[MAX_DEVICE_ID_LEN];
            if (!SetupDiGetDeviceInstanceIdW(list, &info, id, ARRAYSIZE(id), NULL)) continue;
            CharUpperBuffW(id, (DWORD)wcslen(id));
            const WCHAR *match = wcsstr(id, prefix);
            if (!match) continue;
            const WCHAR *hex = match + n;
            if (wcsspn(hex, L"0123456789ABCDEF") != 4) continue;
            int pid = (int)wcstoul(hex, NULL, 16);
            for (size_t k = 0; k < count; ++k) {
                if (products[k] != pid || states[k] == 2) continue;
                ULONG flags, problem;
                states[k] = CM_Get_DevNode_Status(&flags, &problem, info.DevInst, 0) == CR_SUCCESS &&
                            (flags & DN_STARTED) ? 2 : 1;
            }
        }
        bool ok = GetLastError() == ERROR_NO_MORE_ITEMS;
        SetupDiDestroyDeviceInfoList(list);
        if (!ok) return false;
    }
    return true;
}

static void wide(WCHAR *dest, int cap, const char *text, size_t len) {
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text, (int)len, dest, cap - 1);
    dest[n] = 0;
}

uintptr_t mx_menu(void) { return (uintptr_t)CreatePopupMenu(); }

void mx_add(uintptr_t handle, int id, const char *text, size_t len, bool checked) {
    HMENU menu = (HMENU)handle;
    if (!id) { AppendMenuW(menu, MF_SEPARATOR, 0, NULL); return; }
    WCHAR label[128], escaped[256];
    wide(label, ARRAYSIZE(label), text, len);
    int n = 0;
    for (int i = 0; label[i]; ++i) {
        if (label[i] == L'&') escaped[n++] = L'&';
        escaped[n++] = label[i];
    }
    escaped[n] = 0;
    AppendMenuW(menu, MF_STRING | (checked ? MF_CHECKED : 0), (UINT_PTR)(id + 100), escaped);
}

int mx_popup(uintptr_t handle, float x, float y) {
    HWND owner = GetActiveWindow();
    float scale = GetDpiForWindow(owner) / 96.0f;
    POINT p = {(LONG)(x * scale), (LONG)(y * scale)};
    int choice = 0;
    if (owner && ClientToScreen(owner, &p))
        choice = TrackPopupMenu((HMENU)handle, TPM_RETURNCMD | TPM_NONOTIFY | TPM_LEFTALIGN, p.x, p.y, 0, owner, NULL);
    DestroyMenu((HMENU)handle);
    return choice ? choice - 100 : 0;
}

bool mx_confirm(const char *text, size_t len) {
    WCHAR message[256];
    wide(message, ARRAYSIZE(message), text, len);
    return MessageBoxW(GetActiveWindow(), message, L"Delete profile", MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) == IDYES;
}

typedef struct {
    WCHAR title[128];
    WCHAR value[64];
} Name;

static HWND control(HWND dialog, const WCHAR *type, const WCHAR *text, int id, DWORD style, RECT bounds) {
    MapDialogRect(dialog, &bounds);
    HWND child = CreateWindowExW(id == 100 ? WS_EX_CLIENTEDGE : 0, type, text,
        WS_CHILD | WS_VISIBLE | style, bounds.left, bounds.top, bounds.right - bounds.left,
        bounds.bottom - bounds.top, dialog, (HMENU)(INT_PTR)id, GetModuleHandleW(NULL), NULL);
    SendMessageW(child, WM_SETFONT, SendMessageW(dialog, WM_GETFONT, 0, 0), TRUE);
    return child;
}

static INT_PTR CALLBACK name_dialog(HWND dialog, UINT msg, WPARAM w, LPARAM l) {
    if (msg == WM_INITDIALOG) {
        Name *name = (Name *)l;
        SetWindowLongPtrW(dialog, DWLP_USER, l);
        SetWindowTextW(dialog, name->title);
        control(dialog, L"STATIC", L"Profile name", -1, 0, (RECT){12, 10, 209, 22});
        HWND edit = control(dialog, L"EDIT", name->value, 100, WS_TABSTOP | ES_AUTOHSCROLL, (RECT){12, 24, 209, 41});
        control(dialog, L"BUTTON", L"Save", IDOK, WS_TABSTOP | BS_DEFPUSHBUTTON, (RECT){96, 53, 150, 70});
        control(dialog, L"BUTTON", L"Cancel", IDCANCEL, WS_TABSTOP, (RECT){155, 53, 209, 70});
        SendMessageW(edit, EM_SETLIMITTEXT, 45, 0);
        SendMessageW(edit, EM_SETSEL, 0, -1);
        SetFocus(edit);
        return FALSE;
    }
    if (msg == WM_COMMAND && LOWORD(w) == IDOK) {
        Name *name = (Name *)GetWindowLongPtrW(dialog, DWLP_USER);
        if (GetDlgItemTextW(dialog, 100, name->value, ARRAYSIZE(name->value))) EndDialog(dialog, IDOK);
        else SetFocus(GetDlgItem(dialog, 100));
        return TRUE;
    }
    if (msg == WM_CLOSE || (msg == WM_COMMAND && LOWORD(w) == IDCANCEL)) {
        EndDialog(dialog, IDCANCEL);
        return TRUE;
    }
    return FALSE;
}

uint64_t mx_name(const char *title, size_t title_len, const char *suggestion, size_t suggestion_len,
                 char *out, size_t cap) {
    Name name;
    wide(name.title, ARRAYSIZE(name.title), title, title_len);
    wide(name.value, ARRAYSIZE(name.value), suggestion, suggestion_len);
    // Empty DLGTEMPLATE with the menu, class, title and font immediately after it.
    union { DWORD alignment; WORD data[64]; } buffer = {0};
    DLGTEMPLATE *dlg = (void *)buffer.data;
    dlg->style = WS_POPUP | WS_CAPTION | WS_SYSMENU | DS_MODALFRAME | DS_CENTER | DS_SETFONT;
    dlg->cx = 221;
    dlg->cy = 82;
    WORD *font = (WORD *)(dlg + 1) + 3;
    *font++ = 9;
    wcscpy_s(font, 32, L"Segoe UI");
    if (DialogBoxIndirectParamW(GetModuleHandleW(NULL), dlg, GetActiveWindow(), name_dialog,
                                (LPARAM)&name) != IDOK) return 0;
    return WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, name.value, (int)wcslen(name.value),
                               out, (int)cap, NULL, NULL);
}
