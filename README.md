# Flight Health Strip for QGroundControl

A **Flight Health Strip** for QGroundControl's Fly View. It shows **battery %**, **GPS satellites**
and **link status**, each colored **OK / Warning / Critical**, and an **alert banner** that appears
when health gets worse and is never repeated for the same incident. The backend is a C++
`FactGroup` attached to every `Vehicle` (QGC's existing Vehicle/Fact system) and exposed to QML as
`vehicle.flightHealth`.

This folder holds the project's scripts, the patch, documentation and logs. QGroundControl itself
is not included: on an Ubuntu PC, `scripts/build-on-ubuntu.sh` clones QGC at the tested commit,
applies [`patches/0001-feat-FlyView-flight-health-strip.patch`](patches/0001-feat-FlyView-flight-health-strip.patch)
and builds it.

**To run it, follow [HOW-TO-RUN.md](HOW-TO-RUN.md)** — every step from a fresh Ubuntu PC to QGC
connected to ArduPilot SITL with faults simulated, with checks and troubleshooting.
[`readme/`](readme/README.md) explains how QGC works, how data flows (diagrams), and the code and
every script line by line.

![Flight Health Strip and alert banner, captured from QGC connected to ArduPilot SITL](docs/screenshots/strip-closeup.png)

*From top: battery 25 % (Warning), battery 10 % (Critical), GPS switched off (Critical), link cut
(Critical). Captured from QGroundControl connected to ArduPilot SITL; full screenshots in
[docs/06-testing.md §6.3](docs/06-testing.md#63-end-to-end-with-ardupilot-sitl).*

---

## Contents

1. [Run it on a Linux machine](#run-it-on-a-linux-machine)
2. [What was built](#what-was-built)
3. [All scripts (developer reference)](#all-scripts-developer-reference)
4. [Testing summary](#testing-summary)
5. [Where things live](#where-things-live)
6. [Documentation index](#documentation-index)
7. [Source changes and suggested commit message](#source-changes-and-suggested-commit-message)
8. [Known issues and limitations](#known-issues-and-limitations)

---

## Run it on a Linux machine

The detailed guide is **[HOW-TO-RUN.md](HOW-TO-RUN.md)**. In short, on Ubuntu 22.04 or 24.04
(x86_64, about 20 GB free, internet for the first build), with this folder copied to `~/qgc`:

```bash
# 1. build our QGC (once, 30-90 min): clone QGC 8229b8956, apply the patch, install deps + Qt, build
bash ~/qgc/scripts/build-on-ubuntu.sh

# 2. build ArduPilot SITL (once, 10-25 min)
bash ~/qgc/scripts/05-setup-ardupilot-sitl.sh

# 3. every session - terminal 1: simulated drone (+ link relay)
bash ~/qgc/scripts/06-run-sitl.sh start
#    terminal 2: QGC - connects by itself on UDP 14550; the strip appears top-centre
~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl
#    terminal 3: simulate faults
source ~/qgc-dev/.venv/bin/activate && cd ~/qgc/scripts
python3 fault_inject.py battery 25     # Battery orange + "Battery low: 25% remaining"
python3 fault_inject.py battery 10     # red + "Battery critical: 10% remaining"
python3 fault_inject.py gps-off        # GPS red + "GPS lost: no 3D fix"
python3 fault_inject.py link-cut       # Link red + "Telemetry link lost"
python3 fault_inject.py reset          # everything back to green

# 4. stop
bash ~/qgc/scripts/06-run-sitl.sh stop     # and close QGC
```

---

## What was built

| Requirement | How |
|---|---|
| Build QGC from source on Linux | QGC **Stable_V5.1** (`8229b8956`) on **WSL2 Ubuntu 24.04**, Qt 6.11.1, GCC 13.3, CMake + Ninja |
| Connect to SITL | **ArduPilot Copter-4.7.3** SITL → small UDP relay (to simulate link faults) → QGC on UDP 14550 |
| Strip with battery %, GPS sats, link status | `FlightHealthStrip.qml` at the top centre of the Fly View |
| OK / Warning / Critical colors | levels computed in C++, colors from QGC's palette (green / orange / red, grey = no data) |
| Alert banner on worsening, no duplicates | per-metric *alert latch*: alerts only when a level becomes worse than the last alerted level, with a 5 s recovery hold against flapping |
| Simulate low battery, GPS loss, link loss | [`fault_inject.py`](scripts/fault_inject.py) (MAVLink commands/params to SITL) and [`sitl_link_proxy.py`](scripts/sitl_link_proxy.py) (packet drop / cut) |
| Use the Vehicle/Fact system with a C++ class exposed to QML | `FlightHealthFactGroup : FactGroup`, registered with `Vehicle::_addFactGroup()`, `Q_PROPERTY flightHealth` on `Vehicle`, Fact JSON metadata, thresholds as `FlyViewSettings` Facts |

### Level rules (defaults, all configurable)

| Metric | OK | Warning | Critical |
|---|---|---|---|
| Battery | > 30 % | ≤ 30 % or autopilot reports `LOW` | ≤ 15 % or autopilot reports `CRITICAL`/`EMERGENCY`/`FAILED`/`UNHEALTHY` |
| GPS | 3D fix, ≥ 8 sats | 3D fix, < 8 sats | no 3D fix or < 5 sats |
| Link | messages flowing | no message for 2 s, or ≥ 10 % packet loss (5 s window) | QGC's own *communication lost* (no heartbeat for 3.5 s) |

Grey "Unknown" is shown until data arrives and never raises an alert. Details and the reasoning
behind each rule are in [docs/05-design.md](docs/05-design.md).

### Alert behaviour

* One alert per metric per incident: OK→Warning alerts, Warning→Critical alerts again
  (escalation), but the same or a better level never alerts again.
* A metric must stay better for 5 s before a new degradation counts as a new incident, so values
  flapping around a threshold do not spam.
* Warnings leave the banner after 10 s (they stay on the strip). Critical alerts stay until the
  metric recovers or the user clicks ✕.
* No alerts for the first 10 s after connecting (start-up transients). Anything still bad after
  that is announced.

---

## All scripts (developer reference)

Every script, in the order it was used. On Ubuntu the folder is `~/qgc`; on the Windows
development machine the same scripts ran inside WSL as `/mnt/d/qgc/scripts`. Scripts find the
workspace from their own location, so it can be anywhere. Each script is safe to re-run. Wrap any
of them in `run-logged.sh <name>` to keep a log in `logs/<name>.log`.

```bash
S=~/qgc/scripts                              # in WSL on the dev machine: S=/mnt/d/qgc/scripts

bash $S/build-on-ubuntu.sh                   # = apt git/python + 01 + 02 + 03 + 04 below

bash $S/00-check-env.sh                      # what is installed (read-only)
bash $S/01-clone-qgc.sh                      # QGC Stable_V5.1 at 8229b8956 -> ~/qgc-dev/qgroundcontrol,
                                             #   feature branch, patches/0001-…patch applied (new machine)
sudo bash $S/02-install-system-deps.sh       # apt packages (QGC's own list + tooling); needs root
bash $S/03-install-qt.sh                     # Qt 6.11.1 via aqtinstall -> ~/Qt  (~6 min)
bash $S/05-setup-ardupilot-sitl.sh           # ArduPilot Copter-4.7.3 SITL + pymavlink/MAVProxy venv

bash $S/04-build-qgc.sh                      # configure + build (~10 min on 24 cores)
bash $S/08-run-tests.sh                      # Flight Health tests
bash $S/08-run-tests.sh full                 # whole Unit + Integration suite

bash $S/07-e2e-health-test.sh                # SITL + QGC + fault steps + screenshots (headless, ~3 min)

bash $S/09-export-patch.sh                   # re-export patches/ and src/ after editing the source
bash $S/10-baseline-compare.sh               # build unmodified QGC in a worktree, re-run given tests
```

On a plain Ubuntu PC, `bash scripts/build-on-ubuntu.sh` runs 01–04 in one go (Ubuntu 22.04 or 24.04).

Manual session (on the Ubuntu desktop, or the WSLg desktop on Windows):

```bash
bash $S/06-run-sitl.sh start                 # SITL + link proxy, QGC auto-connects on UDP 14550
~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl &

python3 $S/fault_inject.py battery 25        # Warning     (battery 10 -> Critical, 100 -> OK)
python3 $S/fault_inject.py gps-sats 6        # Warning     (gps-off -> Critical, gps-on -> OK)
python3 $S/fault_inject.py link-drop 40      # Warning     (link-cut -> Critical, link-restore -> OK)
python3 $S/fault_inject.py reset             # everything back to normal
bash $S/06-run-sitl.sh stop
```

(`fault_inject.py` needs the venv: `source ~/qgc-dev/.venv/bin/activate`.)

---

## Testing summary

| Test | Result |
|---|---|
| Feature tests (`FlightHealthFactGroupTest`: level rules, alert latch, MockLink comm-loss) | **27 / 27 passed** |
| End to end: ArduPilot SITL + QGC, 12 fault steps (low battery, GPS degraded/lost, packet loss, link cut, recoveries) | **6 alerts for 6 degradations**; none for the repeated 25 %, the Critical → Warning improvement or recoveries. Same result in 5 consecutive runs |
| Whole QGC suite (`Unit` + `Integration`, 266 tests) | 259 passed, 7 failed. All 7 also fail on **unmodified** QGC built on this machine (no Bluetooth in WSL; a survey-test hang; 4 intermittent MockLink UI tests) |

One open point: in 8 alternating runs of the 4 intermittent UI tests, the feature build failed 13 of
32 executions and unmodified QGC 8 of 32. That difference is not statistically significant
(p = 0.29), but a small timing effect is not ruled out. See
[docs/06-testing.md §6.2](docs/06-testing.md#62-regression-the-whole-qgc-test-suite).

Full results: [docs/06-testing.md](docs/06-testing.md).

---

## Where things live

| What | Where | Why |
|---|---|---|
| QGC source + builds (working copy) | WSL `~/qgc-dev/qgroundcontrol`: `build/` (Debug + tests), `build-release/` (Release + AppImage) | Linux filesystem: builds on `/mnt/d` are many times slower and suffer CRLF / permission problems |
| Qt 6.11.1 | WSL `~/Qt/6.11.1/gcc_64` | installed with `aqtinstall` (QGC's own method) |
| ArduPilot | WSL `~/qgc-dev/ardupilot` | SITL binary `build/sitl/bin/arducopter` |
| Python venv | WSL `~/qgc-dev/.venv` | aqtinstall, pymavlink, MAVProxy |
| Unmodified QGC for comparison | WSL `~/qgc-dev/qgc-baseline` (git worktree, detached at `8229b8956`, own build) | test comparison in [06 §6.2](docs/06-testing.md#62-regression-the-whole-qgc-test-suite). Remove with `git -C ~/qgc-dev/qgroundcontrol worktree remove --force ~/qgc-dev/qgc-baseline` |
| Docs, scripts, logs, patch | `D:\qgc` (= `/mnt/d/qgc` in WSL) | readable from Windows; this folder |

```
D:\qgc
├── HOW-TO-RUN.md            detailed guide: build, run QGC, SITL, connect, simulate faults
├── README.md                this file
├── readme/                  how QGC works, data-flow diagrams, line-by-line notes on code and scripts
├── docs/                    engineering record (01 … 06) and screenshots/
├── scripts/                 every command that was run, as re-runnable scripts; build-on-ubuntu.sh = one-command build
├── logs/                    output of each step (exit status at the end of each log)
├── patches/                 the change as one patch + list of changed files
└── src/                     only the 18 new/changed QGC files (same paths as in the repo)
```

---

## Documentation index

| # | Document | Covers |
|---|---|---|
| 1 | [WSL2 environment setup](docs/01-wsl-setup.md) | machine check, packages, Qt, WSL pitfalls hit and their fixes |
| 2 | [Getting the source (git)](docs/02-source-and-git.md) | version choice, clone, ArduPilot checkout, branch, changed files |
| 3 | [Building QGroundControl](docs/03-build.md) | build commands, timings, running QGC, lint/format checks |
| 4 | [Connecting to ArduPilot SITL](docs/04-sitl.md) | topology, start/stop, fault injection, tooling self-test, PX4 notes |
| 5 | [Flight Health Strip design](docs/05-design.md) | architecture, level rules, alert de-duplication, UI, settings |
| 6 | [Testing](docs/06-testing.md) | unit/integration tests, full regression run, SITL end-to-end run with screenshots |

**[HOW-TO-RUN.md](HOW-TO-RUN.md)** — copy to Ubuntu, build QGC (one script), open it, build and start ArduPilot SITL, connect, simulate faults, automatic test, troubleshooting.

Guides in [`readme/`](readme/README.md):

| Guide | Covers |
|---|---|
| [How QGC works](readme/02-how-qgc-works.md) | layers, start-up, MAVLink path, Vehicle, Fact system, QML/C++ binding, where the feature fits |
| [Data-flow diagrams](readme/03-data-flow-diagrams.md) | test bench wiring, packet path, 500 ms cycle, level rules, alert state machine, settings, build pipeline |
| [Feature code line by line](readme/04-feature-code-walkthrough.md) | all 18 new/changed QGC files |
| [Workspace file reference](readme/05-workspace-file-reference.md) | every file in this folder; every script line by line |

---

## Source changes and suggested commit message

Branch `feature/flight-health-strip` on top of `Stable_V5.1` (`8229b8956`). **Nothing has been
committed or pushed**; the change is in the working tree, and exported as
[`patches/0001-feat-FlyView-flight-health-strip.patch`](patches/0001-feat-FlyView-flight-health-strip.patch)
(18 files, +1207 / −2, list in [`patches/changed-files.txt`](patches/changed-files.txt)).
Regenerate with `bash scripts/09-export-patch.sh`.

Suggested commit message (Conventional Commits, as QGC uses):

```text
feat(FlyView): add flight health strip with de-duplicated health alerts

Add FlightHealthFactGroup, a per-vehicle FactGroup that derives OK/Warning/
Critical levels for battery, GPS and link from the existing battery, GPS and
VehicleLinkManager data, and exposes them to QML as vehicle.flightHealth.

- Battery: worst of remaining % and the autopilot charge state
- GPS: fix type and satellite count of the primary GPS
- Link: silence / 5 s sliding packet-loss window, Critical on comm lost
- Alerts are raised only when a metric gets worse than the last alerted
  level, with a 5 s recovery hold, so flapping values do not repeat alerts
- Thresholds and visibility are FlyViewSettings facts, shown in the
  Fly View settings page
- FlightHealthStrip and FlightHealthAlertBanner placed top-centre in the
  Fly View and reported through topEdgeCenterInset
- Unit and MockLink integration tests (FlightHealthFactGroupTest)
```

---

## Known issues and limitations

* Only ArduPilot SITL was used end to end. PX4 SITL was not run (see
  [docs/04-sitl.md §4.5](docs/04-sitl.md#45-px4-sitl)); the feature uses only autopilot-neutral
  MAVLink data (`BATTERY_STATUS`/`SYS_STATUS`, `GPS_RAW_INT`, heartbeats).
* QGC's stock "Vehicle Error" popup (critical autopilot messages such as "EKF3 lane switch") opens
  at the same top-centre spot and covers the strip until clicked. That popup is upstream behaviour
  and was not changed.
* The banner text is a snapshot from when the alert fired. For example, it says "10 % packet loss"
  while the strip shows the live "40 % loss".
* Only the primary GPS is evaluated; no audio announcements; thresholds are not cross-validated.
  See [docs/05-design.md §5.8](docs/05-design.md#58-limitations--possible-follow-ups).
* Four MockLink-driven UI tests are intermittent on this machine with and without the change
  ([§6.2](docs/06-testing.md#62-regression-the-whole-qgc-test-suite)).
