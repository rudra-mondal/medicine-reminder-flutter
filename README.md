<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="app/assets/icon/brand_kit/masters/medicine-reminder-horizontal-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="app/assets/icon/brand_kit/masters/medicine-reminder-horizontal-light.svg">
    <img alt="Medicine Reminder" src="app/assets/icon/brand_kit/masters/medicine-reminder-horizontal-light.svg" width="400">
  </picture>
</p>

<p align="center">
  Offline, ad-free medicine reminder for Android, built with Flutter and native Kotlin.<br>
  Designed for flexible prescriptions, English and Bangladeshi Bengali (বাংলা), and low-RAM phones.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Android-API%2024--36-0F213B?style=flat-square" alt="Android API 24-36" />
  <img src="https://img.shields.io/badge/Network-Offline%20only-0E9F6E?style=flat-square" alt="Offline only" />
  <img src="https://img.shields.io/badge/Languages-English%20%26%20%E0%A6%AC%E0%A6%BE%E0%A6%82%E0%A6%B2%E0%A6%BE-1F3F6B?style=flat-square" alt="English and Bengali" />
  <img src="https://img.shields.io/badge/arm64%20APK-19.3%20MB-52657A?style=flat-square" alt="arm64 APK 19.3 MB" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-52657A?style=flat-square" alt="MIT License" /></a>
</p>

---

## Why I built this

A doctor put my mom on a medicine taken every other day — one day on, one day off. On a 2 GB RAM Android 12 Go phone (Tecno Pop 7), keeping track of whether today is a medicine day or a rest day turned out to be surprisingly annoying, and most Play Store reminder apps were cluttered with ads, accounts, internet requirements, or awkward Bengali translations.

So I built this for our own use instead. There are no ads, no sign-in, no cloud, and no `INTERNET` permission in the release APK. The rules aren't hardcoded to alternate days either — you can configure daily, gap-day, weekday, cycle, monthly, taper, or quantity-based schedules freely.

## What it covers

### Scheduling (SQLite schema v3)

Dates are handled with a DST- and leap-year-safe `DateKey` model rather than raw timestamps, so repeating schedules don't drift across midnight or timezone changes.

| Pattern | Example | Notes |
| :--- | :--- | :--- |
| Daily | Blood pressure tablet every day | Morning, noon, and/or night slots |
| Every N days | 1 day gap (alternate days), 2 day gap, etc. | Gap ≥ 1 day; optional mid-course rhythm anchor |
| Specific weekdays | Sat, Mon, Wed | 7-bit weekday mask |
| On / Off cycle | 21 days on, 7 days off | Repeats across months and year boundaries |
| Monthly dates | 1st and 15th, or 31st | Optional month-end clamping (Feb 28/29, Apr 30) |
| Multi-step taper | 3×/day for 7 days, then 1×/day for 7 days | Sequential steps labeled `Step X/Y` on cards |

Course end modes are mutually exclusive so rules don't conflict: **Ongoing**, **For N days**, **End date**, or **Total quantity** (projects the end date dynamically as doses are taken, skipped, or added as one-time extras on the calendar).

Each medicine supports:
- **Per-bela dosing:** separate `0.5`-step amounts across Morning (`সকাল`), Noon (`দুপুর`), and Night (`রাত`), with typed units (`tablet`, `capsule`, `ml`, `drops`, `tsp`, `tbsp`, `puff`, `injection`, `sachet`, `IU`, `pcs`).
- **Optional alarms:** default reminder times (`9:00 AM` / `3:00 PM` / `11:00 PM`) exist strictly for notifications. Turning an alarm off keeps the dose on the Today list and Calendar without pinging or showing overdue warnings.
- **Refill counter (optional):** tracks stock on hand, decrements on taken, restores on undo, shows a `Refill soon` badge with a one-tap restock button, and never stops reminders automatically.
- **Context fields:** local photo thumbnail, dot color, doctor name, condition tag, and short notes.

