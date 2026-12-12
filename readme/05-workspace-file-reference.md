# Workspace file reference: every file, and every line of every script

What each file in the workspace (`D:\qgc` on Windows, `~/qgc` on the Ubuntu PC) is for.
QGroundControl itself is not in this folder: the scripts clone it into `~/qgc-dev/qgroundcontrol` and
apply the patch (see [../HOW-TO-RUN.md](../HOW-TO-RUN.md)).
Scripts and tools written for this project are explained line by line (or by small groups of
lines that form one step). The QGC feature code is explained in
[04-feature-code-walkthrough.md](04-feature-code-walkthrough.md).

```
qgc/
├── HOW-TO-RUN.md             detailed guide: build, run QGC, SITL, connect, simulate faults
├── README.md                 project overview
├── readme/                   this folder: how QGC works, diagrams, line-by-line notes
├── docs/                     detailed engineering record (setup, build, SITL, design, tests)
├── scripts/                  every command used, as numbered scripts
├── patches/                  the change as one git patch
├── src/                      copies of the 18 new/changed QGC files (quick review without the full tree)
└── logs/                     output of every script run that the docs quote
```

Contents: [top-level files](#top-level-files) · [readme/](#readme) · [docs/](#docs) ·
[scripts/](#scripts) · [patches/](#patches) · [src/](#src) · [logs/](#logs)

---

## Top-level files

| File | Purpose |
|---|---|
| `HOW-TO-RUN.md` | **the run guide**: copy to Ubuntu, build QGC, open it, build/start SITL, connect, simulate faults, automatic test, stop, troubleshooting |
| `README.md` | Overview: what was built, short run summary, test results, where everything is, known issues |

## readme/

| File | Purpose |
|---|---|
| `README.md` | index of this folder |
| `02-how-qgc-works.md` | QGC architecture: links, MAVLink, Vehicle, Fact system, QML, where the feature fits |
| `03-data-flow-diagrams.md` | text "wire diagrams" of the test bench, message path, evaluation cycle, alert state machine, settings, build pipeline |
| `04-feature-code-walkthrough.md` | the 18 QGC files of the change, line by line |
| `05-workspace-file-reference.md` | this file |

## docs/

| File | Purpose |
|---|---|
| `01-wsl-setup.md` | how WSL2/Ubuntu 24.04 was prepared on Windows, and why the build lives in the Linux file system |
| `02-source-and-git.md` | cloning QGC, branch, base commit, how the change is kept (uncommitted + patch), suggested commit message |
| `03-build.md` | dependencies, Qt install, configure/build commands, timings, problems met |
| `04-sitl.md` | ArduPilot SITL build, the link proxy, fault injection commands |
| `05-design.md` | design of the feature: why a FactGroup, thresholds, de-duplication rules, limitations |
| `06-testing.md` | unit/integration tests, full-suite results and baseline comparison, end-to-end SITL runs |
| `screenshots/00-connected.png … 12-final.png` | one screenshot per step of the latest end-to-end run (1600×900) |
| `screenshots/08b-gps-ok.png` | the extra GPS-recovered step (10 satellites) |
| `screenshots/contact-sheet.png` | all steps on one image (made by `scripts/tests/make-contact-sheet.sh`) |
| `screenshots/strip-closeup.png` | strip + banner crops of four steps |
| `screenshots/run1-before-fixes/` | the first run's screenshots, kept to show the problems fixed afterwards (documented in docs/06) |

## scripts/

Numbered in the order they were used. Each is safe to run again (it skips work already done).
Paths are found relative to the script, so the workspace can live anywhere (`D:\qgc`, `~/qgc`, …).
Common building blocks used in many scripts:

* `set -euo pipefail` — stop at the first error (`-e`), treat unset variables as errors (`-u`), a
  pipe fails if any part fails (`pipefail`). Scripts that must continue after a failing test use
  `set -uo pipefail` (no `-e`).
* `VAR="${VAR:-default}"` — use the environment variable if set, otherwise the default. This is
  how every path can be overridden.
* `"$(cd "$(dirname "$0")/.." && pwd)"` — absolute path of the workspace (the folder above `scripts/`).

### `build-on-ubuntu.sh` — one command: fetch, patch, build

| Lines | What it does |
|---|---|
| 2–13 | comments: usage, which scripts it runs, download size and time |
| 14 | stop at the first error |
| 15 | `S` = the scripts folder |
| 17–19 | `apt install git python3 python3-venv python3-pip` — what 01 and 03 need before anything else |
| 21–22 | `01-clone-qgc.sh`: clone QGC, branch at the tested commit, apply the patch |
| 24–25 | `02-install-system-deps.sh` with `sudo` |
| 27–28 | `03-install-qt.sh` |
| 30–31 | `04-build-qgc.sh` |
| 33–37 | find the built program and print how to start it, and where the guide continues |

### `00-check-env.sh` — environment snapshot

| Lines | What it does |
|---|---|
| 4 | `set -u` only — print everything even if a command fails |
| 5–8 | OS name, user, CPU count and RAM, free disk in `$HOME` |
| 9 | can we use sudo without a password? (`sudo -n true`) |
| 10 | WSLg display variables and `/mnt/wslg` (GUI support under WSL) |
| 11–14 | is each build tool installed, and where |
| 15 | any Qt 6 already under `~/Qt` |

### `01-clone-qgc.sh` — get the QGC source

| Lines | What it does |
|---|---|
| 5–7 | why the build lives in `~/qgc-dev` (Linux file system) and not on `/mnt/d` (slow 9P bridge, CRLF risks) |
| 12–14 | upstream branch `Stable_V5.1`, feature branch name, work folder (all overridable) |
| 15 | source folder `~/qgc-dev/qgroundcontrol` |
| 16–18 | `BASE_COMMIT` = the exact upstream commit the feature was developed and tested on |
| 19–21 | the workspace's patch file |
| 23–32 | clone with submodules if not there yet; otherwise fetch and update submodules |
| 35 | `core.autocrlf false`: keep Unix line endings even if git has Windows settings |
| 36–46 | feature branch missing → create it **at the base commit**, update submodules, apply the patch, `git add -N .` (new files become visible to `git diff`; nothing is committed). Branch exists → just switch to it |
| 48–51 | print base commit, current branch, submodule status |

### `02-install-system-deps.sh` — apt packages (root)

| Lines | What it does |
|---|---|
| 14–16 | must run as root |
| 18–22 | the normal user who will build (the `sudo` caller, else `a`), their home, the QGC source; stop with a hint if 01 has not cloned it yet |
| 23 | no interactive apt questions |
| 25–28 | base tools and the Ubuntu *universe* repository |
| 31–32 | ask **QGC's own installer** for its package list (`--print-packages`), so it matches upstream exactly |
| 34–44 | extra packages for this project: Python venv/dev (SITL tools), ImageMagick + x11-apps (screenshots), xdotool (window control in tests), libxml2/libxslt (lxml), procps/psmisc/net-tools; on Ubuntu 22.04 also `gcc-12`/`g++-12` (22.04's GCC 11 cannot compile QGC 5.1) |
| 46–53 | install both lists, skipping names this Ubuntu release does not have (the list covers several releases) |
| 55–56 | add the user to `dialout` (serial ports) |
| 57–58 | remove ModemManager (it grabs serial autopilots; QGC docs recommend this) |
| 60–62 | print compiler, CMake, Ninja versions |

### `03-install-qt.sh` — Qt 6

| Lines | What it does |
|---|---|
| 11–13 | source folder, Python venv, Qt install root (`~/Qt`) |
| 15–18 | read the **Qt version and module list from QGC's `.github/build-config.json`** (via QGC's `read_config.py`) — the same values upstream CI uses |
| 20–26 | create the venv if needed (Ubuntu 24.04 forbids `pip install` into system Python, PEP 668); install `aqtinstall`, **CMake ≥ 3.25** (Ubuntu 22.04 has 3.22; 04 uses this one through the venv) and **tomli** (QGC's Python helper reads a `.toml` file; Python 3.10 on 22.04 has no built-in reader) |
| 28–34 | if that Qt is not installed yet, download it with `aqt install-qt linux desktop <ver> linux_gcc_64 --modules …` |
| 36 | print the installed Qt version as a check |

### `04-build-qgc.sh` — configure + build

| Lines | What it does |
|---|---|
| 5–7 | options: `BUILD_TYPE` (Debug default, includes tests), `JOBS`, `RECONFIGURE=1` |
| 12–17 | source, Qt path, build type, build folder (`build/`), job count (all cores), venv |
| 20 | use the venv if it exists (Python code generators, CMake ≥ 3.25) |
| 23–27 | if the default GCC is older than 12 (Ubuntu 22.04) and `g++-12` is installed, build with `gcc-12`/`g++-12` |
| 29–32 | configure only the first time (or when asked): `tools/configure.py -B build -t Debug --testing --qt-root …` |
| 35 | build with all cores, timed |
| 37–38 | find and print the built `QGroundControl` binary |

### `05-setup-ardupilot-sitl.sh` — ArduPilot SITL

| Lines | What it does |
|---|---|
| 5–7 | why ArduPilot's own `install-prereqs-ubuntu.sh` is not used (sudo, edits `~/.bashrc`, installs far more) |
| 12–15 | ArduPilot tag `Copter-4.7.3`, work folder, ArduPilot folder, venv |
| 17–22 | create/activate the venv; install `empy 3.3.4` (ArduPilot's code generator needs 3.x), `pymavlink`, `MAVProxy`, `dronecan`, `lxml` … |
| 24–28 | shallow clone of that tag with shallow submodules (much smaller download) |
| 29–31 | Unix line endings; make sure all submodules are present |
| 33–35 | `waf configure --board sitl` then `waf copter` with all cores |
| 37 | list the result (`arducopter`) |

### `06-run-sitl.sh` — start/stop SITL + proxy

| Lines | What it does |
|---|---|
| 5–6 | wiring in one picture: SITL SERIAL0 → proxy :14560 → QGC :14550; SERIAL1 tcp:5762 for `fault_inject.py` |
| 11–15 | ArduPilot folder, venv, run folder (`~/qgc-dev/sitl-run`), scripts folder, home location (ArduPilot's CMAC test field in Canberra: lat, lon, altitude, heading) |
| 17–21 | `start`: if a SITL pid file exists and that process lives, do nothing |
| 23 | activate the venv |
| 25–27 | start the proxy in the background, input from `/dev/null` (a background job that reads the terminal gets stopped), save its pid |
| 29 | SITL writes `eeprom.bin` and logs to the current folder → use the run folder |
| 30–40 | start SITL **inside a wrapper shell**: ArduPilot SITL exits when its parent process dies, so the wrapper stays as the parent; the trailing `echo` stops bash from `exec`-ing SITL (which would remove the wrapper). Options: `--model +` (quad, plus frame), `--speedup 1` (real time), `-I0` (instance 0), `--home …`, default copter parameters, SERIAL0 as UDP client to the proxy, SERIAL1 as TCP server 5762 |
| 41–42 | wait 3 s, show status |
| 45–53 | `stop`: kill SITL wrapper and proxy by pid file, remove pid files |
| 55–64 | `status`: running/not running for each, last 3 SITL log lines |
| 66–71 | command dispatch: `start`, `stop`, `status`, otherwise usage |

### `sitl_link_proxy.py` — UDP relay with packet loss

| Lines | What it does |
|---|---|
| 2–15 | docstring: wiring, control file meaning (0 healthy, 30 degraded, 100 cut), why a proxy (vehicle keeps flying, only the radio link suffers — like reality) |
| 17–24 | imports: argument parsing, OS, random, `selectors` (wait on two sockets at once), sockets, time |
| 26 | control file `/tmp/qgc_link_drop` |
| 29–36 | `DropControl`: remembers path, current %, next time to check, last file modification time |
| 38–55 | `current()`: at most every 200 ms check the file's modification time; if changed, read the number, clamp to 0–100, print the change. Any read error → 0 % (fail open: a broken control file never cuts the link by accident) |
| 58–64 | command-line options: SITL port 14560, QGC host/port 127.0.0.1:14550, control file |
| 66–67 | start with 0 % drop |
| 69–70 | socket that SITL sends to (bound to 14560) |
| 71–73 | socket that talks to QGC (any free local port), QGC's address |
| 74 | SITL's address is learned from its first packet |
| 76–81 | selector over both sockets; per-10-s counters |
| 83 | print the wiring once |
| 84–86 | loop: wait up to 1 s for a packet on either socket |
| 87–89 | packet from SITL → remember SITL's address, forward to QGC |
| 90–93 | packet from QGC → forward to SITL (ignored until SITL has been heard) |
| 95–97 | drop it with probability = current % (same in both directions) |
| 98–99 | otherwise forward |
| 101–106 | every 10 s print forwarded/dropped counts (the proxy log in docs/06 comes from this) |

### `fault_inject.py` — inject faults into SITL

| Lines | What it does |
|---|---|
| 2–20 | docstring: every command and the health effect it should cause |
| 28 | `pymavlink` (from the venv) |
| 30–31 | SITL's SERIAL1 address `tcp:127.0.0.1:5762`; proxy control file |
| 34–35 | `log()` with a time stamp |
| 38–46 | `Sitl` connection: system id 250 (does not clash with QGC's 255), auto-reconnect, wait for a heartbeat (30 s), ask SITL to stream all telemetry at 4 Hz on this port (ArduPilot only streams after a request) |
| 48–58 | `set_param`: send `PARAM_SET`, wait for the `PARAM_VALUE` echo of the same name and value; retry up to 5 times; fail loudly otherwise |
| 60–67 | `command`: send `COMMAND_LONG` (pad to 7 params), wait for the matching `COMMAND_ACK`, require `MAV_RESULT_ACCEPTED` |
| 69–74 | `status`: read one `BATTERY_STATUS` and one `GPS_RAW_INT`, print with the proxy drop % |
| 77–82 | `read_drop`: current drop % from the control file (or "proxy not running") |
| 85–88 | `set_drop`: write the drop % |
| 91–93 | `battery`: `MAV_CMD_BATTERY_RESET` with battery mask 1 (first battery) and the new percentage — SITL's battery model continues from there |
| 96–100 | `reset`: link 0 %, GPS on, 10 satellites, battery 100 % |
| 103–124 | `scenario`: the 11-step sequence with `hold` seconds per step, prints status after each step unless the link is cut |
| 127–133 | command-line: command, optional value, `--url`, `--hold` |
| 135–144 | link commands only write the file — no MAVLink connection needed, so they work even with the link cut |
| 146–163 | connect and run the command; `gps-sats` = `SIM_GPS1_NUMSATS`, `gps-off/on` = `SIM_GPS1_ENABLE`; unknown → help, exit 2 |

### `07-e2e-health-test.sh` — automatic end-to-end test

| Lines | What it does |
|---|---|
| 4–6 | everything in one session (WSL stops background processes when the launching `wsl.exe` exits) |
| 8–11 | usage, including `VISIBLE=1` and `QGC_BIN=…` (test another QGC build) |
| 12 | `set -uo pipefail` (no `-e`: one failing screenshot must not stop the run) |
| 14–22 | source folder, venv, scripts folder, workspace, output folders (`docs/screenshots`, `logs`), `HOLD` seconds per step, the QGC to test (`QGC_BIN`, else the binary in the source build); stop with a hint if none |
| 24–26 | create output folders, activate venv (pymavlink for `fault_inject.py`) |
| 28 | `log()` with time stamps |
| 30–36 | headless (default): start a virtual X screen `Xvfb :99` 1600×900; `VISIBLE=1`: use the real desktop |
| 38 | software OpenGL and the X11 backend (no GPU needed) |
| 40–46 | `cleanup` on exit: kill QGC (and its child processes), stop SITL, stop Xvfb |
| 48–51 | `descendants`: a process and all its children (the AppImage starts QGC as a child) |
| 53–61 | `qgc_window`: the visible window of QGC's process tree (`xdotool search --onlyvisible --pid`) |
| 62–78 | `dismiss_qgc_popup`: QGC's own red "Vehicle Error" pop-up can cover the strip; three clicks on an empty part of the toolbar close it (its close policy is "press outside"), then park the mouse at the bottom |
| 80–83 | `shot`: close pop-ups, then screenshot the whole virtual screen with ImageMagick `import` |
| 85 | `alert_count`: number of `alert metric` lines in QGC's log so far |
| 87–106 | `step`: run one `fault_inject.py` command; wait up to `HOLD` s for a **new** alert line; if one came, wait 1 s more (banner fully faded in) and screenshot; if none came, the full wait is itself evidence that nothing fired (duplicate/recovery steps) |
| 108 | print which QGC is tested |
| 110–120 | first-run prompt: if QGC has no settings file yet, create one marking the units/vehicle prompt as shown (otherwise a dialog covers every screenshot). Existing settings are never touched |
| 122 | start SITL + proxy |
| 124–128 | start QGC with the feature's debug log category; output to `logs/e2e-qgc.log`. (No `--log-output`: it would print every line twice.) |
| 130–134 | after 10 s, make QGC's window fill the virtual screen (Xvfb has no window manager) |
| 135–136 | wait for connection + parameter download (`CONNECT_WAIT`, default 45 s), screenshot `00-connected` |
| 138–149 | the 12 fault steps (see [03-data-flow-diagrams.md](03-data-flow-diagrams.md#9-fault--evidence-map)) |
| 150 | final screenshot after 5 s |
| 152–154 | print all alerts and save them to `logs/e2e-alerts.txt` |

### `08-run-tests.sh` — unit/integration tests

| Lines | What it does |
|---|---|
| 4–10 | usage: no args = the feature's tests; `full` = all Unit+Integration except Flaky/Network; anything else = ctest arguments |
| 12–14 | build folder, parallel jobs (8), go there |
| 15–20 | default `-R FlightHealth`; `full` → `-L 'Unit\|Integration' -LE 'Flaky\|Network' -j 8` (the `\|` is why `full` exists: PowerShell eats a bare `\|`) |
| 21–22 | print and run `ctest --output-on-failure --timeout 300 …` |

### `09-export-patch.sh` — patch + copies

Exports `git diff` of the feature (new files included via `git add -N`) to
`patches/0001-feat-FlyView-flight-health-strip.patch`, writes `patches/changed-files.txt`
(status + diffstat) and copies the 18 files to `src/`. `OUT` = the workspace.

### `10-baseline-compare.sh` — same tests on unmodified QGC

| Lines | What it does |
|---|---|
| 13–16 | repository, base ref (`HEAD` = the commit under the uncommitted feature), worktree folder, scripts |
| 18–20 | `git worktree add --detach` — a second checkout of the base commit sharing the same `.git`, so the feature tree is untouched |
| 21 | print base commit and that it has no local changes |
| 23 | build it with `04-build-qgc.sh` (`SRC` pointed at the worktree) |
| 25–27 | default: the 7 tests that failed in the full feature run, serially |
| 28 | run them with `08-run-tests.sh` in the baseline build |

### `run-logged.sh` / `run-detached.sh` — logging helpers

`run-logged.sh <name> <command…>`: runs the command, writes everything plus start/end time and
exit status to `logs/<name>.log`, prints the last 15 lines, exits with the command's status.
`run-detached.sh` starts the same in a new session (`setsid nohup`) so it survives the terminal
closing, and writes `logs/<name>.done` with the exit status when finished.

### `scripts/tests/`

| File | What it does |
|---|---|
| `check-doc-links.py` | every relative link in `README.md`, `HOW-TO-RUN.md`, `docs/*.md`, `readme/*.md` must point to an existing file, and every `#anchor` to a real heading (GitHub's rules) |
| `flaky-ui-compare.sh` | runs 4 UI tests N times on the feature and baseline builds, interleaved, and counts failures — evidence that their intermittent failures are not caused by the feature |
| `make-contact-sheet.sh` | `montage` all step screenshots into `contact-sheet.png`; crop the strip area of 4 steps into `strip-closeup.png` |
| `sitl-tooling-selftest.sh` | starts SITL without QGC, applies every fault and reads it back from SITL's telemetry — checks the test tools themselves |

## patches/

| File | Purpose |
|---|---|
| `0001-feat-FlyView-flight-health-strip.patch` | the whole change as a `git diff` against upstream `8229b8956`. Apply to a clean checkout of that commit with `git apply` |
| `changed-files.txt` | `git status` and diffstat: 18 files, +1207 / −2 |

## src/

Copies of the 18 new/changed files at their QGC paths (`src/src/...`, `src/test/...`), for reading
without the full tree. Identical to the same files in the QGC clone after the patch is applied.

## logs/

Output of the script runs quoted in the docs. Each `.log` from `run-logged.sh` starts with
`### <time> running: <command>` and ends with `### <time> exit status: N`.

| Log | From |
|---|---|
| `01-clone.log` … `05-ardupilot-sitl.log` | setup scripts 01–05 |
| `04-build-feature.log`, `04-build-baseline.log`, `04-build-incremental.log` | full feature build, baseline build, incremental rebuild timing |
| `07-e2e.log`, `07-e2e-run1..5.log` | latest and earlier end-to-end runs |
| `e2e-alerts.txt`, `e2e-qgc.log`, `e2e-xvfb.log` | latest run: the 6 alerts, QGC's full log, Xvfb log |
| `e2e-run1-alerts.txt`, `e2e-run1-qgc.log` | first run (before the fixes listed in docs/06) |
| `08-test-flighthealth.log`, `08-test-full.log`, `08-test-rerun-failed.log` | feature tests (27/27), full suite, serial re-run of the failures |
| `09-export-patch.log` | patch export |
| `10-baseline-compare.log`, `flaky-ui-compare.log`, `flaky-ui-compare-2.log` | baseline comparison |
| `sitl-tooling-selftest.log` | SITL tooling self-test |
