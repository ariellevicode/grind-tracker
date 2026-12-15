#ifndef RUNNER_TRAY_H_
#define RUNNER_TRAY_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>
#include <string>

// The laptop's tray icon (spec section 6) and the start-with-Windows switch.
// Dart drives it over the "grind_tracker/tray" channel (lib/platform/tray.dart):
// it sends the icon, the hover text and whether the timer runs; a click on the
// icon asks Dart to start or pause the timer.
class Tray {
 public:
  Tray(HWND window, flutter::BinaryMessenger* messenger);
  ~Tray();

  // Handles tray and window messages. Returns a result when handled.
  std::optional<LRESULT> HandleMessage(UINT message, WPARAM wparam,
                                       LPARAM lparam);

  // Shows and focuses the main window.
  void ShowWindowNow();

 private:
  void Update(const std::string& icon, const std::string& tooltip,
              bool running);
  void AddOrModify(bool add);
  void ShowMenu();
  HICON IconFor(const std::string& name);

  static bool GetAutoStart();
  static bool SetAutoStart(bool on);

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool added_ = false;
  bool quitting_ = false;
  bool running_ = false;
  bool ignore_next_up_ = false;
  std::string icon_ = "ontrack";
  std::wstring tooltip_ = L"Grind Tracker";
  UINT taskbar_created_ = 0;
};

#endif  // RUNNER_TRAY_H_
