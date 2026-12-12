# Wire diagrams: how data flows

Plain-text diagrams, so they read the same in a terminal, an editor or a browser. Arrows show
the direction data moves. `file:line` references are to the QGC source (`~/qgc-dev/qgroundcontrol`, and the `src/` copies).

1. [Test bench: SITL, proxy, fault injector, QGC](#1-test-bench-sitl-proxy-fault-injector-qgc)
2. [Inside QGC: one MAVLink packet, start to screen](#2-inside-qgc-one-mavlink-packet-start-to-screen)
3. [The 500 ms evaluation cycle](#3-the-500-ms-evaluation-cycle)
4. [Levels: how each metric is graded](#4-levels-how-each-metric-is-graded)
5. [Alerts: de-duplication state machine](#5-alerts-de-duplication-state-machine)
6. [Banner lifetime](#6-banner-lifetime)
7. [Settings flow](#7-settings-flow)
8. [Start-up timeline](#8-start-up-timeline)
9. [Fault → evidence map (what each test step exercises)](#9-fault--evidence-map)
10. [Build pipeline](#10-build-pipeline)

---

## 1. Test bench: SITL, proxy, fault injector, QGC

```
                       Linux PC (or WSL2)  — everything on 127.0.0.1
 ┌──────────────────────────────────────────┐
 │ ArduPilot SITL  (arducopter, Copter-4.7.3)│      started by scripts/06-run-sitl.sh
 │  simulated quad, battery, GPS, sensors    │
 │                                           │
 │  SERIAL0  udpclient:127.0.0.1:14560 ──────┼──┐   MAVLink telemetry + replies
 │  SERIAL1  tcp server :5762  ◄─────────┐   │  │
 └───────────────────────────────────────┼───┘  │
                                         │      ▼
                 MAVLink commands        │  ┌──────────────────────────────┐
           (BATTERY_RESET, PARAM_SET     │  │ sitl_link_proxy.py           │
            SIM_GPS1_NUMSATS/ENABLE)     │  │  listens :14560 (SITL side)  │
                                         │  │  forwards ⇄ QGC :14550       │
 ┌───────────────────────────────────┐   │  │  drops N % of packets,       │
 │ fault_inject.py                   │───┘  │  N read from                 │
 │  battery 25 | gps-sats 6 | gps-off│      │  /tmp/qgc_link_drop          │
 │  link-drop 40 | link-cut | reset  │──────►  (re-read every 200 ms)      │
 └───────────────────────────────────┘ write└──────────────┬───────────────┘
            ▲                          file                │ UDP, both directions
            │ runs each step                               ▼
 ┌──────────┴────────────────────────┐      ┌──────────────────────────────┐
 │ 07-e2e-health-test.sh             │      │ QGroundControl               │
 │  Xvfb :99 virtual screen          │      │  UDP auto-connect link :14550│
 │  xdotool  (find/resize window,    │─────►│  Fly View + Flight Health    │
 │           close QGC pop-ups)      │      │  Strip + alert banners       │
 │  ImageMagick import (screenshots) │◄─────│  --logging:Vehicle.FlightHealth
 │  greps "alert metric" in QGC log  │ log  │   → "alert metric: …" lines  │
 └───────────────────────────────────┘      └──────────────────────────────┘
```

Why two SITL ports: faults are injected over SERIAL1 (TCP 5762), which does **not** pass through
the proxy. So battery/GPS faults can be injected and removed even while the QGC link is cut.

## 2. Inside QGC: one MAVLink packet, start to screen

```
 UDP datagram on :14550
        │
        ▼
 UDPLink (src/Comms/UDPLink.cc) ── bytesReceived(link, bytes) ──┐   connected in LinkManager.cc:177
                                                                ▼
 MAVLinkProtocol::receiveBytes (src/Comms/MAVLinkProtocol.cc:102)
        │ mavlink_parse_char() per byte → complete mavlink_message_t
        │
        ├─ HEARTBEAT from new sysid ─► vehicleHeartbeatInfo ─► MultiVehicleManager::_vehicleHeartbeatInfo
        │                                                       → new Vehicle(...)  (MultiVehicleManager.cc:116)
        │                                                       → setActiveVehicle()
        ▼
 emit messageReceived(link, msg)  (MAVLinkProtocol.cc:290)
        │
        ▼
 Vehicle::_mavlinkMessageReceived (src/Vehicle/Vehicle.cc:529)
        │
        ├─► VehicleLinkManager::mavlinkMessageReceived      heartbeat time → communicationLost flag
        ├─► _messagesReceived++, sequence gap → _messagesLost += gap
        ├─► firmware plugin / core plugin / parameter, FTP, terrain … managers
        ├─► BatteryFactGroupListModel::handleMessageForFactGroupCreation   (new battery id → new group)
        │
        └─► for each FactGroup: handleMessage(vehicle, msg)                (Vehicle.cc:592-594)
              │
              ├─ VehicleGPSFactGroup  GPS_RAW_INT    → count = satellites_visible, lock = fix_type
              ├─ BatteryFactGroup     BATTERY_STATUS → percentRemaining, chargeState
              ├─ …other groups…
              └─ FlightHealthFactGroup::handleMessage (FlightHealthFactGroup.cc:156)
                    _lastMessageMs = now
                    first message ever? → telemetryAvailable, start 500 ms timer + 10 s grace timer
                                                    │
                                                    ▼  (section 3, every 500 ms)
                                       FlightHealthFactGroup::_evaluate()
                                                    │
                     ┌──────────────────────────────┴───────────────────────────┐
                     ▼ Fact value changes (NOTIFY)                               ▼ activeAlertsChanged
 FlightHealthStrip.qml                                         FlightHealthAlertBanner.qml
   vehicle.flightHealth.batteryStatus / gpsStatus / linkStatus   Repeater over vehicle.flightHealth.activeAlerts
   + batteryPercent / gpsSatellites / linkLossPercent             orange = WARNING, red = CRITICAL
   colour: Ok green · Warning orange · Critical red · Unknown grey  ✕ → dismissAlert(metric)
                     │                                                   │
                     └──────────────► Qt Quick scene graph ─► window ◄──┘
```

## 3. The 500 ms evaluation cycle

`FlightHealthFactGroup::_evaluate()` (`FlightHealthFactGroup.cc:247`) — also runs immediately when
`VehicleLinkManager::communicationLostChanged` fires, and once when the grace period ends.

```
 _evaluate()
   │
   ├─ thresholds = _readThresholds()            ◄── FlyViewSettings (7 SettingsFacts, section 7)
   │
   ├─ LINK inputs
   │    communicationLost  ◄── VehicleLinkManager::communicationLost()   (no heartbeat 3.5 s)
   │    heardFrom          =   any message seen yet
   │    silenceMs          =   now − _lastMessageMs
   │    lossPercent        =   _updateLossPercent()
   │                            ring of 11 samples {messagesReceived, messagesLost}, one per cycle
   │                            → Δlost / (Δreceived + Δlost) over the last 10 cycles = 5 s
   │                            → 0 % if fewer than 10 messages in the window
   │    linkLossPercent Fact ◄── lossPercent (NaN before the first message)
   │
   ├─ battery = _evaluateBatteries()
   │    for every BatteryFactGroup in vehicle->batteries():
   │        level = evaluateBattery(percentRemaining, chargeState)   → keep the worst
   │        batteryPercent Fact ◄── lowest percentage
   │
   ├─ gps     = _evaluateGpsFacts()
   │    VehicleGPSFactGroup: count, lock, telemetryAvailable → evaluateGps()
   │    gpsSatellites Fact ◄── count
   │
   ├─ link    = evaluateLink(heardFrom, communicationLost, silenceMs, lossPercent)
   │
   ├─ _updateMetric(Battery, battery) ─┐
   ├─ _updateMetric(Gps, gps)          ├─ status Fact, banner list, alert latch  (sections 5, 6)
   ├─ _updateMetric(Link, link)       ─┘
   │
   └─ overallStatus Fact ◄── max(battery, gps, link)        (drives the strip's border colour)
```

## 4. Levels: how each metric is graded

Levels are ordered so that "bigger = worse": `Unknown 0 < Ok 1 < Warning 2 < Critical 3`.
Defaults shown; all thresholds are user settings.

```
 BATTERY  evaluateBattery(percent, chargeState)             (FlightHealthFactGroup.cc:88)
   percent NaN ............................................ Unknown
   percent ≤ 15 ........................................... Critical
   percent ≤ 30 ........................................... Warning
   else ................................................... Ok
   then  level = max(level, autopilot chargeState):
         OK/CHARGING → Ok · LOW → Warning · CRITICAL/EMERGENCY/FAILED/UNHEALTHY → Critical

 GPS      evaluateGps(telemetryAvailable, satellites, fixType)   (…cc:125)
   no GPS telemetry yet ................................... Unknown
   fix < 3D  OR  satellites < 5 ........................... Critical
   satellites < 8 ......................................... Warning
   else ................................................... Ok

 LINK     evaluateLink(heardFrom, commLost, silenceMs, loss%)   (…cc:140)
   QGC communication lost ................................. Critical
   nothing heard yet ...................................... Unknown
   silence > 2.0 s  OR  loss ≥ 10 % (last 5 s) ............ Warning
   else ................................................... Ok
```

Why Link Critical = QGC's comm-lost and not our own timer: one definition of "link lost" for the
whole program, already tuned and tested upstream.

## 5. Alerts: de-duplication state machine

One `FlightHealthAlertLatch` per metric (`FlightHealthFactGroup.cc:18`). It remembers the
**worst level already alerted**. `RecoveryHoldMs = 5000`.

```
                    level > alerted
        ┌─────────────────────────────────────────┐
        │                                         ▼
 ┌──────────────┐  level == alerted   ┌───────────────────────┐
 │ alerted = L  │◄────────────────────│ RAISE ALERT            │
 │ betterSince  │   (reset timer)     │ alerted = level        │
 │   = none     │                     │ emit healthAlert(...)  │
 └──────┬───────┘                     └───────────────────────┘
        │ level < alerted (better)
        ▼
 ┌──────────────────────────┐   still better after 5 s     ┌─────────────────────────┐
 │ betterSince = now        │─────────────────────────────►│ alerted = level (lower) │
 │ (start recovery timer)   │                              │ — a later degradation   │
 └──────┬───────────────────┘                              │   will alert again      │
        │ back to alerted level within 5 s                 └─────────────────────────┘
        ▼
   timer cleared, NO alert   ← this is what stops flapping values from spamming banners

 Unknown never changes the latch. While the 10 s start-up grace period runs, the latch is not
 updated at all, so a problem that still exists when the grace ends is alerted then.
```

Examples (battery, defaults):

| Sequence of values | Alerts raised |
|---|---|
| 100 → 25 | Warning |
| 25 → 25 (second command) | none (same level) |
| 25 → 10 | Critical (worse) |
| 10 → 100 → (5 s) → 25 | Critical first, then Warning again (it recovered for 5 s, so it is a new incident) |
| 25 → 35 → 25 within 5 s | Warning once only |

## 6. Banner lifetime

`_activeAlerts[metric]` holds at most one banner per metric (`_updateMetric`, `…cc:275`).

```
 raised (latch said so) ──► banner shown, sorted Critical first
        │
        ├─ metric improves below the banner's level ─────────► banner removed (recovered)
        ├─ banner is a WARNING and 10 s passed ───────────────► banner removed (expired)
        ├─ user clicks ✕  → dismissAlert(metric) ─────────────► banner removed
        │                     (latch unchanged: it does not come back unless it gets worse)
        └─ metric gets worse ─────────────────────────────────► replaced by the new, worse banner
 CRITICAL banners never expire on their own.
```

## 7. Settings flow

```
 FlyView.SettingsGroup.json   (7 new entries: name, type, default, min/max, units, label)
        │  compiled into the program as a resource
        ▼
 FlyViewSettings (C++)  DEFINE_SETTINGFACT / DECLARE_SETTINGSFACT → SettingsFact objects
        │  each SettingsFact loads/saves itself with QSettings
        │       ~/.config/QGroundControl/QGroundControl.ini   [FlyView] showFlightHealthStrip=…
        │
        ├──► Settings page:  FlyView.SettingsUI.json  "Flight Health Strip" section
        │       (QGC builds the controls; thresholds greyed out while the strip is off)
        │
        ├──► FlightHealthFactGroup::_readThresholds()   read every 500 ms → change applies at once
        │
        └──► FlyViewWidgetLayer.qml  visible: activeVehicle && showFlightHealthStrip
```

## 8. Start-up timeline

```
 t = 0      QGC starts, UDP :14550 listening. No vehicle → strip hidden.
 t ≈ 1 s    first HEARTBEAT → Vehicle created → strip visible, all cells "--" / Unknown (grey)
            FlightHealthFactGroup sees its first message → 500 ms timer + 10 s grace timer start
 t ≈ 1–10 s values arrive (BATTERY_STATUS, GPS_RAW_INT); cells turn green/orange/red,
            but NO alerts yet (GPS may still be acquiring, parameters downloading)
 t ≈ 11 s   grace ends → _alertsEnabled = true → anything still bad raises its alert now
 then       evaluation every 500 ms, immediately on comm-lost changes
```

## 9. Fault → evidence map

What `07-e2e-health-test.sh` does at each step, and what the C++ does with it.

| Step | Injection (path) | Telemetry change seen by QGC | Level change | Alert? |
|---|---|---|---|---|
| 02 battery 25 | TCP 5762 `MAV_CMD_BATTERY_RESET` | `BATTERY_STATUS.battery_remaining` 25 | Battery Ok→Warning | yes |
| 03 battery 25 | same | unchanged | none | **no** (duplicate) |
| 04 battery 10 | same | 10 | Warning→Critical | yes |
| 05 battery 100 | same | 100 | →Ok | no, banner cleared |
| 06 gps-sats 6 | `PARAM_SET SIM_GPS1_NUMSATS=6` | `GPS_RAW_INT.satellites_visible` 6 | Gps Ok→Warning | yes |
| 07 gps-off | `SIM_GPS1_ENABLE=0` | fix_type < 3D | Warning→Critical | yes |
| 08 gps-on | `SIM_GPS1_ENABLE=1` | 3D fix, 6 sats | Critical→Warning | **no** (improving) |
| 08b gps-sats 10 | `SIM_GPS1_NUMSATS=10` | 10 sats | →Ok | no |
| 09 link-drop 40 | `/tmp/qgc_link_drop`=40 | sequence gaps → messagesLost | Link Ok→Warning | yes |
| 10 link-cut | =100 | nothing arrives; heartbeat timeout | Warning→Critical | yes |
| 11 link-restore | =0 | messages again | →Ok | no |

Six alerts in total; recorded runs are in [docs/06-testing.md](../docs/06-testing.md#63-end-to-end-with-ardupilot-sitl).

## 10. Build pipeline

```
 ~/qgc  (this folder: scripts + patch + docs, no QGC)
        │
        ▼
 scripts/build-on-ubuntu.sh
        │
        ├─ 01  git clone QGC Stable_V5.1 ─► branch at 8229b8956 ─► git apply patches/0001-…patch
        │                                                          (18 files: 8 new, 10 changed)
        ├─ 02  apt: QGC's own package list (+ gcc-12 on 22.04)
        ├─ 03  Qt 6.11.1 (aqtinstall) + CMake ≥ 3.25 + tomli in ~/qgc-dev/.venv
        └─ 04  tools/configure.py ─► CMake ─► CPM downloads deps ─► Ninja compile
                                                                     │
                            ~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl
                                     │                    │
                       ctest (scripts/08)      SITL + e2e test (scripts/05, 06, 07)
```
