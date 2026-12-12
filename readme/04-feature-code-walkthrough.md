# Feature code, line by line

Every file the Flight Health Strip adds or changes in QGroundControl, explained line by line (or
in small groups of lines that form one statement). Line numbers match the files in
`~/qgc-dev/qgroundcontrol/` (the QGC clone the scripts create) and the copies in `src/`.

**Scope.** QGC itself has about 4,800 files of upstream code that this project did not write;
explaining each of their lines is neither possible here nor useful. They are explained at the
architecture level in [02-how-qgc-works.md](02-how-qgc-works.md). This page covers all 18 files of
the change (8 new, 10 modified — 1,207 added lines, 2 removed). The workspace's own scripts are
explained in [05-workspace-file-reference.md](05-workspace-file-reference.md).

| # | File | New/changed | Role |
|---|---|---|---|
| 1 | `src/Vehicle/FactGroups/FlightHealthFactGroup.h` | new | C++ class declaration |
| 2 | `src/Vehicle/FactGroups/FlightHealthFactGroup.cc` | new | all the logic |
| 3 | `src/Vehicle/FactGroups/FlightHealthFact.json` | new | Fact metadata |
| 4 | `src/FlyView/FlightHealthStrip.qml` | new | the strip |
| 5 | `src/FlyView/FlightHealthStripItem.qml` | new | one cell of the strip |
| 6 | `src/FlyView/FlightHealthAlertBanner.qml` | new | alert banners |
| 7 | `test/Vehicle/FlightHealthFactGroupTest.h` | new | test class |
| 8 | `test/Vehicle/FlightHealthFactGroupTest.cc` | new | 27 test cases |
| 9 | `src/Vehicle/Vehicle.h` | changed | expose `vehicle.flightHealth` |
| 10 | `src/Vehicle/Vehicle.cc` | changed | create + register the group |
| 11 | `src/Vehicle/FactGroups/CMakeLists.txt` | changed | compile .cc, embed .json |
| 12 | `src/FlyView/CMakeLists.txt` | changed | add the 3 QML files to the module |
| 13 | `src/FlyView/FlyViewWidgetLayer.qml` | changed | place strip + banner in the Fly View |
| 14 | `src/Settings/FlyView.SettingsGroup.json` | changed | 7 settings definitions |
| 15 | `src/Settings/FlyViewSettings.h` | changed | 7 setting accessors |
| 16 | `src/Settings/FlyViewSettings.cc` | changed | 7 setting implementations |
| 17 | `src/AppSettings/pages/FlyView.SettingsUI.json` | changed | settings page section |
| 18 | `test/Vehicle/CMakeLists.txt` | changed | build + register the test |

---

## 1. `FlightHealthFactGroup.h` (172 lines)

