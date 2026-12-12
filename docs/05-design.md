# 5. Flight Health Strip: design

## 5.1 Requirements → implementation

| Requirement | How it is met |
|---|---|
| Strip in the Fly View with battery %, GPS satellites, link status | `FlightHealthStrip.qml`, top-centre of the Fly View |
| Color-coded OK / Warning / Critical | green / orange / red from `QGCPalette`, **plus the status as text** so color is not the only cue; grey = Unknown (no data yet) |
| Alert banner when health gets worse | `FlightHealthAlertBanner.qml` under the strip |
| No duplicate alerts | `FlightHealthAlertLatch` (C++), see §5.4 |
| Use QGC's Vehicle / Fact system, C++ backend exposed to QML | `FlightHealthFactGroup` is a `FactGroup` owned by each `Vehicle`, registered like the GPS/battery groups and exposed as `vehicle.flightHealth` |

## 5.2 Architecture

```
 MAVLink ─▶ Vehicle ─┬─▶ BatteryFactGroup(s)  percentRemaining, chargeState ─┐
                     ├─▶ VehicleGPSFactGroup   count, lock ──────────────────┤ read every 500 ms
                     ├─▶ VehicleLinkManager    communicationLost ────────────┤ (+ immediately on
                     ├─▶ messagesReceived / messagesLost (seq-gap counters) ─┤  comm-lost change)
                     └─▶ FlightHealthFactGroup::handleMessage()  (last-message time)
                                   │
            FlyViewSettings ──────▶│ thresholds (Fact-system settings, user-editable)
                                   ▼
                    FlightHealthFactGroup  (C++, one per vehicle)
                    ├─ Facts: batteryStatus gpsStatus linkStatus overallStatus
                    │         batteryPercent gpsSatellites linkLossPercent
                    ├─ activeAlerts (Q_PROPERTY list) + healthAlert(...) signal
                    └─ dismissAlert(metric)  (Q_INVOKABLE)
                                   │  QGroundControl.multiVehicleManager.activeVehicle.flightHealth
                                   ▼
          FlyViewWidgetLayer.qml ─▶ FlightHealthStrip.qml (+ FlightHealthStripItem.qml)
                                 ─▶ FlightHealthAlertBanner.qml
```

Why a **FactGroup** rather than a stand-alone helper:

* It reuses the data QGC already parses (`BatteryFactGroup`, `VehicleGPSFactGroup`,
  `VehicleLinkManager`). Nothing re-parses MAVLink.
* `Vehicle` already calls `handleMessage()` on every registered fact group for every message from
  that vehicle, which gives "time since last message" for free.
* Health levels are real **Facts** with enum metadata (`FlightHealthFact.json`). QML gets
  `statusFact.enumStringValue` ("OK", "Warning", …) for free, and the values automatically show up
  wherever QGC iterates `Vehicle::factGroupNames()`: the instrument-panel telemetry value picker
  (`InstrumentValueData.cc`) and CSV telemetry logging (`Vehicle::_initializeCsv` /
  `_writeCsvLine`, columns `flightHealth.batteryStatus`, …).
* One instance per `Vehicle`, so multi-vehicle works and switching the active vehicle switches the
  strip.
* Thresholds are Fact-system **settings** in the existing `FlyView` settings group, so they persist,
  have min/max validation, and appear in *Application Settings → Fly View → Flight Health Strip* from
  JSON alone (`FlyView.SettingsUI.json`). No new settings QML was needed.

## 5.3 Level rules

Levels: `Unknown (0) < OK (1) < Warning (2) < Critical (3)`. A larger number is always worse, so
"overall" is just the maximum.