### Guided 5-step setup

Instead of one long form, adding or editing a medicine walks through five short screens:

1. **Type & name** — tablet, capsule, round pill, drops, syrup, injection, inhaler, or sachet. Shapes default units and instructions automatically.
2. **Days, duration & 14-day preview** — cadence, single start date (collapsed anchor override if starting mid-cycle), end mode, optional taper steps, and a live 14-day strip (`✓` take, `—` rest).
3. **Bela & amount** — Morning (`সকাল`), Noon (`দুপুর`), and Night (`রাত`) cards with `0.5`-step counters.
4. **How to take** — meal options filter dynamically. Selecting one *bela* shows only that meal's options; shared multi-*bela* rules show neutral options (`Before meal` / `After meal` + `Before bed`); per-*bela* mode isolates each card to its own meal labels. Neutral values adapt automatically per *bela* across Today, notifications, widgets, and Calendar.
5. **Alarms & more** — optional alarm toggles/times, notification style options (standard, sticky, full-screen, follow-up), plus collapsible stock and doctor fields.

### Today, Calendar & daily UX

- **Safety-first actions:** tapping Taken turns the button into a full-width `Not taken` toggle (no extra Undo button on taken cards). Skipping requires holding for **1.2 seconds** with haptic feedback so accidental taps don't hide a dose. Toasts dismiss after 2 seconds with no action button.
- **Calendar (Month & Week):** configurable week start (`Sat` / `Sun` / `Mon`), medicine filter chips, status-tinted tiles, up to 4 per-medicine colored dots per day (`3 + "+N"` overflow), corner check/moved markers, and a Day Detail sheet for skipping a day, adding a one-time extra dose with custom quantity, or shifting a dose between days.
- **Adherence & doctor report:** custom-painted adherence ring, current/best streaks, per-medicine breakdown, and offline `.txt` / formula-safe `.csv` export through the Android share sheet.
- **Languages & theme:** English and everyday Bangladeshi Bengali (`বাংলা`) keeping English digits (`0–9`) for times and dates and leaving the app name constant (`Medicine Reminder`). Light and dark themes using `lucide_icons_flutter` for iconography.
- **Phone setup checklist:** detects manufacturer and links straight to the right autostart/battery settings for Tecno/Infinix/Itel (HiOS/XOS), Xiaomi/Redmi/POCO, Realme/Oppo/OnePlus, Vivo/iQOO, Samsung, and Stock Android.

## Home screen widgets

All four widgets are native Android XML `RemoteViews` rendered in Kotlin (no Flutter engine overhead when displayed or tapped):

| Widget | Size | Description |
| :--- | :---: | :--- |
| **Today List** | `4 × 2` | Date, compact status pill, check icons, medicine name with *bela*/unit/meal subtitle, time chip, one-tap mark taken, and daily progress footer. |
| **This Week** | `4 × 1` | Matches the in-app Calendar: readable Bengali weekday labels (`শনি`, `রবি`, `সোম`, `মঙ্গ`, `বুধ`, `বৃহ`, `শুক্র`), status-tinted tiles, up to 4 per-medicine colored dots (`3 + "+N"`), corner `✓` / `⇄` markers, and rest/pause indicators. |
| **Take Today** | `2 × 2` | Shows the next pending dose with a full-width one-tap mark-taken button. |
| **Status Badge** | `1 × 1` | Minimal pending count / status tile (`✓`, `—`, `!`, or remaining count). |

Widgets continue working when the app is completely closed. Each snapshot embeds a compact **30-day `dayCache`**, so the midnight `00:00:05` rollover advances dates, doses, tints, and dots in pure Kotlin without waking Flutter.

## How it works

