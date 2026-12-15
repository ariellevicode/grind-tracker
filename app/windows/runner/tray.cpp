#include "tray.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include "resource.h"

namespace {

constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT kTrayId = 1;
constexpr UINT_PTR kClickTimer = 4711;
constexpr UINT kMenuOpen = 1;
constexpr UINT kMenuToggle = 2;
constexpr UINT kMenuQuit = 3;

constexpr wchar_t kRunKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunValue[] = L"Grind Tracker";

std::wstring Widen(const std::string& s) {
  if (s.empty()) return std::wstring();
  int n = ::MultiByteToWideChar(CP_UTF8, 0, s.data(),
                                static_cast<int>(s.size()), nullptr, 0);
  std::wstring out(n, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                        out.data(), n);
  return out;
}

std::wstring RunCommand() {
  wchar_t path[MAX_PATH];
  DWORD len = ::GetModuleFileNameW(nullptr, path, MAX_PATH);
  return L"\"" + std::wstring(path, len) + L"\" --minimized";
}

}  // namespace

Tray::Tray(HWND window, flutter::BinaryMessenger* messenger)
    : window_(window) {
  taskbar_created_ = ::RegisterWindowMessageW(L"TaskbarCreated");
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "grind_tracker/tray",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& name = call.method_name();
        if (name == "update") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!args) {
            result->Error("bad-args", "Expected a map");
            return;
          }
          auto text = [args](const char* key) -> std::string {
            auto it = args->find(flutter::EncodableValue(key));
            if (it == args->end()) return std::string();
            const auto* s = std::get_if<std::string>(&it->second);
            return s ? *s : std::string();
          };
          bool running = false;
          auto it = args->find(flutter::EncodableValue("running"));
          if (it != args->end()) {
            if (const auto* b = std::get_if<bool>(&it->second)) running = *b;
          }
          Update(text("icon"), text("tooltip"), running);
          result->Success();
        } else if (name == "getAutoStart") {
          result->Success(flutter::EncodableValue(GetAutoStart()));
        } else if (name == "setAutoStart") {
          const auto* on = std::get_if<bool>(call.arguments());
          result->Success(flutter::EncodableValue(on && SetAutoStart(*on)));
        } else {
          result->NotImplemented();
        }
      });
  // Show the icon at once, so a window started hidden can always be opened,
  // even before sign-in.
  AddOrModify(true);
}

Tray::~Tray() {
  if (added_) {
    NOTIFYICONDATAW nid = {};
    nid.cbSize = sizeof(nid);
    nid.hWnd = window_;
    nid.uID = kTrayId;
    ::Shell_NotifyIconW(NIM_DELETE, &nid);
  }
  if (channel_) channel_->SetMethodCallHandler(nullptr);
}

HICON Tray::IconFor(const std::string& name) {
  int id = IDI_TRAY_ONTRACK;
  if (name == "running") id = IDI_TRAY_RUNNING;
  if (name == "atrisk") id = IDI_TRAY_ATRISK;
  if (name == "done") id = IDI_TRAY_DONE;
  if (name == "rest") id = IDI_TRAY_REST;
  return static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(id), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON),
      LR_SHARED));
}

void Tray::Update(const std::string& icon, const std::string& tooltip,
                  bool running) {
  if (!icon.empty()) icon_ = icon;
  if (!tooltip.empty()) tooltip_ = Widen(tooltip);
  running_ = running;
  AddOrModify(!added_);
}

void Tray::AddOrModify(bool add) {
  NOTIFYICONDATAW nid = {};
  nid.cbSize = sizeof(nid);
  nid.hWnd = window_;
  nid.uID = kTrayId;
  nid.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE | NIF_SHOWTIP;
  nid.uCallbackMessage = kTrayMessage;
  nid.hIcon = IconFor(icon_);
  wcsncpy_s(nid.szTip, tooltip_.c_str(), _TRUNCATE);
  if (::Shell_NotifyIconW(add ? NIM_ADD : NIM_MODIFY, &nid)) {
    added_ = true;
  } else if (!add) {
    // The icon was lost (Explorer restarted): add it again.
    added_ = ::Shell_NotifyIconW(NIM_ADD, &nid) != FALSE;
  }
}