| Lines | Code | What it does |
|---|---|---|
| 1 | `#pragma once` | include the header only once per compile |
| 3–7 | `#include <QtCore/QElapsedTimer>` … `<array>` | Qt types used below: monotonic clock, logging category, timer, `QVariantList`; `std::array` |
| 9 | `#include "FactGroup.h"` | base class from QGC's Fact system |
| 11 | `Q_DECLARE_LOGGING_CATEGORY(FlightHealthLog)` | declares the log category; defined in the .cc as `Vehicle.FlightHealth` (enable with `--logging:Vehicle.FlightHealth`) |
| 13 | `class Vehicle;` | forward declaration — the header only needs a pointer |
| 15–19 | `///` comments | explain the latch: alert only when strictly worse; lower the latched level only after 5 s of being better |
| 20 | `class FlightHealthAlertLatch` | small helper class, one instance per metric |
| 23 | `RecoveryHoldMs = 5000` | how long a metric must stay better before a later degradation counts as a new incident |
| 25–27 | `bool update(int level, qint64 nowMs)` | feed the current level; returns `true` if an alert must be raised. `[[nodiscard]]` makes the compiler warn if a caller ignores the answer |
| 29 | `alertedLevel()` | read the latched level (used by tests) |
| 31 | `void reset()` | back to "Ok, nothing alerted" |
| 34 | `int _alertedLevel = 1` | starts at Ok (1), so the first Warning (2) alerts |
| 35 | `qint64 _betterSinceMs = -1` | when the metric became better than the latched level; −1 = not better |
| 38–40 | comments | what the main class does |
| 41 | `class FlightHealthFactGroup : public FactGroup` | the backend class; being a FactGroup gives it QGC's Fact machinery |
| 43 | `Q_OBJECT` | enables signals/slots/properties (moc) |
| 44 | `QML_ELEMENT` | registers the type in the `QGroundControl` QML module, so QML can write `FlightHealthFactGroup.Critical` |
| 45 | `QML_UNCREATABLE("")` | QML may not create one; it always comes from `vehicle.flightHealth` |
| 46–52 | `Q_PROPERTY(Fact* batteryStatus …)` … `linkLossPercent` | seven Facts readable from QML. `CONSTANT`: the Fact object never changes (its value notifies by itself) |
| 53–54 | `Q_PROPERTY(QVariantList activeAlerts … NOTIFY activeAlertsChanged)` | the banner list; QML re-reads it when the signal fires |
| 57 | constructor | takes the owning vehicle and Qt parent |
| 59–67 | `enum Level { Unknown=0, Ok=1, Warning=2, Critical=3 }` + `Q_ENUM` | ordered so `std::max` gives "the worst"; `Q_ENUM` exposes the names to QML |
| 69–75 | `enum Metric { Battery=0, Gps=1, Link=2 }` + `Q_ENUM` | index into the per-metric arrays; also the `metric` field of each alert |
| 77–85 | `struct Thresholds` | the six numeric settings, with the same defaults as the settings JSON; comments say whether the comparison is "at or below", "below" or "at or above" |
| 87–90 | `static Level evaluateBattery/Gps/Link(...)` | pure functions (no state): input values → level. Static so tests can call them directly |
| 92 | `EvaluateIntervalMs = 500` | how often `_evaluate()` runs |
| 93 | `StartupGraceMs = 10000` | no alerts in the first 10 s after the vehicle is first heard |
| 94 | `TestStartupGraceMs = 500` | shorter grace in unit tests |
| 95 | `WarningAlertDisplayMs = 10000` | Warning banners close after 10 s; Critical ones stay |
| 96 | `LossWindowSamples = 10` | 10 samples × 500 ms = 5 s packet-loss window |
| 97 | `LossWindowMinMessages = 10` | fewer messages than this in the window → report 0 % (avoids 1-of-2 = 50 % noise) |
| 99–111 | `Fact* batteryStatus() { return &_batteryStatusFact; }` … | getters used by the `Q_PROPERTY`s and by tests |
| 113 | `QVariantList activeAlerts() const` | builds the banner list (see .cc 349) |
| 115–116 | `Q_INVOKABLE void dismissAlert(int metric)` | called by the banner's ✕ |
| 118–119 | `void handleMessage(...) final` | `FactGroup` virtual: called by `Vehicle` for every MAVLink message |
| 121–124 | `signals: activeAlertsChanged(); healthAlert(metric, level, message);` | `activeAlertsChanged` drives the banner; `healthAlert` fires exactly once per degradation (tests count it; other code could hook it, e.g. for audio) |
| 126–127 | `private slots: void _evaluate();` | the 500 ms evaluation |
| 130–135 | `struct ActiveAlert { level, message, raisedMs }` | one banner's data; `raisedMs` for the 10 s Warning expiry |
| 137–141 | `struct LossSample { received, lost }` | snapshot of the vehicle's message counters |
| 143–149 | private helpers | `_readThresholds` (settings → struct), `_evaluateBatteries`, `_evaluateGpsFacts`, `_updateLossPercent`, `_alertMessage` (banner text), `_updateMetric` (status + latch + banner), `_setFactValue` (set only if changed) |
| 151 | `Vehicle* _vehicle` | the vehicle whose Facts are read |
| 152–154 | `_evaluateTimer`, `_graceTimer`, `_clock` | 500 ms repeating timer; 10 s single-shot; monotonic ms clock (not wall-clock, so clock changes do not matter) |
| 155–159 | `_lastMessageMs`, `_silenceMs`, `_lossPercent`, `_silenceWarning`, `_alertsEnabled` | link state remembered between calls (the message text needs to know *why* the link is Warning); `_alertsEnabled` false during grace |
| 160 | `QList<LossSample> _lossSamples` | ring of the last 11 samples |
| 162–163 | `std::array<FlightHealthAlertLatch,3> _latches; std::array<ActiveAlert,3> _activeAlerts;` | one latch and one banner slot per metric |
| 165–171 | `Fact _batteryStatusFact = Fact(0, "batteryStatus", valueTypeUint8);` … | the seven Facts, owned by value. Names must match the JSON (file 3) so metadata attaches |

