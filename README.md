# ItemTracker

**ItemTracker** is a minimalist, 100% offline-first Android inventory application built for moving homes, shifting, and storage organization. Track deeply nested items (such as `Warranty Papers › Blue File › Carton 4 › Bedroom Loft`) in 1–2 taps without internet, accounts, or cloud servers.

---

## Download & Install (Android)

- **Direct APK Download (Mobile Browser / 1-Tap):** [Download ItemTracker.apk](https://github.com/divyam2356/item_finder/releases/latest/download/ItemTracker.apk)
- **GitHub Mobile App:** Open [**Releases → Latest**](https://github.com/divyam2356/item_finder/releases/latest) and tap **`ItemTracker.apk`** under **Assets**. *(GitHub Mobile's file browser cannot download large binaries directly from the repo tree view; using Releases or the direct raw link below works reliably.)*
- **Direct Raw Repo Mirror:** [ItemTracker.apk (Raw)](https://raw.githubusercontent.com/divyam2356/item_finder/main/ItemTracker.apk)
- **Requirements:** Android 7.0 (API 24) or higher, portrait phone layout.

### Installation Steps
1. Tap [**Download ItemTracker.apk**](https://github.com/divyam2356/item_finder/releases/latest/download/ItemTracker.apk) (or open [**Releases**](https://github.com/divyam2356/item_finder/releases/latest) in the GitHub Mobile app and download **`ItemTracker.apk`**).
2. Open the downloaded APK from your **Files** app or browser downloads.
3. If prompted, tap **Settings** and enable **Allow from this source** ("Install unknown apps" / Unknown Sources) for your browser or file manager.
4. Tap **Install**, then launch **ItemTracker**.

---

## Key Features

- **Unlimited Nesting via Self-Referencing Containers:** Any item can live inside another item and simultaneously act as a container for other items (`Warranty Papers › Blue File › Carton 4 › Bedroom Loft`), resolved via SQLite Recursive CTEs with cycle protection.
- **Auto-Create Containers on the Fly:** Type a new container name in *"Where is it kept?"* and ItemTracker atomically creates and links it when saving.
- **Alphabetical Lazy Loading & Instant Search:** Loads strictly 10 items per page (`LIMIT 10 OFFSET ...`) and searches across both item names and parent container names.
- **Uninstall-Resilient Dual Persistence:** Combines local SQLite (`PRAGMA foreign_keys = ON`) with automatic RFC 4180 CSV sync to `Documents/ItemTracker/items_backup.csv` via Android MediaStore Scoped Storage, plus manual **Export CSV** (share sheet) and two-pass **Import CSV**.
- **True Offline-First & Local Typography:** Zero internet permissions or runtime font downloads; bundles the **Outfit** font family locally.
- **Light & OLED Dark Themes:** Lavender-to-white gradient Light Mode and true `#000000` Dark Mode with a single-tap Sun/Moon toggle persisted in `SharedPreferences`.

---

## Build from Source

### Prerequisites
- Flutter SDK (Dart 3+, stable)
- Android SDK (`minSdk = 24`, `targetSdk = 34`)

### Commands
```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The compiled release APK is generated at `build/app/outputs/flutter-apk/app-release.apk`.
