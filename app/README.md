# Grind Tracker app (phase 2: Windows laptop, local storage)

Screens: Today (timer, progress, streak, balance, debt, next task, sessions),
Tasks (grouped by milestone, filters, edit, drag to reorder), Settings
(goal, day start, cover, rest days, idle timeout, JSON import and export).

Data is one JSON file in the app's support folder
(`%APPDATA%\com.grindtracker\grind_tracker\grind_data.json` on Windows),
written safely with a `.bak` copy of the previous version.

## Run on Windows

1. Install Flutter (stable) and Visual Studio 2022 with "Desktop development with C++".
2. Copy the whole `grind_tracker` folder (it needs `grind_core` next to `app`).
3. In `app`: `flutter pub get`, then `flutter run -d windows`
   (or `flutter build windows` for an .exe in `build\windows\x64\runner\Release`).

## Tests

`flutter test` (35 tests: timer, idle, rollover split, manual time, days off,
settings timing, tasks, import, export, saving, and the main screens).