## 2. `FlightHealthFactGroup.cc` (393 lines)

### Includes and logging (1–16)

| Lines | What it does |
|---|---|
| 1 | own header |
| 3 | `<algorithm>` for `std::max`, `std::min`, `std::stable_sort` |
| 5–14 | QGC headers: `AppMessages` (`QGC::runningUnitTests()`), battery list model, `FlyViewSettings`, MAVLink enums, logging macro, `QmlObjectListModel`, `SettingsManager`, `Vehicle`, `VehicleGPSFactGroup`, `VehicleLinkManager` |
| 16 | `QGC_LOGGING_CATEGORY(FlightHealthLog, "Vehicle.FlightHealth")` — defines the category declared in the header |

### Alert latch (18–46)

| Lines | What it does |
|---|---|
| 18 | `update(level, nowMs)` |
| 20–22 | Unknown (no data) never raises and never changes the latch |
| 24–28 | **worse than what was alerted** → remember the new level, clear the recovery timer, return `true` (raise) |
| 30–31 | same level as alerted → still the same incident; clear any recovery timer |
| 32–33 | better, and the recovery timer is not running → start it now |
| 34–36 | better for at least 5 s → lower the latched level (a future degradation will alert again) |
| 39 | otherwise no alert |
| 42–46 | `reset()` → Ok, timer cleared |

### Constructor (48–86)

| Lines | What it does |
|---|---|
| 48–49 | `FactGroup(0, ":/json/Vehicle/FlightHealthFact.json", parent)` — update rate 0 = Fact changes notify immediately; JSON resource = metadata (file 3) |
| 51–57 | `_addFact(...)` ×7 — registers each Fact under its name; `FactGroup` attaches the JSON metadata (type, enum strings, units, decimals) |
| 59–60 | set battery % and loss % to NaN = "no data yet" (QML shows `--`) |
| 62 | start the monotonic clock |
| 64–67 | comments + configure the 500 ms evaluation timer, connect it to `_evaluate`. It is **not started** here — only on the first message — so the offline "planning" vehicle never runs timers |
| 69–74 | the grace timer: single shot, 10 s (500 ms in unit tests); when it fires, enable alerts and evaluate at once |
| 76–79 | defensive: without a vehicle, log a warning and stay Unknown |
| 81–85 | when QGC's link manager flips `communicationLost`, evaluate immediately instead of waiting up to 500 ms |

### Pure grading functions (88–154)

| Lines | What it does |
|---|---|
| 88–100 | **battery by percentage**: NaN → Unknown; ≤ critical → Critical; ≤ warning → Warning; else Ok |
| 102–120 | **battery by autopilot state** (`BATTERY_STATUS.charge_state`): OK/CHARGING → Ok; LOW → Warning; CRITICAL/EMERGENCY/FAILED/UNHEALTHY → Critical; undefined → Unknown |
| 122 | the worse of the two wins (so an autopilot failsafe is shown even if the % looks fine) |
| 125–138 | **GPS**: no GPS telemetry → Unknown; fix below 3D or fewer than critical satellites → Critical; fewer than warning satellites → Warning; else Ok |
| 140–154 | **link**: QGC comm-lost → Critical (checked first, it applies even if we have heard nothing); never heard → Unknown; silence > limit or loss ≥ limit → Warning; else Ok |

### Message hook (156–165)

| Lines | What it does |
|---|---|
| 156 | called by `Vehicle` for **every** MAVLink message; the message content is not needed |
| 158 | remember when the last message arrived (for the silence check) |
| 160–164 | first message: mark telemetry available, start the 500 ms timer and the grace timer |

### Reading inputs (167–245)