```mermaid
flowchart LR
  subgraph Flutter["Flutter / Dart"]
    UI["Today · Calendar · Medicines · 5-Step Editor · Settings"]
    Ctrl["AppController"]
    Eng["ScheduleEngine · NotificationPlanner · WidgetSnapshotBuilder"]
    DB[("SQLite v3 (WAL + FKs)")]
    Medr[".medr ZIP Backup"]
  end

  Bridge["MethodChannel"]

  subgraph Android["Native Kotlin (0 MB idle RAM)"]
    Main["MainActivity (MediaStore · Permissions · Health)"]
    Store[("SnapshotStore (SharedPreferences + 30d dayCache)")]
    Alarm["AlarmScheduler (AlarmManager, 30d / 180 cap)"]
    Recv["MedicineActionReceiver · BootAndTimeReceiver"]
    Alert["AlarmAlertActivity · AlarmSoundService"]
    Widgets["WidgetRenderer (4 RemoteViews Providers)"]
  end

  UI --> Ctrl
  Ctrl --> Eng
  Ctrl <--> DB
  Ctrl <--> Medr
  Ctrl <--> Bridge
  Bridge <--> Main
  Main --> Alarm
  Main --> Store
  Alarm --> Recv
  Recv --> Alert
  Recv --> Store
  Recv --> Widgets
  Store --> Widgets
```

### Why there is no always-running background service

Keeping a foreground service alive 24/7 hurts battery and RAM on older phones and still gets killed by OEM task managers. Instead:

- Android's `AlarmManager` holds scheduled triggers (`30`-day rolling horizon, capped at `180` primary alarms; full-screen alarms use `setAlarmClock`).
- `MedicineActionReceiver` handles alarm firing, `Taken`, `Snooze`, `Skip`, and midnight rollovers directly in Kotlin without starting Dart. Actions are queued idempotently in `SharedPreferences` and reconciled into SQLite the next time the app opens.
- `BootAndTimeReceiver` re-arms persisted alarms and refreshes widgets after reboot, clock/timezone changes, or app upgrades.
- `AlarmSoundService` runs only while an alarm is actively ringing and stops itself after 90 seconds.
- `flutter_local_notifications` and `timezone` were removed and replaced with small `MethodChannel` handlers to cut startup overhead and APK size.

## Backups (`.medr` format)

Backups are stored as compressed `.medr` ZIP archives (schema `v4`, reads `v1`–`v3`) instead of base64-inflated JSON:

- `manifest.json` — schema version, app version, counts, and per-file SHA-256 checksums.
- `data.json` — medicines, schedules, taper phases, overrides, logs, and settings (Deflate level 9).
- `photos/*` — raw compressed pill thumbnails (`STORE`, no re-compression).

Imports strictly validate the `.medr` extension, ZIP header, entry whitelist, zip-slip paths, expansion limits, and SHA-256 checksums. Auto-backups write to `Documents/MedicineReminder/backups/` through scoped `MediaStore` with no broad storage permission.

## APK size and permissions

Release numbers measured on the signed `arm64-v8a` build (down from `25.43 MB` to **`19.29 MB`**):

| Component | Before | After |
| :--- | :---: | :---: |
| `lucide.ttf` (tree-shaken) | `1,034.6 KB` | `22.3 KB` |
| `MaterialIcons-Regular.otf` (tree-shaken) | `1,645.2 KB` | `2.4 KB` |
| Unused `LucideVariable-w100..w600.ttf` + web worker | `~1.49 MB` | `0 KB` |
| Test-only `libsqlite3.so` (uses Android SQLite) | `1,691.8 KB` | `0 KB` |
| Runtime splash icon (`icon_app.png`) | `549.4 KB` | `49.6 KB` |
| `libapp.so` (dropped 6 packages + `--obfuscate`) | `7,360.9 KB` | `5,952.9 KB` |
| **`arm64-v8a` release APK** | **`25.43 MB`** | **`19.29 MB`** |
| **Combined `armeabi-v7a` + `arm64-v8a` APK** | — | **`33.79 MB`** |

