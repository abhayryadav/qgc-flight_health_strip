# How to run everything — from a fresh Ubuntu PC to the Flight Health Strip reacting to faults

This guide takes you, one step at a time, from an Ubuntu PC that has never seen this project to:

1. **our QGroundControl** (QGC with the Flight Health Strip) built from source and running,
2. **ArduPilot SITL** (a simulated drone) running and **connected** to QGC,
3. **faults simulated** — low battery, GPS loss, link loss — with the strip changing colour and
   alert banners appearing (and not repeating).

Every command can be copied as written. Lines starting with `#` are comments. After each step there
is a **Check** telling you how to see that it worked.

---

## Contents

- [0. Before you start](#0-before-you-start)
- [1. Put this folder on the Ubuntu PC](#1-put-this-folder-on-the-ubuntu-pc)
- [2. Build our QGroundControl (one command)](#2-build-our-qgroundcontrol-one-command)
- [3. Open QGroundControl for the first time](#3-open-qgroundcontrol-for-the-first-time)
- [4. Build ArduPilot SITL (once)](#4-build-ardupilot-sitl-once)
- [5. Run everything: three terminals](#5-run-everything-three-terminals)
- [6. Connect QGC to SITL](#6-connect-qgc-to-sitl)
- [7. Simulate faults and watch the strip](#7-simulate-faults-and-watch-the-strip)
- [8. Automatic test and unit tests (optional)](#8-automatic-test-and-unit-tests-optional)
- [9. Stop, run again later, clean up](#9-stop-run-again-later-clean-up)
- [10. Other ways (by hand, PX4, Windows/WSL)](#10-other-ways-by-hand-px4-windowswsl)
- [11. Troubleshooting](#11-troubleshooting)

---

## 0. Before you start

**What this folder contains.** Scripts, our change as a patch file, documentation. It does **not**
contain QGroundControl itself: the scripts download the official QGC source at the exact version
this work was tested on, apply our patch, and build it on your PC.

```
qgc/
├── HOW-TO-RUN.md     this guide
├── README.md         project overview
├── scripts/          everything you run (build-on-ubuntu.sh, 05/06 for SITL, fault_inject.py …)
├── patches/          0001-feat-FlyView-flight-health-strip.patch  = our change (18 files)
├── src/              the same 18 files, readable without git
├── readme/           how QGC works, data-flow diagrams, line-by-line code notes
├── docs/             engineering record: setup, build, SITL, design, tests (+ screenshots)
└── logs/             logs from the original runs, for reference
```

**What you need**

| Item | Requirement | How to check |
|---|---|---|
| Ubuntu | **22.04** or **24.04**, desktop edition | `lsb_release -ds` |
| CPU | x86_64 (Intel/AMD); more cores = faster build | `uname -m` → `x86_64`, `nproc` |
| RAM | 8 GB minimum, 16 GB+ recommended | `free -h` |
| Free disk | about **20 GB** in your home folder | `df -h ~` |
| Internet | yes, for the first build (about 2–3 GB of downloads) | — |
| Account | a normal user that can use `sudo` | `sudo -v` asks for your password |

**How long it takes (first time)**

| Part | Time |
|---|---|
| Build QGC (step 2) | 30–90 min (mostly downloads and compiling) |
| Build ArduPilot SITL (step 4) | 10–25 min |
| Every later session (steps 5–7) | 1 minute to start |

**Where things go on your PC**

| Path | What |
|---|---|
| `~/Downloads/qgc` | this folder |
| `~/qgc-dev/qgroundcontrol` | QGC source (git, branch `feature/flight-health-strip`) and its build in `build/` |
| `~/Qt/6.11.1` | Qt, the GUI library QGC is built with |
| `~/qgc-dev/.venv` | Python tools (CMake, aqtinstall, pymavlink, MAVProxy) — nothing installed system-wide by pip |
| `~/qgc-dev/ardupilot` | ArduPilot source and the SITL program |
| `~/qgc-dev/sitl-run` | SITL logs while it runs |
| `~/.config/QGroundControl` | QGC's own settings |

---

## 1. Put this folder on the Ubuntu PC

This guide assumes the folder is at **`~/Downloads/qgc`** (as on this PC). Copy the whole `qgc`
folder into your *Downloads* folder on Ubuntu. Any way works:

- **USB stick**: copy the `qgc` folder onto the stick, plug it into the Ubuntu PC, copy it to *Downloads*.
- **Network**: from the other computer, `scp -r qgc you@ubuntu-pc:~/Downloads/`
- **As a zip** (if you zipped it yourself): `cd ~/Downloads && sudo apt install -y unzip && unzip qgc.zip`,
  or right-click → *Extract Here*. Make sure the result is `~/Downloads/qgc` (not `~/Downloads/qgc/qgc`).

> **Folder somewhere else?** The scripts work from any location (they find the patch relative to
> themselves). Only the commands in this guide need the path changed: replace `~/Downloads/qgc`
> with your folder. The build output always goes to `~/qgc-dev`, wherever this folder is.

**Check**

```bash
ls ~/Downloads/qgc
# HOW-TO-RUN.md  README.md  docs  logs  patches  readme  scripts  src
ls ~/Downloads/qgc/patches
# 0001-feat-FlyView-flight-health-strip.patch  changed-files.txt
```

All commands in this guide start scripts with `bash script.sh`, so it does not matter whether the
copy kept the "executable" permission.

---

## 2. Build our QGroundControl (one command)

Open a terminal (**Ctrl+Alt+T**) and run:

```bash
bash ~/Downloads/qgc/scripts/build-on-ubuntu.sh
```

It asks for your password once (for `sudo apt`). Then leave it running. It prints a header for
each stage:

| Stage it prints | What happens | Takes |
|---|---|---|
| `>> [0/4] git and Python` | `apt install git python3 python3-venv python3-pip` | 1 min |
| `>> [1/4] fetch QGroundControl and apply the patch` | `git clone` of QGC branch `Stable_V5.1` into `~/qgc-dev/qgroundcontrol` (with submodules); new branch `feature/flight-health-strip` at commit **`8229b8956`** (the version this work was tested on); `git apply` of our patch. Prints `>> Applying …/0001-feat-FlyView-flight-health-strip.patch` | 2–10 min |
| `>> [2/4] system packages` | the apt packages QGC's own installer lists (compiler, CMake, Ninja, GStreamer, X11/OpenGL libraries …). On Ubuntu 22.04 also `gcc-12`. Names that do not exist on your release are skipped with a note | 3–15 min |
| `>> [3/4] Qt` | Python venv `~/qgc-dev/.venv` with `aqtinstall`, CMake ≥ 3.25 and `tomli`; downloads **Qt 6.11.1** into `~/Qt` (about 1 GB). Ends with `6.11.1` | 5–15 min |
| `>> [4/4] build` | `tools/configure.py` (CMake; downloads further libraries the first time), then compiles about 2,000–2,800 files. You see lines like `[1234/2149] Building CXX object …` | 10–45 min |

At the end:

```
>> Built binary: /home/you/qgc-dev/qgroundcontrol/build/Debug/QGroundControl
>> 04-build-qgc.sh done

>> Done. Start QGroundControl with:
   /home/you/qgc-dev/qgroundcontrol/build/Debug/QGroundControl
```

If it stops with an error, the last lines say which stage; see [Troubleshooting](#11-troubleshooting).
It is safe to run the same command again: finished stages are skipped.

**Check** that our change is really in the build:

```bash
cd ~/qgc-dev/qgroundcontrol
git branch --show-current          # feature/flight-health-strip
git log -1 --format='%h %s'        # 8229b8956 …  (the tested upstream commit)
git status --short | wc -l         # 18  (the changed/new files of our patch)
git status --short | grep FlightHealth
#  A src/FlyView/FlightHealthAlertBanner.qml
#  A src/FlyView/FlightHealthStrip.qml
#  … FlightHealthFactGroup.cc/.h, FlightHealthFact.json, the test …
ls -la build/Debug/QGroundControl  # the program exists
```

> **Ubuntu 22.04**: its own CMake 3.22 and GCC 11 are too old for QGC 5.1. The scripts handle it —
> CMake comes from the venv and the build uses `gcc-12` (you will see `>> Using g++-12`).

---

## 3. Open QGroundControl for the first time

```bash
~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl
```

Run it as your normal user — never with `sudo` (QGC refuses to run as root).

1. A **first-run dialog** asks for measurement units and vehicle type. Choose and close it.
2. QGC opens in the **Fly View** (a map), with no vehicle connected yet. The Flight
   Health Strip is **hidden** until a vehicle connects — that comes in step 6.
3. Look at the strip's settings: click the **Q** icon (top left) → **Application Settings** →
   **Fly View** → scroll to **Flight Health Strip**:

| Setting | Default | Meaning |
|---|---|---|
| Show Flight Health Strip | on | strip + alert banners on/off |
| Battery warning at or below | 30 % | cell turns orange |
| Battery critical at or below | 15 % | cell turns red |
| GPS warning below satellites | 8 | orange |
| GPS critical below satellites | 5 | red (also red when there is no 3D fix) |
| Link warning at packet loss | 10 % | orange (measured over the last 5 s) |
| Link warning after silence of | 2.0 s | orange; red = QGC's own "communication lost" (3.5 s without heartbeat) |

Close QGC for now (window **X**), or leave it open — order does not matter.

**Check**: the window opens, and the *Flight Health Strip* section exists in the Fly View settings.
(Plain upstream QGC does not have it.)

---

## 4. Build ArduPilot SITL (once)

SITL = "software in the loop": the real ArduPilot flight software compiled for your PC, flying a
simulated quadcopter. To QGC it looks exactly like a real drone.

```bash
# packages for SITL and for the automatic test (most are already there after step 2)
sudo apt install -y git build-essential python3-venv python3-dev libxml2-dev libxslt1-dev \
                    procps xvfb xdotool imagemagick

bash ~/Downloads/qgc/scripts/05-setup-ardupilot-sitl.sh
```

The script:

- installs `pymavlink`, `MAVProxy` and ArduPilot's build helpers into `~/qgc-dev/.venv`,
- clones ArduPilot tag **Copter-4.7.3** into `~/qgc-dev/ardupilot` (shallow, smaller download),
- builds the SITL program with ArduPilot's `waf` (`waf configure --board sitl`, `waf copter`).

**Check**: it ends by listing `build/sitl/bin/`, which must contain `arducopter`:

```bash
ls ~/qgc-dev/ardupilot/build/sitl/bin/arducopter
```

---

## 5. Run everything: three terminals

From now on (and every later session) you use three terminal windows:

```
┌─ Terminal 1: SITL ─────────┐ ┌─ Terminal 2: QGC ──────────┐ ┌─ Terminal 3: faults ───────┐
│ 06-run-sitl.sh start/stop  │ │ QGroundControl (+ its log) │ │ fault_inject.py commands   │
└────────────────────────────┘ └────────────────────────────┘ └────────────────────────────┘
```

**Terminal 1 — start the simulated drone:**

```bash
bash ~/Downloads/qgc/scripts/06-run-sitl.sh start
```

```
sitl: running (pid 12345)
proxy: running (pid 12340)
```

Two programs now run in the background (they keep running if you close the terminal):

```
arducopter (SITL) ──UDP──► sitl_link_proxy.py :14560 ──UDP──► QGroundControl :14550
arducopter (SITL) ◄──TCP :5762── fault_inject.py   (separate port for injecting faults)
```

- **SITL** starts on the ground, disarmed, at ArduPilot's test field near Canberra, Australia.
- **`sitl_link_proxy.py`** relays packets between SITL and QGC. It can drop a chosen percentage of
  them, which is how a bad radio link is simulated.
- Status any time: `bash ~/Downloads/qgc/scripts/06-run-sitl.sh status`. Logs: `~/qgc-dev/sitl-run/sitl.log`,
  `~/qgc-dev/sitl-run/proxy.log`.

**Terminal 2 — start QGC**, with the feature's log switched on so each alert is also printed:

```bash
~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl --logging:Vehicle.FlightHealth
```

**Terminal 3 — prepare the fault tool:**

```bash
source ~/qgc-dev/.venv/bin/activate     # the prompt now starts with (.venv)
cd ~/Downloads/qgc/scripts
python3 fault_inject.py status
```

```
12:00:01  connected to SITL sysid=1 via tcp:127.0.0.1:5762
12:00:02  battery=100%  gps: fix_type=6 satellites=10  link drop=0%
```

(`fix_type=6` is the simulated GPS's perfect "RTK fixed"; anything ≥ 3 counts as a good 3D fix.)

---

## 6. Connect QGC to SITL

**There is nothing to click.** QGC listens on UDP port **14550** by default ("auto-connect"), and
the proxy sends SITL's data there. Within about 5–15 seconds of both running:

1. the toolbar shows the vehicle: flight mode **Stabilize**, status *Not Ready* / *Ready To Fly*,
2. the drone appears on the map near Canberra,
3. the **Flight Health Strip** appears at the top centre of the map:

```
 ┌─────────────────────────────────────────────────────────────┐
 │ 🔋 Battery 100%       🛰 GPS 10 sats       📶 Link 0% loss    │
 │    OK                    OK                   OK             │
 └─────────────────────────────────────────────────────────────┘
      green                  green                 green
```

During the first ~10 seconds some cells may show `--` / *Unknown* (grey) while data arrives, and no
alerts are raised yet (a deliberate start-up grace period).

**Check**: all three cells green and "OK". Terminal 2 shows QGC's log scrolling.

**If it does not connect**

- `bash ~/Downloads/qgc/scripts/06-run-sitl.sh status` must show both *running*.
- Only one program can use UDP 14550: close any other QGC or MAVProxy.
- Connect by hand: **Q → Application Settings → Comm Links → Add**, Type **UDP**, Port **14550**,
  **OK**, select the new link, **Connect**.

---

## 7. Simulate faults and watch the strip

Run these in **Terminal 3**, one at a time, and look at QGC after each. Wait about 10 seconds
between commands.

### 7.1 Battery

| # | Command | What you see in QGC |
|---|---|---|
| 1 | `python3 fault_inject.py reset` | everything green (battery 100 %, GPS 10 sats, link 0 %) |
| 2 | `python3 fault_inject.py battery 25` | Battery cell **orange, "Warning", 25%**; an **orange banner** below the strip: `WARNING  Battery low: 25% remaining  ✕` |
| 3 | `python3 fault_inject.py battery 25` | **nothing new** — same level, so no duplicate banner |
| 4 | `python3 fault_inject.py battery 10` | Battery **red, "Critical", 10%**; **red banner** `CRITICAL  Battery critical: 10% remaining` (it got worse, so it alerts again) |
| 5 | `python3 fault_inject.py battery 100` | Battery green again; the banner disappears |

How it works: `battery 25` sends ArduPilot's `MAV_CMD_BATTERY_RESET` through TCP 5762, so SITL
reports 25 % remaining in its `BATTERY_STATUS` messages, as a real drone would.

### 7.2 GPS

| # | Command | What you see in QGC |
|---|---|---|
| 6 | `python3 fault_inject.py gps-sats 6` | GPS **orange, 6 sats**; banner `GPS degraded: 6 satellites` |
| 7 | `python3 fault_inject.py gps-off` | GPS **red**; banner `GPS lost: no 3D fix (N satellites)`. ArduPilot also sends its own critical messages (e.g. *EKF3 lane switch*): QGC shows them in a red "Vehicle Error" pop-up that can cover the strip — **click an empty part of the toolbar** to close it |
| 8 | `python3 fault_inject.py gps-on` | GPS back to **orange** (still 6 sats). **No banner**: getting better never alerts |
| 9 | `python3 fault_inject.py gps-sats 10` | GPS green |

How it works: these change SITL's simulation parameters `SIM_GPS1_NUMSATS` and `SIM_GPS1_ENABLE`.

### 7.3 Telemetry link

| # | Command | What you see in QGC |
|---|---|---|
| 10 | `python3 fault_inject.py link-drop 40` | Link **orange, "N% loss"**; banner `Telemetry link degraded: N% packet loss` (N is the loss measured when the alert fired, e.g. 10–14 %; the strip keeps showing the live value, around 40 %) |
| 11 | `python3 fault_inject.py link-cut` | after about 3.5 s: Link **red, "Lost"**; banner `Telemetry link lost`. QGC's own "communication lost" indication appears too |
| 12 | `python3 fault_inject.py link-restore` | data flows again; Link green after a few seconds |

How it works: link commands only write a number into `/tmp/qgc_link_drop`; the proxy reads it and
drops that percentage of packets. (Battery/GPS commands use the separate TCP 5762 port, so they
keep working while the link is cut.)

### 7.4 Things worth trying

- **Dismiss**: during a red banner click **✕**. It goes away and does not come back for the same
  problem — only if it gets worse.
- **Warning banners time out**: orange banners close by themselves after 10 s (the cell stays orange).
  Red ones stay until the problem clears or you dismiss them.
- **No flapping**: after `battery 25` has alerted, run
  `python3 fault_inject.py battery 35; python3 fault_inject.py battery 25` (back within 5 s) → no
  second banner. The level must stay better for 5 s before a new drop counts as a new incident.
- **Change a threshold**: Settings → Fly View → *Battery warning at or below* = 50, then
  `battery 45` → orange. The change applies immediately.
- **Everything at once**: `python3 fault_inject.py scenario` runs a full sequence by itself
  (12 s per step).
- **Alerts in the log**: Terminal 2 prints a line per alert, e.g.
  `alert metric: 0 level: FlightHealthFactGroup::Warning message: "Battery low: 25% remaining"`.

Put everything back with `python3 fault_inject.py reset`.

---

## 8. Automatic test and unit tests (optional)

**End-to-end test**: does steps 5–7 by itself on an invisible screen and saves a screenshot after
each step. First close your own QGC and stop SITL (it starts its own):

```bash
bash ~/Downloads/qgc/scripts/06-run-sitl.sh stop
bash ~/Downloads/qgc/scripts/07-e2e-health-test.sh              # about 3 minutes
VISIBLE=1 bash ~/Downloads/qgc/scripts/07-e2e-health-test.sh    # same, but visible on your desktop
```

Results:

- `~/Downloads/qgc/logs/e2e-alerts.txt` — the alerts QGC raised. A correct run has exactly **6 lines**:
  battery warning, battery critical, GPS warning, GPS critical, link warning, link critical
  (none for the repeat, the improvement or the recoveries);
- `~/Downloads/qgc/docs/screenshots/00-connected.png … 12-final.png` — one picture per step
  (`bash ~/Downloads/qgc/scripts/tests/make-contact-sheet.sh` puts them on one image);
- `~/Downloads/qgc/logs/e2e-qgc.log` — QGC's full log.

**Unit/integration tests** of the feature (27 test results):

```bash
bash ~/Downloads/qgc/scripts/08-run-tests.sh
# …  Totals: 27 passed, 0 failed, 0 skipped …
# …  100% tests passed, 0 tests failed out of 1
```

---

## 9. Stop, run again later, clean up

**Stop**

```bash
bash ~/Downloads/qgc/scripts/06-run-sitl.sh stop      # Terminal 1: stops SITL and the proxy
# QGC: close its window (or Ctrl+C in Terminal 2)
```

**Next time** you only need step 5 (start SITL, start QGC, activate the venv) — no building.

**Rebuild after changing the code** in `~/qgc-dev/qgroundcontrol`: `bash ~/Downloads/qgc/scripts/04-build-qgc.sh`
(only changed files are recompiled).

**Remove everything**

```bash
rm -rf ~/qgc-dev ~/Qt          # QGC source/build, ArduPilot, venv, Qt
rm -rf ~/.config/QGroundControl # QGC settings (optional)
rm -rf ~/Downloads/qgc                    # this folder
```

(apt packages installed in step 2 stay; they are ordinary Ubuntu packages.)

---

## 10. Other ways (by hand, PX4, Windows/WSL)

### Run the build steps one by one

```bash
cd ~/Downloads/qgc
sudo apt install -y git python3 python3-venv python3-pip
bash scripts/01-clone-qgc.sh                  # fetch QGC, branch at 8229b8956, apply our patch
sudo bash scripts/02-install-system-deps.sh   # apt packages as QGC's own installer lists them
bash scripts/03-install-qt.sh                 # Qt 6.11.1 into ~/Qt, CMake >= 3.25 into the venv
bash scripts/04-build-qgc.sh                  # Debug build with tests -> ~/qgc-dev/qgroundcontrol/build
```

Build options: `JOBS=4 bash scripts/04-build-qgc.sh` (fewer parallel jobs, less RAM);
`BUILD_TYPE=Release BUILD_DIR=~/qgc-dev/qgroundcontrol/build-release bash scripts/04-build-qgc.sh`
(optimised program, kept separate from the Debug build).

### Apply the patch by hand (any QGC clone)

```bash
git clone --branch Stable_V5.1 https://github.com/mavlink/qgroundcontrol.git
cd qgroundcontrol
git checkout -b feature/flight-health-strip 8229b8956
git submodule update --init --recursive
git apply ~/Downloads/qgc/patches/0001-feat-FlyView-flight-health-strip.patch
```

### PX4 SITL instead of ArduPilot (not tested in this project)

The strip only reads standard MAVLink telemetry (`BATTERY_STATUS`, `GPS_RAW_INT`, heartbeats), so
it should work with PX4 too. PX4's simulator also sends to UDP 14550:

```bash
git clone --recursive https://github.com/PX4/PX4-Autopilot.git && cd PX4-Autopilot
bash ./Tools/setup/ubuntu.sh
make px4_sitl gz_x500                    # QGC connects by itself
```

PX4 has its own fault injection (`param set SYS_FAILURE_EN 1`, then e.g. `failure gps off` in the
PX4 shell). `fault_inject.py` and the link proxy are written for ArduPilot only.

### Windows with WSL2 (how this project was developed)

Everything above works inside WSL2 Ubuntu; QGC's window appears on the Windows desktop through
WSLg. See [docs/01-wsl-setup.md](docs/01-wsl-setup.md).

---

## 11. Troubleshooting

**Build (step 2)**

| Symptom | Fix |
|---|---|
| `$'\r': command not found` when running a script | The files got Windows line endings while copying. Fix: `sed -i 's/\r$//' ~/Downloads/qgc/scripts/*.sh ~/Downloads/qgc/scripts/*.py ~/Downloads/qgc/scripts/tests/*` |
| `01-clone-qgc.sh`: `error: patch failed` / `does not apply` | `~/qgc-dev/qgroundcontrol` already existed with other changes. Start clean: `rm -rf ~/qgc-dev/qgroundcontrol`, run step 2 again |
| `QGC source not found … run scripts/01-clone-qgc.sh first` | Step 1/4 of the build failed or was skipped; run `bash ~/Downloads/qgc/scripts/01-clone-qgc.sh` and look at its error (usually network) |
| `CMake 3.25 or higher is required` | Run `bash ~/Downloads/qgc/scripts/03-install-qt.sh` again (puts a new CMake in the venv), then `bash ~/Downloads/qgc/scripts/04-build-qgc.sh` |
| `needs Python 3.11+ (stdlib tomllib) or the 'tomli' package` | `source ~/qgc-dev/.venv/bin/activate && pip install tomli`, then `rm -rf ~/qgc-dev/qgroundcontrol/build ~/qgc-dev/qgroundcontrol/.venv` and build again |
| Compile errors on Ubuntu 22.04 | Probably GCC 11 was used (the log should say `>> Using g++-12`). `sudo apt install g++-12`, `rm -rf ~/qgc-dev/qgroundcontrol/build`, build again |
| `c++: fatal error: Killed signal`, or the PC freezes while compiling | Out of memory: `JOBS=4 bash ~/Downloads/qgc/scripts/04-build-qgc.sh` (or `JOBS=2`) |
| Download errors (`Could not resolve host`, timeouts) | Network problem; run the same command again — finished parts are skipped |

**Running QGC (steps 3, 5)**

| Symptom | Fix |
|---|---|
| `You are running QGroundControl as root` | Start it without `sudo` |
| `Positioning error: …AccessError` / `Geolocation disabled for UID 1000` in QGC's output | Harmless: QGC cannot use the PC's own location service. The vehicle's position comes from MAVLink, not from this |
| Black window / crash in a virtual machine | No 3D acceleration: `LIBGL_ALWAYS_SOFTWARE=1 ~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl` |
| Window problems on Wayland | Put `QT_QPA_PLATFORM=xcb` in front of the command |
| The strip is not visible | No vehicle connected yet, or switched off in Settings → Fly View |

**SITL and faults (steps 4–7)**

| Symptom | Fix |
|---|---|
| QGC never connects | `06-run-sitl.sh status` must show both running; close other QGC/MAVProxy (port 14550); read `~/qgc-dev/sitl-run/sitl.log`; or connect by hand (step 6) |
| `sitl: not running` right after start | Look at `~/qgc-dev/sitl-run/sitl.log`; is `~/qgc-dev/ardupilot/build/sitl/bin/arducopter` there? (step 4) |
| `fault_inject.py`: `No module named pymavlink` | Terminal 3 needs `source ~/qgc-dev/.venv/bin/activate` |
| `fault_inject.py` waits ~30 s then fails | SITL is not running (it listens on TCP 5762): `06-run-sitl.sh start` |
| `fault_inject.py`: `ConnectionRefusedError: [Errno 111] Connection refused` | Same cause: SITL is not running. Start it with `bash ~/Downloads/qgc/scripts/06-run-sitl.sh start` and check with `… status` |
| `bash: /home/…/qgc/scripts/06-run-sitl.sh: No such file or directory` | The command uses a different folder than where this folder really is. Here it is `~/Downloads/qgc`; see [step 1](#1-put-this-folder-on-the-ubuntu-pc) |
| A red pop-up covers the strip | QGC's own "Vehicle Error" message; click an empty part of the toolbar |
| Banner says 10 % loss, strip says 40 % | Expected: the banner keeps the value from the moment it fired; the strip is live |
| Link turns red only after ~3.5 s | By design: red uses QGC's own communication-lost detection |
| `07-e2e-health-test.sh`: `No QGroundControl binary found` | Build first (step 2), or `QGC_BIN=/path/to/QGroundControl bash …` |

---

**More reading**: how QGC works inside and where the feature fits —
[readme/02-how-qgc-works.md](readme/02-how-qgc-works.md); data-flow diagrams —
[readme/03-data-flow-diagrams.md](readme/03-data-flow-diagrams.md); the code line by line —
[readme/04-feature-code-walkthrough.md](readme/04-feature-code-walkthrough.md); every file and
script — [readme/05-workspace-file-reference.md](readme/05-workspace-file-reference.md); test
results — [docs/06-testing.md](docs/06-testing.md).
