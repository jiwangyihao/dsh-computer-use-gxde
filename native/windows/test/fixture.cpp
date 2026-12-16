#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <cstdio>
#include <string>

// Only WM_COMMAND notifications from our own EDIT can advance the witness.
static HWND field;
static int changes;
static constexpr wchar_t original[] = L"DW-original";
static constexpr wchar_t changed[] = L"DW-updated";

static bool hasValue(const wchar_t *expected)
{
    wchar_t text[64]{};
    return GetWindowTextW(field, text, 64) > 0 && wcscmp(text, expected) == 0;
}

static LRESULT CALLBACK windowProc(HWND window, UINT message, WPARAM w, LPARAM l)
{
    if (message == WM_COMMAND && HIWORD(w) == EN_CHANGE && field && reinterpret_cast<HWND>(l) == field) {
        if ((changes == 0 && hasValue(changed)) || (changes == 1 && hasValue(original)))
            ++changes;
    }
    return DefWindowProcW(window, message, w, l);
}

static int runProvider(HWND window, wchar_t *desktop, const wchar_t *node, const wchar_t *script)
{
    STARTUPINFOW startup{};
    startup.cb = sizeof startup;
    startup.lpDesktop = desktop;
    startup.dwFlags = STARTF_USESTDHANDLES;
    startup.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    startup.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE);
    startup.hStdError = GetStdHandle(STD_ERROR_HANDLE);
    std::wstring command = L"\"" + std::wstring(node) + L"\" \"" + script + L"\" " + desktop + L" "
        + std::to_wstring(reinterpret_cast<UINT_PTR>(window));
    PROCESS_INFORMATION child{};
    if (!CreateProcessW(node, command.data(), nullptr, nullptr, TRUE, CREATE_NO_WINDOW,
                        nullptr, nullptr, &startup, &child)) {
        std::fprintf(stderr, "CreateProcessW failed: %lu\n", GetLastError());
        return 2;
    }
    CloseHandle(child.hThread);

    // UI Automation needs a pumping owner thread while the provider is alive.
    const ULONGLONG deadline = GetTickCount64() + 30000;
    DWORD status = 3;
    for (;;) {
        const auto now = GetTickCount64();
        const auto wait = now >= deadline ? WAIT_TIMEOUT : MsgWaitForMultipleObjects(
            1, &child.hProcess, FALSE, static_cast<DWORD>(deadline - now), QS_ALLINPUT);
        if (wait == WAIT_OBJECT_0) {
            GetExitCodeProcess(child.hProcess, &status);
            break;
        }
        if (wait != WAIT_OBJECT_0 + 1) {
            std::fprintf(stderr, "Provider did not finish, wait=%lu\n", wait);
            TerminateProcess(child.hProcess, 3);
            WaitForSingleObject(child.hProcess, 5000);
            break;
        }
        MSG message;
        while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }
    CloseHandle(child.hProcess);
    const bool restored = hasValue(original);
    std::printf("provider exit=%lu, EDIT transitions=%d, restored=%d\n", status, changes, restored);
    return status == 0 && changes == 2 && restored ? 0 : 4;
}

int wmain(int argc, wchar_t **argv)
{
    if (argc != 4 || wcsncmp(argv[3], L"GXDE-DW-", 8) != 0) return 1;
    HDESK previous = GetThreadDesktop(GetCurrentThreadId());
    // Never switch the input desktop. The provider is started with this same
    // randomly named desktop, not merely targeted at an offscreen rectangle.
    HDESK desktop = CreateDesktopW(argv[3], nullptr, nullptr, 0, DESKTOP_CREATEWINDOW |
        DESKTOP_CREATEMENU | DESKTOP_ENUMERATE | DESKTOP_READOBJECTS | DESKTOP_WRITEOBJECTS, nullptr);
    if (!desktop || !SetThreadDesktop(desktop)) {
        std::fprintf(stderr, "Private desktop unavailable: %lu\n", GetLastError());
        if (desktop) CloseDesktop(desktop);
        return 1;
    }
    WNDCLASSW type{};
    type.lpfnWndProc = windowProc;
    type.hInstance = GetModuleHandleW(nullptr);
    type.lpszClassName = L"GxdePrivateEdit";
    int result = 1;
    HWND window = nullptr;
    if (RegisterClassW(&type)) {
        window = CreateWindowExW(WS_EX_NOACTIVATE, type.lpszClassName, argv[3], WS_OVERLAPPEDWINDOW,
            50, 50, 480, 180, nullptr, nullptr, type.hInstance, nullptr);
    }
    if (window) {
        field = CreateWindowExW(0, L"EDIT", original, WS_CHILD | WS_BORDER | WS_VISIBLE | ES_AUTOHSCROLL,
            24, 24, 320, 36, window, nullptr, type.hInstance, nullptr);
        if (field && hasValue(original) && SetWindowPos(window, nullptr, 0, 0, 0, 0,
                SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_SHOWWINDOW)) {
            UpdateWindow(window);
            result = runProvider(window, argv[3], argv[1], argv[2]);
        }
    }
    const bool closed = !window || DestroyWindow(window);
    const bool released = SetThreadDesktop(previous) && CloseDesktop(desktop);
    std::printf("function exit=%d, desktop cleanup exit=%d\n", result, closed && released ? 0 : 5);
    return closed && released ? result : 5;
}