| Lines | What it does |
|---|---|
| 167–182 | `_readThresholds()`: start from defaults; if `FlyViewSettings` exists, read the six thresholds; the silence setting is seconds (double) → converted to ms |
| 184–205 | `_evaluateBatteries()`: loop over every battery group the vehicle has (`vehicle->batteries()`), grade each, keep the worst level and the lowest valid percentage; publish that percentage in `batteryPercent` |
| 207–220 | `_evaluateGpsFacts()`: take the vehicle's GPS group; read satellites (`count`) and fix (`lock`); publish satellites only once GPS telemetry exists; grade |
| 222–245 | `_updateLossPercent()`: take a sample of `messagesReceived`/`messagesLost`; if a counter went backwards (counters reset) restart the window (227–229); append and keep at most 11 samples (232–235); loss = Δlost / (Δreceived + Δlost) between oldest and newest (237–244); below 10 messages report 0 |

### Evaluation (247–273)

| Lines | What it does |
|---|---|
| 249–251 | no vehicle → nothing to do |
| 253–254 | one timestamp and one threshold read for the whole cycle (consistent decisions) |
| 256–257 | ask QGC's link manager whether communication is lost |
| 258–260 | heard anything yet? how long since the last message? is that over the silence limit? |
| 261–263 | packet loss over the window → `linkLossPercent` Fact (NaN before the first message); remembered for the message text |
| 265–267 | grade battery, GPS, link |
| 269–271 | update each metric (status Fact, banner, latch) |
| 272 | `overallStatus` = worst of the three (strip border colour) |

### Per-metric update (275–308) — the de-duplication point

| Lines | What it does |
|---|---|
| 277–278 | write the level into that metric's status Fact (the strip cell colour/text follows) |
| 280–282 | Unknown: leave banners and latch alone |
| 284–285 | this metric's banner slot; "did the banner list change?" flag |
| 287 | **recovered**: there is a banner and the level is now better than the banner's level |
| 288 | **expired**: the banner is a Warning and has been up for 10 s |
| 289–292 | either → remove the banner |
| 294–296 | only after the grace period, ask the latch; it says "raise" only for a real degradation |
| 297–300 | fill the banner: level, text, time raised |
| 301 | debug log line `alert metric: N level: N message: "…"` — what the e2e test counts |
| 302 | `healthAlert` signal, once per degradation |
| 305–307 | notify QML once if anything changed |

### Banner text (310–347)

| Lines | What it does |
|---|---|
| 315–324 | Battery: if no % is known (autopilot state only) → "Battery critical/low (reported by autopilot)"; else "Battery critical: 10% remaining" / "Battery low: 25% remaining" |
| 325–334 | GPS: Critical because of no 3D fix → "GPS lost: no 3D fix (N satellites)"; otherwise "GPS critical: only N satellites" / "GPS degraded: N satellites" |
| 335–343 | Link: Critical → "Telemetry link lost"; Warning because of silence → "…no data for N.N s"; otherwise "…N% packet loss". `tr()` makes all texts translatable |

### Alert list, dismiss, helper (349–393)

| Lines | What it does |
|---|---|
| 351–356 | collect the metrics that have a banner |
| 357–358 | sort Critical first; `stable_sort` keeps Battery, GPS, Link order among equals |
| 360–368 | build `[{metric, level, message}, …]` for QML |
| 371–376 | `dismissAlert`: reject invalid metric numbers (QML input) |
| 377–381 | remove that banner; the latch is **not** reset, so the same incident cannot come back |
| 384–393 | `_setFactValue`: set the Fact only if the value really changed; NaN ≠ NaN in C++, so "both NaN" is treated as equal. Avoids needless QML updates every 500 ms |

## 3. `FlightHealthFact.json` (54 lines)

| Lines | What it does |
|---|---|
| 2–4 | file header QGC's `FactMetaData` loader expects; the Facts are in the `QGC.MetaData.Facts` array |
| 6–12 | `batteryStatus`: uint8, `enumStrings` "Unknown,OK,Warning,Critical" ↔ `enumValues` 0–3. That is why QML can show `statusFact.enumStringValue` ("Warning") |
| 13–33 | same for `gpsStatus`, `linkStatus`, `overallStatus` |
| 34–40 | `batteryPercent`: double, 0 decimals, unit % |
| 41–45 | `gpsSatellites`: uint32 |
| 46–52 | `linkLossPercent`: double, 0 decimals, unit % — `shortDesc` "Link Packet Loss (5 s)" is the name shown in QGC's telemetry value picker |

