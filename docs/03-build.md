# 3. Building QGroundControl

## 3.0 On a fresh Ubuntu PC

```bash
# with this folder copied to ~/qgc
bash ~/qgc/scripts/build-on-ubuntu.sh          # 30-90 min the first time
```

[`build-on-ubuntu.sh`](../scripts/build-on-ubuntu.sh) installs `git` and Python, then runs
[`01-clone-qgc.sh`](../scripts/01-clone-qgc.sh) (clone QGC `Stable_V5.1`, branch at `8229b8956`,
apply `patches/0001-feat-FlyView-flight-health-strip.patch`),
[`02-install-system-deps.sh`](../scripts/02-install-system-deps.sh) (apt, with `sudo`),
[`03-install-qt.sh`](../scripts/03-install-qt.sh) (Qt 6.11.1, CMake ≥ 3.25) and the build below.
It works on Ubuntu 22.04 and 24.04; on 22.04 it uses GCC 12 and the venv's CMake, because the
system GCC 11 and CMake 3.22 are too old for QGC 5.1. Step-by-step guide with expected output:
[HOW-TO-RUN.md](../HOW-TO-RUN.md).

## 3.1 Command

```bash
bash ~/qgc/scripts/04-build-qgc.sh             # on the dev machine (WSL): bash /mnt/d/qgc/scripts/04-build-qgc.sh
```

[`04-build-qgc.sh`](../scripts/04-build-qgc.sh) runs what upstream's `just configure` and
`just build` run, without needing `just`:

```bash
python3 ./tools/configure.py -B build -t Debug --testing --qt-root ~/Qt/6.11.1/gcc_64   # first time only
cmake --build build --config Debug --parallel $(nproc)
```

| Variable | Default | Meaning |
|---|---|---|
| `BUILD_TYPE` | `Debug` | `Debug` also builds the unit tests (`--testing`) |
| `JOBS` | `nproc` (24) | parallel compile jobs |
| `RECONFIGURE=1` | off | force a CMake re-configure |

Output binary: `~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl`.

## 3.2 Results on this machine

| Build | Steps | Wall time | Log |
|---|---|---|---|
| CMake configure (CPM dependency fetch partly cached by the stopped baseline attempt) | — | 3 min 36 s (`Configuring done (215.6s)`) | [`logs/04-build-feature.log`](../logs/04-build-feature.log) |
| Full compile + link, with the feature | 2149 | **6 min 13 s** (`real 6m12.788s`) | same |
| Whole script (configure + compile), from the log's start/end stamps | — | 9 min 49 s | same |
| Incremental after editing the test (re-links QGC and the test binary) | — | 1 min 54 s | [`logs/04-build-incremental.log`](../logs/04-build-incremental.log) |

No compiler warnings from the new files.

> The first attempt at a "baseline" build (without changes) was stopped during configure, when I
> moved long jobs to a different launch method (see [01 §1.5](01-wsl-setup.md#15-wsl-pitfalls-found-during-setup)). Because
> CPM downloads are cached, the next configure resumed quickly. The first complete build already
> included the feature.

## 3.3 Running QGC

On the Ubuntu desktop (or, on the Windows dev machine, the WSLg desktop):

```bash
~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl
~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl --logging:Vehicle.FlightHealth   # also print every alert
```

Run it as your normal user (QGC refuses to start as root). On the first start it asks for units and
vehicle type. It opens in the Fly View; the Flight Health Strip appears at the top centre when a
vehicle connects ([04-sitl.md](04-sitl.md)). In a VM without 3D acceleration add
`LIBGL_ALWAYS_SOFTWARE=1` in front; on Wayland, `QT_QPA_PLATFORM=xcb` if the window misbehaves.

Headless (used for automated screenshots):

```bash
Xvfb :99 -screen 0 1600x900x24 &  DISPLAY=:99 LIBGL_ALWAYS_SOFTWARE=1 QT_QPA_PLATFORM=xcb \
  ~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl --logging:Vehicle.FlightHealth
```

`--logging:Vehicle.FlightHealth` turns on the feature's debug log category, so every alert it raises
is written to the console. Do not add `--log-output`: it makes QGC echo every message a second
time on stderr, so with `> file 2>&1` each line appears twice. The first end-to-end run hit this
(see [06-testing.md](06-testing.md#63-end-to-end-with-ardupilot-sitl)).

## 3.4 Code quality checks run

| Check | Command | Result |
|---|---|---|
| Compile | `04-build-qgc.sh` | 0 warnings in new files |
| qmllint (Qt's QML linter) | `ninja -C build FlyViewModule_qmllint` | 0 warnings in new QML, or in the lines added to `FlyViewWidgetLayer.qml` |
| clang-format **22.1.5** (version pinned in `.pre-commit-config.yaml`) | `clang-format --dry-run` | new C++ files clean |
| Tests | [`08-run-tests.sh`](../scripts/08-run-tests.sh) | see [06-testing.md](06-testing.md) |

`git clang-format` would also reflow the few lines added to `Vehicle.h` / `Vehicle.cc`. Those
files use column-aligned declarations throughout and are not clang-format clean upstream, so the
added lines follow the surrounding alignment ("match the style of code you're editing", `AGENTS.md`).