void Tray::ShowWindowNow() {
  ::ShowWindow(window_, ::IsIconic(window_) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(window_);
}

void Tray::ShowMenu() {
  HMENU menu = ::CreatePopupMenu();
  ::AppendMenuW(menu, MF_STRING, kMenuOpen, L"Open Grind Tracker");
  ::AppendMenuW(menu, MF_STRING, kMenuToggle,
                running_ ? L"Pause the timer" : L"Start the timer");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kMenuQuit, L"Quit");
  ::SetMenuDefaultItem(menu, kMenuOpen, FALSE);
  POINT pt;
  ::GetCursorPos(&pt);
  ::SetForegroundWindow(window_);
  UINT cmd = ::TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON |
                                        TPM_NONOTIFY,
                              pt.x, pt.y, 0, window_, nullptr);
  ::PostMessageW(window_, WM_NULL, 0, 0);
  ::DestroyMenu(menu);
  if (cmd == kMenuOpen) {
    ShowWindowNow();
  } else if (cmd == kMenuToggle) {
    channel_->InvokeMethod("toggleTimer", nullptr);
  } else if (cmd == kMenuQuit) {
    quitting_ = true;
    ::DestroyWindow(window_);
  }
}

std::optional<LRESULT> Tray::HandleMessage(UINT message, WPARAM wparam,
                                           LPARAM lparam) {
  if (message == taskbar_created_ && taskbar_created_ != 0) {
    if (added_) AddOrModify(true);
    return 0;
  }
  switch (message) {
    case WM_CLOSE:
      // With the tray icon up, closing the window keeps the app in the tray
      // so idle checks and notifications go on. Quit is in the tray menu.
      if (added_ && !quitting_) {
        ::ShowWindow(window_, SW_HIDE);
        return 0;
      }
      break;
    case WM_TIMER:
      if (wparam == kClickTimer) {
        ::KillTimer(window_, kClickTimer);
        channel_->InvokeMethod("toggleTimer", nullptr);
        return 0;
      }
      break;
    case kTrayMessage:
      switch (LOWORD(lparam)) {
        case WM_LBUTTONUP:
          if (ignore_next_up_) {
            ignore_next_up_ = false;
          } else {
            // Wait to see whether this is a double click.
            ::SetTimer(window_, kClickTimer, ::GetDoubleClickTime(),
                       nullptr);
          }
          return 0;
        case WM_LBUTTONDBLCLK:
          ::KillTimer(window_, kClickTimer);
          ignore_next_up_ = true;
          ShowWindowNow();
          return 0;
        case WM_RBUTTONUP:
        case WM_CONTEXTMENU:
          ShowMenu();
          return 0;
      }
      return 0;
  }
  return std::nullopt;
}

bool Tray::GetAutoStart() {
  DWORD size = 0;
  return ::RegGetValueW(HKEY_CURRENT_USER, kRunKey, kRunValue, RRF_RT_REG_SZ,
                        nullptr, nullptr, &size) == ERROR_SUCCESS;
}

bool Tray::SetAutoStart(bool on) {
  HKEY key;
  if (::RegOpenKeyExW(HKEY_CURRENT_USER, kRunKey, 0, KEY_SET_VALUE, &key) !=
      ERROR_SUCCESS) {
    return false;
  }
  LSTATUS status;
  if (on) {
    std::wstring cmd = RunCommand();
    status = ::RegSetValueExW(
        key, kRunValue, 0, REG_SZ, reinterpret_cast<const BYTE*>(cmd.c_str()),
        static_cast<DWORD>((cmd.size() + 1) * sizeof(wchar_t)));
  } else {
    status = ::RegDeleteValueW(key, kRunValue);
    if (status == ERROR_FILE_NOT_FOUND) status = ERROR_SUCCESS;
  }
  ::RegCloseKey(key);
  return status == ERROR_SUCCESS;
}
