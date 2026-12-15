# Setting up Firebase (once)

The app syncs the laptop and the phone through your own Firebase project, on
the free Spark plan. Until the project exists, each device keeps its data to
itself.

1. Open https://console.firebase.google.com and sign in with your Google
   account. Choose **Create a project**, name it `grind-tracker`, and turn
   Google Analytics off. The free Spark plan is the default; no card needed.
2. **Build > Authentication > Get started > Sign-in method > Email/Password**:
   turn on the first switch (not the email link one) and save.
3. **Build > Firestore Database > Create database**. Pick a location near you
   (for Israel, `eur3 (europe)` is a good choice; it can't be changed later),
   start in **production mode**, and create it. Then open the **Rules** tab,
   replace what's there with the contents of `firestore.rules` from this repo,
   and **Publish**.
4. **Project settings** (gear icon) **> Your apps > Add app > Android**.
   Package name: `com.grindtracker.grind_tracker`. Nickname: `phone`.
   Register it, download `google-services.json`, and skip the other steps.
5. **Add app > Web** (the `</>` icon). Nickname: `laptop`. Don't tick
   Firebase Hosting. Register it; the page then shows a `firebaseConfig`
   block. Copy that block.
6. Send Claude the `google-services.json` file and the `firebaseConfig`
   block. They name your project; they are not passwords, and the rules from
   step 3 keep your data to your own account.

Claude then fills in `app/lib/firebase_options.dart`, and the next builds
sync. The first time you open the new laptop app, choose **Create an
account**; the data already on the laptop moves up into it. On the phone,
sign in with the same email and password.