## 4. `FlightHealthStrip.qml` (82 lines)

| Lines | What it does |
|---|---|
| 1–5 | imports: Qt Quick, layouts, QGC module (gives `FlightHealthFactGroup` enums, `ScreenTools`, `QGCPalette`), QGC controls |
| 7–8 | comment: this file only renders |
| 9 | the strip is a `Rectangle` |
| 12–13 | size = content + margins on both sides |
| 14 | rounded corners scaled to the font size (works on any screen DPI) |
| 15 | background = QGC window colour at 85 % opacity, so the map shows through slightly |
| 16–17 | 1-px border in the **overall** level colour |
| 19 | `vehicle` property, set by the parent (the active vehicle) |
| 21 | `_health` = `vehicle.flightHealth` or null when no vehicle |
| 22 | margin based on font width |
| 24–31 | `levelColor(level)`: Ok → green, Warning → orange, Critical → red, anything else → grey. Colours come from QGC's palette, so light/dark themes work |
| 33 | the palette object (enabled colour group) |
| 35–38 | a centred row of cells, spacing 1.5 character widths |
| 40–52 | **Battery cell**: battery icon; title "Battery"; status Fact `batteryStatus`; value `--` while unknown else "NN%" (the Fact's `valueString` already rounded by the JSON's decimal places); colour from the status |
| 54–62 | **GPS cell**: GPS icon; value "N sats" once the status is known, else `--` |
| 64–80 | **Link cell**: telemetry icon; `--` while unknown, "Lost" when Critical, else "N% loss" from `linkLossPercent` |
| 41, 55, 65 | `objectName`s let UI tests find the cells |

## 5. `FlightHealthStripItem.qml` (43 lines)

| Lines | What it does |
|---|---|
| 7–8 | comment: icon, name, value **and status text**, so it is readable without colour (colour-blind users, grey-scale screenshots) |
| 9–12 | a row with half-character spacing |
| 14–18 | inputs: icon path, title, value text, status Fact, colour |
| 20–27 | `QGCColoredImage`: the SVG icon tinted in the level colour, 1.2 × font height |
| 29–30 | a column for the two text lines |
| 32–35 | line 1, bold: "Battery  25%" |
| 37–41 | line 2, small, in the level colour: the Fact's enum text ("OK", "Warning", "Critical", "Unknown") |

## 6. `FlightHealthAlertBanner.qml` (76 lines)

| Lines | What it does |
|---|---|
| 1 | `pragma ComponentBehavior: Bound` — delegates may only use their `required` properties (modern, safer QML) |
| 3–7 | imports |
| 9–11 | comment: de-duplication and expiry live in C++ |
| 12–15 | a vertical `Column` of banners with a small gap |
| 17–19 | `vehicle` input and `_health` shortcut (same pattern as the strip) |
| 21 | palette |
| 23–24 | `Repeater` over `activeAlerts` (an empty list without a vehicle). When C++ emits `activeAlertsChanged`, the Repeater rebuilds |
| 26–29 | each banner is a `Rectangle`; `required property var modelData` = one `{metric, level, message}` |
| 31 | is this one Critical? |
| 33 | `objectName` "flightHealthAlert0/1/2" for tests |
| 34–36 | size from content; rounded corners |
| 37 | red for Critical, orange for Warning |
| 38 | centred horizontally |
| 40–43 | fade in over 250 ms when created |
| 45–48 | content row |
| 50–54 | bold "CRITICAL" / "WARNING" |
| 56–60 | the message from C++ |
| 62–72 | "✕" with an enlarged click area; click → `dismissAlert(metric)` in C++ |

## 7. `FlightHealthFactGroupTest.h` (20 lines)

Declares `class FlightHealthFactGroupTest : public VehicleTestManualConnect` (QGC's test base
class that can connect a simulated `MockLink` vehicle on demand, line 3 includes it) with private
slots, one per test:
`_testBatteryLevel` (+`_data`), `_testGpsLevel` (+`_data`), `_testLinkLevel` (+`_data`),
`_testAlertLatchSuppressesDuplicates`, `_testCommLostRaisesSingleAlert`. Qt Test runs every
private slot as a test; a `_data` slot supplies rows for the slot of the same name.

