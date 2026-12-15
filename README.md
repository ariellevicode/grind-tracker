# Grind Tracker

- `grind_core/`: phase 1, the pure Dart rule engine (spec section 2) and its
  unit tests. No UI, no Firebase. See `grind_core/ASSUMPTIONS.md`.
- `app/`: the Flutter app for the Windows laptop and the Android phone:
  timer, tasks, JSON import and export (phase 2), and Firebase sign-in and
  sync (phase 3), and the phone home-screen widget (phase 4). See
  `app/README.md`.
- `TASKS_JSON_GUIDE.md`: how to write tasks as JSON for the app's import,
  written for an assistant to follow.
- `firestore.rules`: the Firestore security rules; `FIREBASE_SETUP.md` says
  how to create the Firebase project.

Run the tests: `cd grind_core && dart pub get && dart test`

## Getting the apps

Every push to `main` tests the code and builds both apps on GitHub Actions
(`.github/workflows/build.yml`). Open the **Actions** tab, then the newest
**Build** run, and download from the bottom of the page:

- **GrindTracker-windows**: unzip it anywhere and run `grind_tracker.exe`.
  Keep the whole folder together; the .exe needs the files next to it.
- **GrindTracker-android**: unzip it to get `app-release.apk`, copy that to
  the phone and open it there. Android asks once to allow installs from that
  app (Files, Chrome or wherever you opened it).

You can also start a build by hand with **Run workflow** on that page.
