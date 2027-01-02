# Store submissions (App Store and Google Play)

Everything the two stores ask for, kept here so it can be reviewed and uploaded as is. The folders follow fastlane's
layout (`ios/` for App Store Connect, `android/` for Google Play), so `fastlane deliver` and `fastlane supply` can upload
them once the owner's accounts exist. Nothing here has been submitted.

| | App Store | Google Play |
|---|---|---|
| App id | `net.rtsai.app` (bundle id) | `net.rtsai.app` (application id) |
| Name | RTS AI | RTS AI: Modern Strategy |
| Version | 1.0.0 (1) from `pubspec.yaml` | same |
| Build | `flutter build ipa` on the Mac | `flutter build appbundle`, signed with the upload key (`android/key.properties`) |
| Icon | `assets/icon/icon.png` (1024, drawn by `tools/draw-icon.py`) | `assets/icon/play-store-512.png` |
| Category | Games > Strategy (Action second) | Game > Strategy |
| Screenshots | iPhone 6.9" (2868 x 1320 landscape) and iPad 13" (2752 x 2064), `screenshots/ios/` | phone and 10" tablet, `screenshots/android/`; feature graphic 1024 x 500 |
| Privacy policy | https://rtsai.net/privacy | same |

The game content: no original EA art, sound or maps (owner, 2 January 2027), and the campaign's renamed characters
(`web/src/app-names.json`). See `../README.md`, "Bundling the game".

## Privacy answers

The app has no accounts, ads or tracking. The only data that leaves the phone is a feedback report the player chooses
to send (`web/src/ui/Feedback.tsx` through the website's `/api/feedback`).

| Data | Collected | Linked to the player | Tracking | Why |
|---|---|---|---|---|
| User content: the report's text, screenshots, voice note and files | Yes, only when sent | No (an anonymous id made for feedback) | No | Customer support, app functionality |
| Identifiers: that anonymous feedback id | Yes | No | No | App functionality (stops floods of reports) |
| Diagnostics: screen size, language, device type, the game's state when sent | Yes, inside the report | No | No | App functionality, customer support |

App Store: "Data Not Used to Track You", "Data Not Linked to You" for all three. Google Play Data safety: the same three,
encrypted in transit, optional (sent only when the player presses Send), and players can ask for deletion through the
privacy policy's contact.

## Age rating (suggested)

War between present-day armies, seen from above, with no blood or gore: App Store "Infrequent/Mild Realistic
Violence", which gives 12+ under Apple's current age ratings; Google Play IARC questionnaire: violence, realistic, not
graphic (about PEGI 12 / Teen). No in-app purchases, no user-to-user chat in the app, no gambling.

## Review notes

- The whole game is bundled and plays offline; the app is not a website wrapper.
- No sign-in exists in the app. Feedback works without an account.
- Real countries appear as playable factions in fictional scenarios; no real leaders are depicted (App Review
  guideline 1.1.2).
- Source code: https://github.com/alibad/RTSAI-WebGame (GPL v3).