## 8. `FlightHealthFactGroupTest.cc` (203 lines)

| Lines | What it does |
|---|---|
| 1–11 | includes: Qt Test, the class under test, MAVLink enums, QGC's `MockLink` (a fake vehicle inside the process), `UnitTest` helpers (`QVERIFY_TRUE_WAIT`, `TestTimeout`), `Vehicle`, `VehicleLinkManager` |
| 15–17 | short alias for `Level`; `kDefaults` = default thresholds |
| 19–28 | helper: count `healthAlert` signals for the Link metric |
| 30–38 | helper: is there a banner for a metric? |
| 42–62 | battery table, 9 rows: no data; full; 31 % (just above warning); 30 % (at warning → Warning, checks "at or below"); 15 % (at critical); autopilot LOW wins over 80 %; EMERGENCY wins over 50 %; 10 % worse than LOW; state only (no %) |
| 64–71 | runs each row through `evaluateBattery` |
| 73–88 | GPS table, 8 rows: no telemetry; 12 sats 3D; exactly 8 (= Ok, "below" is strict); 7 → Warning; 4 → Critical; 2D fix with 12 sats → Critical; no fix; RTK fixed → Ok |
| 90–98 | runs each row through `evaluateGps` |
| 100–114 | link table, 6 rows: never heard; healthy; 2000 ms silence (= Ok, strict); 2001 ms → Warning; 10 % loss → Warning; comm lost → Critical |
| 116–126 | runs each row through `evaluateLink` |
| 128–148 | latch test, step by step with explicit times: Ok and Unknown never alert; Warning alerts; same Warning does not; brief recovery then Warning again just under 5 s → no alert; Critical alerts; Ok held 5 s lowers the latch; new Warning alerts again |
| 150–201 | **integration test with a simulated vehicle**: connect `MockLink` (ArduPilot) (152); the vehicle has the group and it is registered as `flightHealth` (156–158); wait for initial connect (160–161); expect QGC's own "giving up command" warning that comm loss causes (164–165); wait until link is Ok and battery/GPS are known (167–172); spy on `healthAlert` (174–175); cut the mock link → Critical within detection time, exactly 1 alert, banner present (181–185); restore → banner gone (188–191); cut again within the hold time → still exactly 1 alert (194–197); clean up (199–200) |
| 203 | `UT_REGISTER_TEST(...)` registers the test with labels Integration + Vehicle (used by `ctest -L`) |

27 results in total: 9 + 8 + 6 data rows + latch + integration test + Qt Test's automatic
`initTestCase`/`cleanupTestCase`.

## 9. `Vehicle.h` (5 changed places)

| Change | What it does |
|---|---|
| line 36 `class FlightHealthFactGroup;` (forward declaration) | lets the header use the pointer type |
| line 95 `Q_MOC_INCLUDE("FlightHealthFactGroup.h")` | tells moc to include the full header so the `Q_PROPERTY` type is known to QML |
| `Q_PROPERTY(FlightHealthFactGroup* flightHealth READ flightHealthFactGroup CONSTANT)` | **the QML entry point**: `vehicle.flightHealth` |
| line 570 `FlightHealthFactGroup* flightHealthFactGroup() { return _flightHealthFactGroup; }` | C++ getter (used by QML and the test) |
| line 1094 `const QString _flightHealthFactGroupName = "flightHealth";` | registration name (also the prefix in the telemetry value picker / CSV log) |
| line 1115 `FlightHealthFactGroup* _flightHealthFactGroup = nullptr;` | the pointer member |

## 10. `Vehicle.cc` (3 changed places)

| Change | What it does |
|---|---|
| `#include "FlightHealthFactGroup.h"` | full class needed to construct it |
| line 333 `_flightHealthFactGroup = new FlightHealthFactGroup(this, this);` in `_commonInit`, after the battery/ESC list models | creates one group per vehicle, parented to the vehicle (deleted with it). The comment explains the order: it reads groups created just above |
| line 366 `_addFactGroup(_flightHealthFactGroup, _flightHealthFactGroupName);` | registers it with the vehicle: from now on `Vehicle::_mavlinkMessageReceived` calls its `handleMessage` for every message, and its Facts are visible to the value picker and CSV logging |

