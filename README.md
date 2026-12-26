<div align="center">

<img src="app/assets/icon/icon_app.png" alt="Medicine Reminder Logo" width="112" height="112" />

# Medicine Reminder

**A 100% offline, zero-ad, elder-friendly Flutter + Native Kotlin medicine reminder built for real-life schedules, English & native Bangladeshi Bengali (`বাংলা`), and low-RAM Android devices.**

<p>
  <img src="https://img.shields.io/badge/Flutter-3.38.1-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter 3.38.1" />
  <img src="https://img.shields.io/badge/Dart-3.10.0-0175C2?style=for-the-badge&logo=dart&logoColor=white" alt="Dart 3.10.0" />
  <img src="https://img.shields.io/badge/Kotlin-Native_Android-7F52FF?style=for-the-badge&logo=kotlin&logoColor=white" alt="Kotlin Native Android" />
  <img src="https://img.shields.io/badge/Android-API_24–36-3DDC84?style=for-the-badge&logo=android&logoColor=white" alt="Android API 24-36" />
</p>

<p>
  <img src="https://img.shields.io/badge/Privacy-100%25_Offline_(No_INTERNET)-0E9F6E?style=flat-square&logo=shield&logoColor=white" alt="100% Offline" />
  <img src="https://img.shields.io/badge/Languages-English_%26_বাংলা-1F3F6B?style=flat-square" alt="English and Bengali" />
  <img src="https://img.shields.io/badge/Home_Widgets-4_Native_XML-F06E53?style=flat-square" alt="4 Native Widgets" />
  <img src="https://img.shields.io/badge/Backup-.medr_Compressed_ZIP-4F46E5?style=flat-square" alt=".medr Backup" />
  <img src="https://img.shields.io/badge/ARM64_APK-19.3_MB-0F213B?style=flat-square" alt="ARM64 APK Size" />
  <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" />
</p>