| Metric | Unknown | OK | Warning | Critical |
|---|---|---|---|---|
| **Battery** (worst of all batteries) | no % and no charge state | above warning % | ≤ **30 %** *or* autopilot charge state `LOW` | ≤ **15 %** *or* charge state `CRITICAL` / `EMERGENCY` / `FAILED` / `UNHEALTHY` |
| **GPS** (primary GPS) | no `GPS_RAW_INT` yet | 3D fix and ≥ 8 sats | 3D fix, < **8** sats | no 3D fix, or < **5** sats |
| **Link** | no message yet | otherwise | no message for > **2.0 s**, or ≥ **10 %** packet loss over the last 5 s | QGC's own *communication lost* (no heartbeat for 3.5 s) |

Bold numbers are defaults and can be changed in settings.

Decisions worth knowing:

* **The battery level is the worse of the percentage and the autopilot's own `chargeState`.** The
  autopilot knows its failsafe configuration (voltage / mAh thresholds), and QGC should never show
  "OK" while the vehicle itself reports critical.
* **QGC's existing battery-indicator thresholds were not reused.** `BatteryIndicatorSettings.threshold1/2`
  (defaults 80 % / 60 %) only choose the toolbar gauge color (green → yellow-green → yellow).
  Reusing them would raise a *Warning* at 80 %.
* **Link Critical uses `VehicleLinkManager::communicationLost`**, the same signal that drives QGC's
  own "communication lost" handling, so the strip can never disagree with the rest of QGC.
  The strip adds an earlier *Warning* tier (silence or packet loss) before that point.
* **Packet loss is a 5-second sliding window** over `Vehicle::messagesReceived/messagesLost`.
  `Vehicle::mavlinkLossPercent` is cumulative since connect, so one old outage would keep the link
  "Warning" forever. The window needs ≥ 10 messages before it reports anything, and it resets if
  `Vehicle::resetCounters()` runs.
* **Unknown is never alerted.** Before data arrives the strip shows grey "--".

## 5.4 Alerts and de-duplication

Per metric, a `FlightHealthAlertLatch` remembers the **level that was last alerted**:

1. An alert is raised only when the level becomes **strictly worse** than the latched level.
   OK→Warning alerts, Warning→Critical alerts again (escalation), Warning→Warning does not.
2. The latch is lowered only after the metric has stayed better for **5 s**
   (`RecoveryHoldMs`). A value flapping around a threshold (e.g. 29 % ↔ 31 %, 7 ↔ 8 sats, a lossy
   link going in and out) is therefore one incident and raises one alert.
3. After a genuine recovery (better for 5 s), a new degradation alerts again, because it is a new incident.

Banner lifetime:

| Event | Banner |
|---|---|
| New alert | appears (fade-in), most severe first, one row per metric |
| Metric improves below the alert's level | removed immediately |
| Warning shown for 10 s | removed (it stays visible on the strip) |
| Critical | stays until the metric recovers or the user clicks ✕ |
| User clicks ✕ (`dismissAlert`) | removed; it reappears only if that metric gets worse |

**Startup grace period:** for the first 10 s after a vehicle connects, levels are shown but alerts are
held back, so the normal start-up transients (GPS acquiring, first battery message) do not flash
banners. When the grace period ends, any metric that is *still* bad raises its alert then. A vehicle
that connects with a low battery is still announced. Unit tests use 0.5 s, the same
`QGC::runningUnitTests()` switch that `VehicleLinkManager` uses for its timeouts.

## 5.5 UI

* **Strip**: rounded, semi-transparent window-colored box at the top centre. The border takes the
  overall color. Each cell shows icon (tinted), name + value (`Battery 72%`, `GPS 10 sats`,
  `Link 0% loss` / `Link Lost`) and the status word underneath in the level color. Icons are QGC's
  own toolbar icons (`Battery.svg`, `Gps.svg`, `TelemRSSI.svg`), so it matches the toolbar.
* **Banner**: one row per active alert, red (`CRITICAL`) or orange (`WARNING`), message text, ✕ to dismiss.
* Sizes come from `ScreenTools` and colors from `QGCPalette` (no hard-coded sizes, following the
  QGC QML rules). The only hard-coded color is white text on the red/orange banner.
