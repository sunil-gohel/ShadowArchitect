# Shadow Architect

An original 3D puzzle game for iPhone and iPad. You move and rotate blocks so that their
**shadow** on the wall matches the outlined target silhouette.

- **World 1, Dawn:** one piece, one light
- **World 2, Noon:** two or three pieces build one shadow together
- **World 3, Dusk:** you can move the sun, so distance from the wall matters
- **World 4, Twin Suns:** two lights and two walls, and both shadows must match

There are 60 levels. Levels 1–20 are free. A one-time In-App Purchase ("Full Game") unlocks the rest.

## Project layout

| Path | What |
|---|---|
| `ShadowArchitect.xcodeproj` | iOS app (SwiftUI + RealityKit, iOS 18+, iPhone and iPad) |
| `ShadowArchitect/` | App sources (synchronized folder: new files are picked up automatically) |
| `ShadowCore/` | Swift package with the game logic: geometry, shadow projection, puzzle state, unlock rules, and the 60-level pack |
| `ShadowCore/Sources/LevelGen` | Deterministic level generator (checks that every level is solvable and computes par) |
| `Configuration.storekit` | Local StoreKit config for testing the IAP in the simulator |
| `Config/Info.plist` | Extra Info.plist keys (export compliance) |

## Run and test

```sh
# Core logic tests (run on the Mac, no simulator needed)
cd ShadowCore && swift test

# Regenerate levels (only needed if you change the generator)
cd ShadowCore && swift run -c release LevelGen Sources/ShadowCore/Resources/levels.json
```

Open `ShadowArchitect.xcodeproj` in Xcode and run on an iPhone or iPad simulator or a real device.
If no simulator is listed, install one in **Xcode → Settings → Components → iOS**.

## Translations

The app is translated into Spanish, German, French, Japanese and Portuguese (Brazil) with String Catalogs
(`ShadowArchitect/Localizable.xcstrings`, `ShadowWidget/Localizable.xcstrings`). Translations live in
`Config/translations.py`. After adding or changing text: build in Xcode (it adds new keys to the catalogs),
add the translations to `Config/translations.py`, then run `python3 Config/apply_translations.py`; it checks
that every translation keeps the same `%lld` / `%@` placeholders. Have a native speaker review before release.

## Before you submit to the App Store

0. **Apple Developer Program:** publishing needs the paid membership. A free "Personal Team" can install
   on your own iPhone but cannot use iCloud or submit to the App Store.
1. **Bundle ID:** set to `com.sunilgohel.shadowarchitect` (target → Signing & Capabilities) and pick your Team.
2. **IAP product ID:** create a *Non-Consumable* in App Store Connect and set the same ID in
   `StoreManager.fullGameID` and `Configuration.storekit`
   (currently `com.sunilgohel.shadowarchitect.fullgame`). Submit the IAP **together with** the first app version.
3. **Privacy Policy:** host a simple page and set its URL in `SettingsView.privacyPolicyURL`
   and in App Store Connect.
4. **App Privacy:** answer "Data Not Collected". The app has no login, ads, analytics or network calls.
   `PrivacyInfo.xcprivacy` already declares the only required-reason API (UserDefaults, CA92.1).
5. **Age rating:** 4+. **Category:** Games → Puzzle.
6. **Screenshots:** take them from the real game on a 6.9" iPhone and a 13" iPad.
7. **Review notes:** "Levels 1–20 are free. The Full Game IAP can be opened from the Home screen
   ('Unlock Full Game') or Settings. Restore Purchases is in both the store screen and Settings."
8. Test on a real iPhone and iPad through TestFlight: purchase, restore, iPad rotation and Split View.
9. **iCloud sync:** the iCloud (key-value storage) entitlement is only in **Release** builds
   (`Config/ShadowArchitect.entitlements`), because free teams can't sign it. With a paid team, Xcode's
   automatic signing adds the capability; to test sync in Debug, point the Debug `CODE_SIGN_ENTITLEMENTS`
   at the same file.
10. **Widget:** the `ShadowWidget` extension shares data through the App Group
    `group.com.sunilgohel.shadowarchitect` (both targets' entitlements).
11. **App Store link in shares:** once the app is listed, set `AppLinks.appStoreID` (in `DailyShare.swift`)
    to the numeric Apple ID from App Store Connect.
12. **Game Center:** in App Store Connect → your app → Game Center, create these (IDs must match
    `GameCenter.swift`):
    - Leaderboards (classic, high score wins): `com.sunilgohel.shadowarchitect.stars` (total stars),
      `com.sunilgohel.shadowarchitect.streak` (daily streak).
    - Achievements (prefix `com.sunilgohel.shadowarchitect.`): `first_solve`, `all_levels`,
      `world1_complete` … `world4_complete`, `world1_perfect` … `world4_perfect`, `streak_7`, `streak_30`.

## How the App Store guidelines are covered

- **4.2 / 4.3:** original mechanic, art and level set, and a complete 60-level game
- **3.1.1:** StoreKit 2 only, with a Restore Purchases button
- **5.1:** no data collection, privacy manifest included, sound uses the ambient session (respects the silent switch)
- **2.1:** logic is unit tested, and every level is checked to be valid and solvable