[Why This Exists](#-why-this-exists) • [Features](#-features) • [Home Widgets](#-4-native-android-home-screen-widgets) • [Architecture](#-architecture) • [Backups (`.medr`)](#-compressed-medr-backup-system) • [Build & Test](#-getting-started--build) • [Privacy](#-privacy--permissions)

</div>

---

## 💡 Why This Exists

Most medicine reminder apps on Android are bloated, ad-supported, demand accounts or internet access, and feel confusing for older parents — especially when a prescription isn't simply "every day".

**Medicine Reminder** started when a doctor prescribed **alternate-day** (*every other day*) medication for my mom, running on a **2 GB RAM Android 12 Go** phone (Tecno Pop 7). Missing or double-taking a dose simply because it's hard to remember *"was yesterday a medicine day or a rest day?"* shouldn't happen.

So this app was engineered from scratch to be:
- **Completely offline** — zero `INTERNET` permission, zero ads, zero accounts, zero analytics.
- **Unmistakable at a glance** — bold `TAKE TODAY` / `REST DAY` cues, 4 native home screen widgets, and a calm Midnight Navy & Coral interface (Light & Dark).
- **Genuinely flexible** — handles alternating days, gap days, cycles, monthly dates, multi-step tapers, per-*bela* (`সকাল` / `দুপুর` / `রাত`) dosing, and quantity-based courses without hardcoding a single rule.
- **Featherweight & battery-safe** — **0 MB persistent background RAM** when closed, native Kotlin alarms/notifications (no Flutter cold-boot overhead on tap), and a **19.3 MB** tree-shaken `arm64-v8a` release APK (**33.8 MB** combined `armeabi-v7a` + `arm64-v8a`).

---

## ✨ Features

### 📅 Flexible Real-Life Scheduling Engine (SQLite Schema `v3`)
Every rule is modeled deterministically in pure Dart with zero collisions and leap-year / DST-safe `DateKey` math:

| Schedule Pattern | Real-Life Example | Key Details |
| :--- | :--- | :--- |
| **Daily** | Blood pressure tablet every day | Unlimited morning / noon / night slots |
| **Every N Days (Gap Days)** | *1 দিন পর পর* (take Day 1, skip Day 2, take Day 3) | Gap ≥ 1 day; optional mid-course rhythm anchor |
| **Specific Weekdays** | Sat, Mon, Wed only | 7-bit `WeekdayMask` |
| **On / Off Cycle** | 21 days ON, 7 days OFF (or 5 ON / 2 OFF) | Wraps cleanly across months & years |
| **Monthly Dates** | 1st and 15th (or 31st of every month) | Optional `clampMonthEnd` → Feb 28/29 & Apr 30 |
| **Multi-Step Taper Phases** | 3×/day for 7 days → 1×/day for 7 days | Sequential phases with `Step X/Y` badges |

- **4 Mutually Exclusive Course End Modes:** `Ongoing` (`চলবে`) · `For N days` (`কয় দিন`) · `End date` (`তারিখ`) · `Total qty` (`মোট সংখ্যা` — dynamically recalculates projected end date whenever doses are taken, skipped, or extra doses are added on the calendar!).
- **Per-Bela Dosage & Rules:** Independent `0.5`-step amounts and typed units (`tablet`, `capsule`, `ml`, `drops`, `tsp`, `tbsp`, `puff`, `injection`, `sachet`, `IU`, `pcs`) across **Morning (`সকাল`)**, **Noon (`দুপুর`)**, and **Night (`রাত`)**.
- **Optional-Only Alarms:** Default alarm times (`9:00 AM` / `3:00 PM` / `11:00 PM`) are strictly optional reminders — turning an alarm OFF keeps the dose calmly tracked under its *bela* with zero alarm pings and zero overdue warnings on Today.
- **Orthogonal Stock Tracker:** Optional low-stock / refill alerts (`Refill soon` + 1-tap `Restock`) that decrement on taken, restore on undo, and **never** silently stop reminders.
- **Metadata:** Doctor name (`prescribedBy`), condition tag (`conditionTag`), notes, custom dot colors, and optional local pill photo thumbnails.

### 🧭 Elder-Friendly 5-Step Guided Wizard
No cluttered giant form and no confusing jargon:
1. **Medicine Type & Name** — primary filter (tablet, capsule, round pill, drops, syrup, injection, inhaler, sachet) that automatically sets units & context-aware instructions.
2. **Days & Duration + Live 14-Day Preview** — repeating pattern, single Start Date (with collapsed mid-course rhythm anchor), course end mode, optional taper phases, and an instant 14-day horizontal preview strip (`✓` = take, `—` = rest).
3. **Bela & Amount** — Morning (`সকাল`), Noon (`দুপুর`), and Night (`রাত`) cards with crisp `sunrise` / `sun` / `moon` icons and `0.5`-step counters.
4. **How to Take (Dynamic Filtering)** — oral medicines filter options intelligently: single-bela shows only that *bela*'s meal labels; shared multi-bela shows neutral labels (`খাবারের আগে/পরে` + `ঘুমানোর আগে`); per-bela cards isolate strictly to their own meals. On display (Today, Calendar, Notifications, Widgets), neutral `beforeMeal`/`afterMeal` auto-adapt per *bela*!
5. **Optional Alarms & More Options** — per-bela alarm toggles & times, notification style switches, collapsible stock & doctor metadata.

### 🗓️ Full Interactive Calendar & Adherence Analytics
- **Month & Week views** with configurable week start (`Sat` / `Sun` / `Mon` — Saturday default for Bangladesh).
- **Per-medicine colored dots** (up to 4 distinct colors, or `3 + "+N"` overflow), status-tinted day tiles, top-left `✓` completion badge, and top-right `⇄` moved-day indicator.
- **Medicine filter chips** (`All Medicines` or single medicine).
- **Day Detail Sheet** with one-time extra dose (custom `unitsAmount`), skip day, paired day shift (`shiftOut` / `shiftIn` cleaned atomically), and undo.
- **Custom-painted Adherence Ring** with Taken / Missed / Skipped / Rest counts, current & best streaks, and per-medicine breakdown.
- **Offline Doctor Visit Summary** exporting clean `.txt` and formula-safe `.csv` reports via system share sheet.

### 🗣️ Safety-First UX & Localization
- **Single-tap Taken → full-width `Not taken` (`খাওয়া হয়নি`) toggle** with no redundant Undo button on Taken cards; **1.2-second Hold-to-Skip** (`আজকে বাদ দিন` with haptic feedback) to prevent accidental skips; brief 2-second toasts with zero distracting action buttons.
- **Natural Bangladeshi Bengali (`বাংলা`) + English** keeping English digits (`0–9`) for clarity on times/dates and preserving the constant `Medicine Reminder` app identity.
- **Light & Dark Themes** featuring the Midnight Navy (`#0F213B` / `#1F3F6B`) & Coral (`#F06E53`) identity and crisp **`lucide_icons_flutter`** iconography (tree-shaken down to `22 KB`).
- **Multi-Brand Phone Setup Checklist** auto-detecting manufacturer with tailored autostart/battery guidance for **Tecno / Infinix / Itel** (HiOS/XOS), **Xiaomi / Redmi / POCO** (MIUI/HyperOS), **Realme / Oppo / OnePlus** (ColorOS), **Vivo / iQOO** (FunTouch), **Samsung** (One UI), and Stock Android.

---

## 🧩 4 Native Android Home Screen Widgets

All 4 widgets are built in **pure Android XML `RemoteViews` + Kotlin** (zero heavy Flutter overlay engines, works on API 24–36 including Android 12 Go) with **30-day autonomous closed-app midnight rollover** (`dayCache`):

| Widget | Target Size | What It Shows & Does |
| :--- | :---: | :--- |
| **Today List** | `4 × 2` | Header date + status pill (`আজ ওষুধ আছে` / `সব শেষ ✓`), crisp vector check icons, medicine name + *bela*/unit/meal subtitle, time pill chips, one-tap mark taken, and grounded progress footer |
| **This Week Strip** | `4 × 1` | Mirrors the in-app Calendar pixel-for-pixel: unambiguous Bengali weekdays (`শনি`, `রবি`, `সোম`, `মঙ্গ`, `বুধ`, `বৃহ`, `শুক্র`), status-tinted day tiles, up to 4 per-medicine colored dots (`3 + "+N"` overflow), corner `✓` / `⇄` markers, and rest/pause dashes |
| **Take Today Hero** | `2 × 2` | Compact status card for the next pending dose with full-width one-tap **MARK TAKEN** / **`খেয়েছি`** button |
| **Status Badge** | `1 × 1` | Ultra-compact pending count / status tile (`✓`, `—`, `!`, count) for minimal home screens |

> **Works 100% closed:** At `00:00:05` every night, a native `AlarmManager` rollover updates all 4 widgets directly from the embedded 30-day `dayCache` — flipping dates, doses, status tints, and colored dots automatically without waking Flutter.

---

## 🏗️ Architecture

```mermaid
flowchart LR
  subgraph Flutter["Flutter UI & Domain Layer (Dart)"]
    UI["5-Step Editor · Today · Calendar · Settings"]
    Ctrl["AppController (ChangeNotifier)"]
    Eng["ScheduleEngine · NotificationPlanner · WidgetSnapshotBuilder · AdherenceEngine"]
    DB[("SQLite v3 (sqflite + WAL + FKs)")]
    Medr[".medr Archive Backup (Deflate ZIP + SHA-256)"]
  end

  Bridge["MethodChannel\n(com.mondallabs.medicinereminder/native)"]

  subgraph Android["Pure-Kotlin Android Layer (0 MB Idle RAM)"]
    Main["MainActivity (MediaStore · Permissions · Health Check)"]
    Store[("SnapshotStore (SharedPreferences + 30-day dayCache)")]
    Alarm["AlarmScheduler (AlarmManager · 30d / 180 cap)"]
    Recv["MedicineActionReceiver · BootAndTimeReceiver"]
    Alert["AlarmAlertActivity · AlarmSoundService (90s auto-stop)"]
    Widgets["WidgetRenderer (4 Native RemoteViews Providers)"]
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

### Why Zero Persistent Background Service?
Keeping a 24/7 foreground service alive drains battery, wastes RAM on 2 GB phones, and still gets killed by aggressive OEMs. Instead:
- Android's OS-level **`AlarmManager`** holds upcoming triggers (`30`-day rolling horizon, capped at `180` primary triggers; full-screen alarms use `setAlarmClock` to wake through Doze mode).
- **`MedicineActionReceiver`** handles firing, `Taken`, `Snooze`, `Skip`, and midnight rollovers in milliseconds without launching Flutter — queuing actions idempotently in `SharedPreferences` and reconciling cleanly into SQLite on next app open.
- **`BootAndTimeReceiver`** restores all persisted alarms and redraws widgets after device reboot, clock/timezone changes, or APK upgrades.
- **`AlarmSoundService`** only runs while an alarm is actively ringing and auto-stops safely after 90 seconds.
- **Zero duplicate notification plugins:** `flutter_local_notifications` and `timezone` were replaced completely with lightweight pure-Kotlin `MethodChannel` handlers (eliminating world timezone parsing on cold boot).

---

## 📦 Compressed `.medr` Backup System

Instead of bloating JSON files with base64-encoded images, Medicine Reminder uses a dedicated **`.medr` ZIP archive format** (schema `v4`, backwards-compatible with `v1`–`v3`):
- **`manifest.json`** — format version, app version, counts, and per-file **SHA-256 checksums**.
- **`data.json`** — normalized medicines, schedules, taper phases, overrides, dose logs, and settings (Deflate level 9).
- **`photos/<file>`** — raw compressed thumbnails stored separately (`STORE`, zero re-compression waste).
- **Security guards:** strict `.medr` extension check, ZIP magic-byte check, zip-slip path traversal rejection, zip-bomb expansion limits, unexpected-entry rejection, and per-file SHA-256 tamper verification.
- **Scoped Storage:** auto-saves cleanly to `Documents/MedicineReminder/backups/` via `MediaStore` with zero broad storage permissions (survives app uninstall/reinstall on Android 12+).

---

## ⚡ APK Size Optimizations (Verified)

Measured directly on the signed **`arm64-v8a`** release APK (`25.43 MB` → **`19.29 MB`**, **-6.14 MB / -24.1%**):

| Optimization | Before | After |
| :--- | :---: | :---: |
| Icon font `lucide.ttf` (tree-shaken via `forceCompileTimeTreeShaking()`) | `1,034.6 KB` | **`22.3 KB`** (-97.8%) |
| `MaterialIcons-Regular.otf` (tree-shaken) | `1,645.2 KB` | **`2.4 KB`** (-99.9%) |
| Unused `LucideVariable-w100..w600.ttf` + web worker | `~1.49 MB` | **`0 KB`** (stripped) |
| Test-only `libsqlite3.so` (app uses Android built-in SQLite) | `1,691.8 KB` | **`0 KB`** (excluded) |
| Runtime splash icon (`icon_app.png`, master `icon_full.png` untouched) | `549.4 KB` | **`49.6 KB`** (-91.0%) |
| `libapp.so` (dropped 6 notification/tz packages + `--obfuscate`) | `7,360.9 KB` | **`5,952.9 KB`** (-19.1%) |
| **Total `arm64-v8a` APK** | **`25.43 MB`** | **`19.29 MB`** |
| **Combined `armeabi-v7a` + `arm64-v8a` APK** *(32-bit Go + 64-bit phones)* | — | **`33.79 MB`** |

---

## 🔒 Privacy & Permissions

Audited directly via `aapt dump permissions` on the release APK — **`android.permission.INTERNET` is completely absent**:

| Permission | Why It Exists |
| :--- | :--- |
| `POST_NOTIFICATIONS` | Show scheduled dose reminders (Android 13+) |
| `SCHEDULE_EXACT_ALARM` | Ring doses at the exact requested minute |
| `USE_FULL_SCREEN_INTENT` | Optional lock-screen alarm overlay for critical doses |
| `RECEIVE_BOOT_COMPLETED` | Re-arm saved alarms & widgets after reboot |
| `WAKE_LOCK` / `VIBRATE` | Briefly wake screen & vibrate during active alarms |
| `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | Play looping alarm sound (90s auto-timeout) |
| `ACCESS_NETWORK_STATE` | Merged from AndroidX plugin defaults (never used for network access) |

> **No `INTERNET` permission** means the app is technically incapable of sending your medicine list, logs, or photos anywhere over the network.

---

## 📂 Repository Structure

```text
medicine-reminder-flutter/
├── LICENSE                         # MIT License
├── README.md
└── app/
    ├── assets/
    │   ├── fonts/                  # HindSiliguri (বাংলা) & PlusJakartaSans
    │   └── icon/                   # Concept F logo (master + optimized 256×256 runtime icon)
    ├── lib/
    │   ├── core/                   # DateKey, TimeOfDayKey, theme, security/path/input guards
    │   ├── data/                   # SQLite v3 schema & lossless migrations, .medr backup, photo store
    │   ├── domain/                 # Models, ScheduleEngine, NotificationPlanner, WidgetSnapshotBuilder, AdherenceEngine
    │   ├── l10n/                   # English & natural Bangladeshi Bengali (AppL10n)
    │   ├── platform/               # MethodChannel NativeBridge, AlarmCoordinator, WidgetSyncService
    │   ├── state/                  # AppController (ChangeNotifier)
    │   └── ui/                     # Today, Calendar, Medicines, 5-Step Editor, Settings, Checklist
    ├── android/app/src/main/
    │   ├── kotlin/.../             # MainActivity, AlarmScheduler, Receivers, SoundService, ActionLogModels, WidgetRenderer
    │   └── res/                    # 4 widget XML layouts, crisp vector drawables, Midnight Navy styles
    └── test/                       # Unit, SQLite migration, .medr security, widget & Kotlin JVM tests
```

---

## 🚀 Getting Started & Build

### Prerequisites
- **Flutter** `3.38+` (Dart `3.10+`)
- **Android SDK** (`compileSdk 36`, `minSdk 24`, Java `17`/`21`)

### Run Locally
```bash
cd app
flutter pub get
flutter run
```

### Run All Tests (Dart + Kotlin JVM)
```bash
cd app
flutter analyze
flutter test --reporter expanded

cd android
./gradlew :app:testDebugUnitTest --no-daemon
```
*(On Windows PowerShell use `.\gradlew.bat` and set `$env:JAVA_HOME` to your JDK if needed.)*

### Release Signing (Optional — Local Only)
Release signing reads `app/android/key.properties` (gitignored; falls back cleanly to debug signing if absent):
```properties
storePassword=YOUR_STORE_PASSWORD
keyPassword=YOUR_KEY_PASSWORD
keyAlias=YOUR_KEY_ALIAS
storeFile=upload-keystore.jks
```
> **Security:** Never commit `*.jks`, `*.keystore`, or `key.properties`.

### Build Optimized Release APKs
```bash
cd app

# Single combined APK for BOTH 32-bit Android Go (armeabi-v7a) and 64-bit (arm64-v8a) phones (~33.8 MB)
flutter build apk --release --target-platform android-arm,android-arm64 --obfuscate --split-debug-info=build/app/outputs/symbols

# Or split per CPU architecture (~19.3 MB for arm64-v8a)
flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64 --obfuscate --split-debug-info=build/app/outputs/symbols
```
> **Tip for 2 GB RAM Android 12 Go devices (e.g., Tecno Pop 7 BF6):** Many 2 GB Go phones run a **32-bit `armeabi-v7a` Android OS** even on 64-bit chips. Use the combined `armeabi-v7a + arm64-v8a` build or the `armeabi-v7a` split APK.

---

## 🩺 Medical Disclaimer

**Medicine Reminder** is strictly a personal scheduling, reminder, and record-keeping tool. It does **not** provide medical advice, diagnosis, dosage recommendations, or drug interaction checks. Always follow your doctor's or pharmacist's instructions.

---

## 📄 License

Released under the [MIT License](LICENSE) — © 2026 **Rudra Mondal (Mondal Labs)**.
