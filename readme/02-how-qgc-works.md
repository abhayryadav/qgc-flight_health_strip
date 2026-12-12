# How QGroundControl works (the parts that matter for the Flight Health Strip)

QGroundControl (QGC) is a C++/Qt 6 application with a QML user interface. This page walks through
what happens from "program starts" to "a coloured cell on screen", using the real class and file
names of QGC Stable_V5.1 (the code is in `~/qgc-dev/qgroundcontrol/src/` once the scripts have cloned it). Diagrams of the same flow are in
[03-data-flow-diagrams.md](03-data-flow-diagrams.md).

## 1. The layers

```
┌─────────────────────────────────────────────────────────────────────────────┐
│ QML user interface      src/MainWindow, src/FlyView, src/PlanView, ...       │  what you see
│   reads Q_PROPERTYs, calls Q_INVOKABLE methods, never parses MAVLink         │
├─────────────────────────────────────────────────────────────────────────────┤
│ Fact system             src/FactSystem  (Fact, FactGroup, FactMetaData,      │  values + their
│                         SettingsFact, ParameterManager)                      │  meaning (units,…)
├─────────────────────────────────────────────────────────────────────────────┤
│ Vehicle model           src/Vehicle  (MultiVehicleManager, Vehicle,          │  one object per
│                         VehicleLinkManager, FactGroups/*)                    │  connected drone
├─────────────────────────────────────────────────────────────────────────────┤
│ Firmware plugins        src/FirmwarePlugin/APM, src/FirmwarePlugin/PX4       │  autopilot quirks
├─────────────────────────────────────────────────────────────────────────────┤
│ Communication           src/Comms  (LinkManager, UDPLink, TCPLink,           │  bytes in/out
│                         SerialLink, MAVLinkProtocol)                         │
└─────────────────────────────────────────────────────────────────────────────┘
          ▲ MAVLink bytes over UDP / TCP / serial / Bluetooth
   autopilot (ArduPilot, PX4) — real or SITL
```

Settings (`src/Settings`, `SettingsManager`) sit beside the stack: every user setting is a Fact
too, stored on disk with `QSettings` (`~/.config/QGroundControl/QGroundControl.ini`).

## 2. Start-up

1. `src/main.cc` creates `QGCApplication` and calls `app.init()`, then `app.exec()` (the Qt event
   loop — from here on everything is driven by signals and timers, single-threaded for the UI).
2. `QGCApplication` creates the singletons: `LinkManager`, `MAVLinkProtocol`,
   `MultiVehicleManager`, `SettingsManager`, … Each is reached with `Xxx::instance()`.
3. `QGCCorePlugin::createRootWindow()` loads `qrc:/qml/QGroundControl/MainWindow.qml`
   (file `src/MainWindow/MainWindow.qml`). That window holds the toolbar and swaps between
   Fly View, Plan View, Analyze and Settings.
4. `LinkManager` starts the **auto-connect** links. With default settings it opens a UDP link on
   port **14550** — the standard port every autopilot/simulator sends to. That is why SITL appears
   without any clicking.

## 3. From bytes to a Vehicle object

```
UDPLink ──bytesReceived──► MAVLinkProtocol::receiveBytes ──messageReceived──► Vehicle::_mavlinkMessageReceived
                                    │
                                    └── first HEARTBEAT from a new system id ──vehicleHeartbeatInfo──►
                                        MultiVehicleManager::_vehicleHeartbeatInfo  →  new Vehicle(...)
```

* **`LinkInterface`** (UDPLink, TCPLink, SerialLink …) only moves bytes. Each link emits
  `bytesReceived(link, data)`; `LinkManager` connects that signal to
  `MAVLinkProtocol::receiveBytes` (`src/Comms/LinkManager.cc:177`).
* **`MAVLinkProtocol`** runs the MAVLink parser over the bytes. For every complete message it emits
  `messageReceived(link, message)` (`src/Comms/MAVLinkProtocol.cc:290`). For heartbeats it also
  emits `vehicleHeartbeatInfo`.
* **`MultiVehicleManager`** listens to `vehicleHeartbeatInfo`. A heartbeat from an unknown system
  id creates a `Vehicle` (`src/Vehicle/MultiVehicleManager.cc:116`) and makes it the
  **active vehicle** — the one the Fly View shows (`QGroundControl.multiVehicleManager.activeVehicle` in QML).
* **`Vehicle`** connects to `MAVLinkProtocol::messageReceived` itself (`Vehicle.cc:124`) and
  ignores messages from other system ids.

## 4. Inside a Vehicle: what happens to each message

`Vehicle::_mavlinkMessageReceived` (`src/Vehicle/Vehicle.cc:529`) runs for every message, in this order:

1. `VehicleLinkManager::mavlinkMessageReceived` — notes that this link is alive (heartbeat time).
2. Counts `_messagesReceived`; compares the MAVLink **sequence number** with the expected one and
   adds gaps to `_messagesLost`. (The Flight Health Strip's packet-loss % is computed from these two counters.)
3. The firmware plugin may adjust the message; `QGCCorePlugin` may inspect it.
4. Protocol managers get it: parameters (`ParameterManager`), FTP, terrain, camera images,
   Remote ID, request-message coordinator.
5. Battery fact groups are created on demand (one per battery id seen in `BATTERY_STATUS`).
6. **Every FactGroup gets `handleMessage(vehicle, message)`** (`Vehicle.cc:592-594`):
   * `VehicleGPSFactGroup` decodes `GPS_RAW_INT` → Facts `count` (satellites), `lock` (fix type), `hdop` …
   * `BatteryFactGroup` decodes `BATTERY_STATUS` → `percentRemaining`, `chargeState`, `voltage` …
   * **`FlightHealthFactGroup`** (ours) only notes "a message arrived now" — see section 7.
7. `Vehicle` handles the rest itself (home position, heartbeat → armed/flight mode, …).

### Communication lost

`VehicleLinkManager` checks once a second (`_commLostCheckTimeoutMSecs = 1000`) whether a heartbeat
arrived in the last **3.5 s** (`_heartbeatMaxElpasedMSecs = 3500`). If not, it sets
`communicationLost = true` and emits `communicationLostChanged`; QGC then shows its own
"communication lost" state. The Flight Health Strip uses this same signal for **Link Critical**,
so the strip and the rest of QGC never disagree about a lost link.

## 5. The Fact system

A **Fact** is one named value plus metadata (type, units, decimal places, min/max, enum strings).
QML binds to `fact.rawValue`, `fact.valueString`, `fact.enumStringValue`, `fact.units` and
updates automatically when the value changes (Qt property bindings).

A **FactGroup** is a named set of Facts, e.g. `vehicle.gps`, `vehicle.battery0`,
`vehicle.flightHealth`. Its metadata comes from a JSON file compiled into the program as a Qt
resource (e.g. `:/json/Vehicle/GPSFact.json`). `FactGroup::_addFact()` looks the Fact up by name in
that JSON and attaches the metadata (`src/FactSystem/FactGroup.cc:116`).

Why use Facts instead of plain properties?

* every Fact automatically appears in QGC's **telemetry value picker** (the values bar under the
  instrument panel) and in **telemetry CSV logging** — no extra code;
* units, rounding and enum text come from JSON, not from QML code;
* consistent with the rest of QGC, so upstream reviewers recognise the pattern.

A **SettingsFact** is a Fact that saves itself to `QSettings`. A **SettingsGroup**
(e.g. `FlyViewSettings`) declares its settings in a JSON file (`FlyView.SettingsGroup.json`) and
with the macros `DEFINE_SETTINGFACT` (header) / `DECLARE_SETTINGSFACT` (source). The Settings
pages are generated from `src/AppSettings/pages/*.SettingsUI.json`, which only lists which
settings to show and when they are enabled.

## 6. QML and C++ talking to each other

* C++ classes marked `QML_ELEMENT` are registered in the `QGroundControl` QML module at build time,
  so QML can use their **enums** (`FlightHealthFactGroup.Critical`) and type names.
  `QML_UNCREATABLE` means QML may not create them — they come from C++ (`vehicle.flightHealth`).
* `Q_PROPERTY(... NOTIFY xxxChanged)` → QML re-evaluates every binding that reads it when the
  signal is emitted. `CONSTANT` properties never change (the Fact *objects* are constant; their
  values change and notify on their own).
* `Q_INVOKABLE` methods can be called from QML (`dismissAlert(metric)`).
* QML files are compiled into the module by `qt_add_qml_module` in each folder's
  `CMakeLists.txt`; a new `.qml` file must be listed there or QML cannot find it.

## 7. Where the Flight Health Strip fits in

```
Vehicle
 ├── gpsFactGroup()            ── Facts count, lock          (filled from GPS_RAW_INT)
 ├── batteries()               ── BatteryFactGroup per id   (filled from BATTERY_STATUS)
 ├── vehicleLinkManager()      ── communicationLost         (heartbeat timeout)
 ├── messagesReceived/Lost     ── counters                  (sequence numbers)
 └── flightHealth  ◄── NEW: FlightHealthFactGroup
        reads the four sources above every 500 ms (it does not decode MAVLink itself),
        writes Facts batteryStatus/gpsStatus/linkStatus/overallStatus (+ the values shown),
        keeps a de-duplicated activeAlerts list, emits healthAlert once per degradation
            │
            ▼ Q_PROPERTY bindings
FlyViewWidgetLayer.qml
 ├── FlightHealthStrip.qml       three FlightHealthStripItem cells, colour by level
 └── FlightHealthAlertBanner.qml one banner per active alert, ✕ calls dismissAlert()
```

Design choices (details in [docs/05-design.md](../docs/05-design.md)):

* **Reuse, don't re-decode.** The group reads Facts that QGC already fills. If QGC fixes or
  extends how it reads batteries/GPS (e.g. PX4 vs ArduPilot differences, high-latency links),
  the strip follows automatically.
* **Logic in C++, rendering in QML.** Levels, thresholds, de-duplication and expiry are in C++,
  where they are unit-tested (`test/Vehicle/FlightHealthFactGroupTest.cc`). QML has no logic
  beyond choosing a colour.
* **No new MAVLink traffic.** The feature sends nothing to the vehicle.
* **Per vehicle.** Each `Vehicle` has its own group; the strip follows the active vehicle.

## 8. Firmware plugins (why ArduPilot and PX4 both work)

`FirmwarePluginManager` picks `APMFirmwarePlugin` or `PX4FirmwarePlugin` from the heartbeat's
autopilot type. Plugins handle flight-mode names, parameter quirks and message adjustments. The
Facts we read (`BATTERY_STATUS` percentage, `GPS_RAW_INT` satellites/fix, heartbeats) are standard
MAVLink and are filled the same way for both autopilots, so the strip needs no per-firmware code.

## 9. Build system in one paragraph

CMake (`CMakeLists.txt` at the top and in every `src/` folder) builds one executable. Third-party
libraries (MAVLink headers, GStreamer glue, …) are fetched at configure time by **CPM**.
`tools/configure.py` is a thin wrapper that runs CMake with the right options. Unit tests are built
into the same executable when configured with `--testing` and run through `ctest`. On Linux,
`cmake --install` bundles Qt and libraries into an **AppImage** (`cmake/install/CreateAppImage.cmake`).
Details: [docs/03-build.md](../docs/03-build.md).