* Hidden when there is no active vehicle or when *Show Flight Health Strip* is off.
* The strip reports its height through the Fly View's `topEdgeCenterInset`, so other widgets that
  honour tool insets do not draw under it.

## 5.6 Files

New (in `~/qgc-dev/qgroundcontrol`, copies in [`D:\qgc\src`](../src)):

| File | Purpose |
|---|---|
| `src/Vehicle/FactGroups/FlightHealthFactGroup.h/.cc` | C++ backend: level rules, loss window, alert latch, active alerts |
| `src/Vehicle/FactGroups/FlightHealthFact.json` | Fact metadata (names, enum strings, units) |
| `src/FlyView/FlightHealthStrip.qml` | the strip |
| `src/FlyView/FlightHealthStripItem.qml` | one strip cell |
| `src/FlyView/FlightHealthAlertBanner.qml` | the alert banner |
| `test/Vehicle/FlightHealthFactGroupTest.h/.cc` | unit + MockLink integration tests |

Modified:

| File | Change |
|---|---|
| `src/Vehicle/Vehicle.h/.cc` | create, register (`_addFactGroup(…, "flightHealth")`) and expose `flightHealth` |
| `src/Vehicle/FactGroups/CMakeLists.txt` | add sources and JSON resource |
| `src/Settings/FlyView.SettingsGroup.json`, `FlyViewSettings.h/.cc` | 7 new settings (show strip + 6 thresholds) |
| `src/AppSettings/pages/FlyView.SettingsUI.json` | "Flight Health Strip" section in the settings page |
| `src/FlyView/FlyViewWidgetLayer.qml` | place strip and banner, top-centre inset |
| `src/FlyView/CMakeLists.txt` | register the 3 QML files |
| `test/Vehicle/CMakeLists.txt` | register the test |

## 5.7 Settings

*Application Settings → Fly View → Flight Health Strip*:

| Setting (Fact name) | Default | Range |
|---|---|---|
| Show Flight Health Strip (`showFlightHealthStrip`) | on | |
| Battery warning at or below (`healthBatteryWarningPercent`) | 30 % | 1–99 |
| Battery critical at or below (`healthBatteryCriticalPercent`) | 15 % | 0–98 |
| GPS warning below satellites (`healthGpsWarningSatellites`) | 8 | 1–50 |
| GPS critical below satellites (`healthGpsCriticalSatellites`) | 5 | 0–49 |
| Link warning at packet loss (`healthLinkWarningLossPercent`) | 10 % | 1–100 |
| Link warning after silence of (`healthLinkWarningSilence`) | 2.0 s | 0.5–3.0 (stays below QGC's 3.5 s comm-lost) |

## 5.8 Limitations / possible follow-ups

* Only the primary GPS (`gps`) is evaluated, not `gps2`.
* No audio announcement. QGC's `AudioOutput` could speak Critical alerts.
* Warning thresholds are not cross-validated (setting critical above warning is allowed; the
  stricter rule simply wins).
* Link Warning thresholds were checked with the SITL proxy only (40 % drop → Warning at the first
  ≥ 10 % window). Real radios (e.g. SiK) may want a different loss threshold.
* **The banner text is a snapshot from the moment the alert was raised.** With 40 % drop the alert
  fires as soon as the 5 s window crosses 10 %, so the banner says "10 % packet loss" (10–14 % across
  the test runs) while the strip keeps showing the live value ("40 % loss"). See
  [screenshot 09](screenshots/09-link-degraded.png).
  A follow-up could refresh the message while the alert stays at the same level, without
  re-raising it.
* **QGC's stock "Vehicle Error" popup (critical `STATUSTEXT`) opens at the same top-centre
  position** and covers the strip and banner until the operator clicks it. After a GPS fault
  ArduPilot sends several such messages (e.g. "EKF3 lane switch", "EKF variance"). The popup is
  upstream behaviour and was left unchanged. Moving the strip, or offsetting the popup by
  `topEdgeCenterInset`, would be a separate UX decision.