Verified permissions via `aapt dump permissions` (no `android.permission.INTERNET`):

- `POST_NOTIFICATIONS` — show dose reminders (Android 13+)
- `SCHEDULE_EXACT_ALARM` — trigger doses on time
- `USE_FULL_SCREEN_INTENT` — optional lock-screen alarm UI
- `RECEIVE_BOOT_COMPLETED` — re-arm alarms and widgets after reboot
- `WAKE_LOCK`, `VIBRATE`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK` — active alarm ringing (90s auto-stop)
- `ACCESS_NETWORK_STATE` — merged by AndroidX plugin defaults; not used for networking

## Project structure

```text
medicine-reminder-flutter/
├── LICENSE
├── README.md
└── app/
    ├── assets/
    │   ├── fonts/          # HindSiliguri (বাংলা) & PlusJakartaSans
    │   └── icon/           # Brand kit SVGs, launcher icons, and 256×256 icon_app.png
    ├── lib/
    │   ├── core/           # DateKey, TimeOfDayKey, theme, input/path guards
    │   ├── data/           # SQLite v3 schema & migrations, .medr backup, photo store
    │   ├── domain/         # Models, ScheduleEngine, NotificationPlanner, WidgetSnapshotBuilder, AdherenceEngine
    │   ├── l10n/           # English and Bangladeshi Bengali strings
    │   ├── platform/       # MethodChannel NativeBridge, AlarmCoordinator, WidgetSyncService
    │   ├── state/          # AppController
    │   └── ui/             # Today, Calendar, Medicines, 5-step editor, Settings, phone checklist
    ├── android/app/src/main/
    │   ├── kotlin/.../     # MainActivity, AlarmScheduler, receivers, SoundService, ActionLogModels, WidgetRenderer
    │   └── res/            # Widget layouts, vector drawables, styles
    └── test/               # Dart unit, migration, backup, widget & Kotlin JVM tests
```

## Getting started

Requires **Flutter 3.38+** (Dart `3.10+`), **Android SDK** (`compileSdk 36`, `minSdk 24`), and **Java 17/21**.

```bash
cd app
flutter pub get
flutter run
```

### Tests

```bash
cd app
flutter analyze
flutter test --reporter expanded

cd android
./gradlew :app:testDebugUnitTest --no-daemon
```

On Windows PowerShell, use `.\gradlew.bat` and point `$env:JAVA_HOME` at your JDK.

### Release signing (optional)

Local release signing reads `app/android/key.properties` (gitignored; falls back to debug signing when absent):

```properties
storePassword=YOUR_STORE_PASSWORD
keyPassword=YOUR_KEY_PASSWORD
keyAlias=YOUR_KEY_ALIAS
storeFile=upload-keystore.jks
```

Never commit `*.jks`, `*.keystore`, or `key.properties`.

### Release builds

```bash
cd app

# Single APK covering both 32-bit Android Go (armeabi-v7a) and 64-bit (arm64-v8a) phones (~33.8 MB)
flutter build apk --release --target-platform android-arm,android-arm64 --obfuscate --split-debug-info=build/app/outputs/symbols

# Split APKs per CPU architecture (~19.3 MB for arm64-v8a)
flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64 --obfuscate --split-debug-info=build/app/outputs/symbols
```

Many 2 GB RAM Android 12 Go devices (including the Tecno Pop 7 BF6) run a **32-bit `armeabi-v7a` Android OS** even on 64-bit chips. If you install an `arm64-v8a`-only APK on one, Android rejects it as incompatible — use either the combined build above or the `armeabi-v7a` split.

## Medical disclaimer

This app is only a scheduling, reminder, and record-keeping tool. It does not give medical advice, dosage guidance, or drug interaction checks. Always follow your doctor's or pharmacist's instructions.

## License

[MIT](LICENSE) — © 2026 Rudra Mondal (Mondal Labs).
