# Grind Tracker

- `grind_core/`: phase 1, the pure Dart rule engine (spec section 2) and its
  unit tests. No UI, no Firebase. See `grind_core/ASSUMPTIONS.md`.
- `app/`: phase 2, the Flutter laptop app (timer, tasks, JSON import and
  export, local storage only). See `app/README.md`.

Run the tests: `cd grind_core && dart pub get && dart test`

## Getting the Windows app

Every push to `main` builds the Windows app on GitHub Actions
(`.github/workflows/windows.yml`). To get it:

1. Open the **Actions** tab, then the newest **Windows build** run.
2. Download the **GrindTracker-windows** file at the bottom of the page.
3. Unzip it anywhere and run `grind_tracker.exe`. Keep the whole folder
   together; the .exe needs the files next to it.

You can also start a build by hand with **Run workflow** on that page.