## 11. `src/Vehicle/FactGroups/CMakeLists.txt` (2 changed places)

| Change | What it does |
|---|---|
| `FlightHealthFactGroup.cc` / `.h` added to `target_sources` | compile the class into QGroundControl |
| `FlightHealthFact.json` added to `JSON_FILES` | embedded by the existing `qt_add_resources(... PREFIX "/json/Vehicle")` → available at `:/json/Vehicle/FlightHealthFact.json` |

## 12. `src/FlyView/CMakeLists.txt` (1 changed place)

Adds `FlightHealthAlertBanner.qml`, `FlightHealthStrip.qml`, `FlightHealthStripItem.qml` to
`qt_add_qml_module(FlyViewModule …)` so they are compiled into the module and usable by name.

## 13. `FlyViewWidgetLayer.qml` (2 changed places)

| Change | What it does |
|---|---|
| line 49 `topEdgeCenterInset: Math.max(mapScale.topEdgeCenterInset, flightHealthStrip.visible ? … : 0)` | tells the map how much of the top centre is covered, so map-centring and other widgets keep clear of the strip |
| lines 174–185 `FlightHealthStrip { … }` | anchored top centre with QGC's standard tool margin; `z: zOrderWidgets` (same layer as other widgets); `vehicle: _root._activeVehicle`; visible only with an active vehicle **and** the setting on |
| lines 187–194 `FlightHealthAlertBanner { … }` | anchored just below the strip; `z: zOrderTopMost` so banners are above other widgets; same vehicle; hidden together with the strip |

## 14. `FlyView.SettingsGroup.json` (7 new entries)

Each entry: `name` (key in QSettings and in C++), `shortDesc` (tooltip/help), `type`, `default`,
`min`/`max` (the settings page refuses values outside), `units`, `label` (text on the page),
`keywords` (settings search).

| name | type | default | range |
|---|---|---|---|
| `showFlightHealthStrip` | bool | true | — |
| `healthBatteryWarningPercent` | uint32 % | 30 | 1–99 |
| `healthBatteryCriticalPercent` | uint32 % | 15 | 0–98 |
| `healthGpsWarningSatellites` | uint32 | 8 | 1–50 |
| `healthGpsCriticalSatellites` | uint32 | 5 | 0–49 |
| `healthLinkWarningLossPercent` | uint32 % | 10 | 1–100 |
| `healthLinkWarningSilence` | double s, 1 decimal | 2.0 | 0.5–3.0 (max stays under QGC's 3.5 s comm-lost, so Warning always comes before Critical) |

## 15–16. `FlyViewSettings.h` / `.cc` (7 lines each)

`DEFINE_SETTINGFACT(showFlightHealthStrip)` (header) declares `Fact* showFlightHealthStrip()` and
its storage; `DECLARE_SETTINGSFACT(FlyViewSettings, showFlightHealthStrip)` (source) creates the
`SettingsFact` from the JSON entry of the same name on first use. One pair per setting, 7 pairs.
QML reaches them as `QGroundControl.settingsManager.flyViewSettings.<name>`.

## 17. `FlyView.SettingsUI.json` (2 changed places)

| Change | What it does |
|---|---|
| `"healthStripOn": "QGroundControl.settingsManager.flyViewSettings.showFlightHealthStrip.rawValue"` in `bindings` | a named expression the page can use |
| new group `"heading": "Flight Health Strip"` with 7 controls | one control per setting; the six thresholds have `"enableWhen": "healthStripOn"` (greyed out while the strip is off); `keywords` make the section findable by settings search |

## 18. `test/Vehicle/CMakeLists.txt` (2 changed places)

| Change | What it does |
|---|---|
| `FlightHealthFactGroupTest.cc` / `.h` in `target_sources` | compile the test into the test build |
| `add_qgc_test(FlightHealthFactGroupTest LABELS Integration Vehicle)` | register with CTest, so `ctest -R FlightHealth` or `-L Vehicle` runs it |
