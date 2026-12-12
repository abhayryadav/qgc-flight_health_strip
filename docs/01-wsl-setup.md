# 1. WSL2 environment setup

> **Using the zip on an Ubuntu PC?** This page records how the work was done on the Windows
> development machine (WSL2, folder `D:\qgc` = `/mnt/d/qgc`). On Ubuntu the folder is `~/qgc`:
> replace `/mnt/d/qgc` with `~/qgc`, and skip the WSL-specific parts. The step-by-step guide is
> [HOW-TO-RUN.md](../HOW-TO-RUN.md).

This project builds QGroundControl (QGC) on Linux. On this Windows 11 machine, Linux is provided by
**WSL2** (Windows Subsystem for Linux), distro **Ubuntu 24.04 LTS**.

## 1.1 What was found on the machine

Collected with [`scripts/00-check-env.sh`](../scripts/00-check-env.sh):

| Item | Value |
|---|---|
| Windows | Windows 11 Pro for Workstations |
| WSL | version 2 (WSL1 not enabled) |
| Distros | `Ubuntu` and `Ubuntu-24.04`, both 24.04.4 LTS. **`Ubuntu-24.04` is used** |
| Linux user | `a` (no passwordless sudo) |
| CPU / RAM | 24 threads / 31 GiB |
| Disk (WSL ext4) | 1 TB, 880 GB free |
| GUI | WSLg available (`DISPLAY=:0`, `WAYLAND_DISPLAY=wayland-0`) |
| Toolchain before setup | only `git` and `python3`; **no** gcc, cmake, ninja or Qt |

```powershell
wsl -l -v                                   # list distros and WSL versions
wsl -d Ubuntu-24.04 -- bash /mnt/d/qgc/scripts/00-check-env.sh
```

## 1.2 Where things live (and why)

| Path (Linux) | Windows view | Contents |
|---|---|---|
| `~/qgc-dev/qgroundcontrol` | `\\wsl.localhost\Ubuntu-24.04\home\a\qgc-dev\qgroundcontrol` | QGC git clone + `build/` |
| `~/qgc-dev/ardupilot` | `\\wsl.localhost\Ubuntu-24.04\home\a\qgc-dev\ardupilot` | ArduPilot clone (SITL) |
| `~/qgc-dev/.venv` | | Python venv: aqtinstall, pymavlink, MAVProxy, empy |
| `~/Qt/6.11.1/gcc_64` | | Qt SDK |
| `/mnt/d/qgc` | `D:\qgc` | **This deliverable**: docs, scripts, logs, patch, feature sources |

The sources and the build are kept on the **WSL ext4 disk**, not on `D:`. Anything under `/mnt/d` goes
through the 9P file bridge, which makes a ~2,150-step C++ build and `git status` many times slower,
and Windows tools can add CRLF line endings that break shell scripts. Everything meant for people
(docs, scripts, logs, the patch) is in `D:\qgc`.

## 1.3 Installing system packages (needs root)

The Linux user has no passwordless sudo. Installing packages is the only step that needs root, and
it was done from Windows with WSL's root option, which needs no Linux password:

```powershell
wsl -d Ubuntu-24.04 -u root -- bash /mnt/d/qgc/scripts/02-install-system-deps.sh
```

(Inside WSL, `sudo bash /mnt/d/qgc/scripts/02-install-system-deps.sh` does the same.)

[`02-install-system-deps.sh`](../scripts/02-install-system-deps.sh) does **not** keep its own package
list. It asks QGC's installer for the exact list upstream CI uses:

```bash
python3 ./tools/setup/install_dependencies --platform debian --print-packages
```

and adds a few extras for this project:

| Extra package | Used for |
|---|---|
| `python3-venv`, `python3-dev` | venv for aqtinstall / pymavlink / MAVProxy (Ubuntu 24.04 blocks system `pip`, PEP 668) |
| `imagemagick`, `x11-apps`, `xdotool` | screenshots of QGC under a virtual display during tests |
| `libxml2-dev`, `libxslt1-dev` | `lxml` (pymavlink / MAVProxy dependency) |
| `procps`, `psmisc`, `net-tools` | process and port inspection in test scripts |

It also adds the user to `dialout` (serial ports) and removes ModemManager if present, as QGC's Linux
docs recommend. Result (from [`logs/02-system-deps.log`](../logs/02-system-deps.log)):
GCC 13.3.0, CMake 3.28.3, Ninja 1.11.1.

## 1.4 Installing Qt

```bash
bash /mnt/d/qgc/scripts/03-install-qt.sh
```

[`03-install-qt.sh`](../scripts/03-install-qt.sh) reads the Qt version and module list from QGC's
`.github/build-config.json` (the file upstream CI uses). For `Stable_V5.1` that is **Qt 6.11.1**
(minimum 6.11.0) with: qtgraphs qtlocation qtpositioning qtspeech qtmultimedia qtserialport
qtimageformats qtshadertools qtconnectivity qtquick3d qtsensors qtscxml qtwebsockets qthttpserver.
It installs with `aqtinstall` into `~/Qt/6.11.1/gcc_64` (about 6 minutes, log:
[`logs/03-install-qt.log`](../logs/03-install-qt.log)).

Ubuntu's own Qt packages are not used: Ubuntu 24.04 ships Qt 6.4, which is far below QGC's minimum.

## 1.5 WSL pitfalls found during setup

These cost time during setup. The scripts now handle each one.

| Symptom | Cause | Fix used |
|---|---|---|
| A long build launched from PowerShell died with exit 15 | I stopped it with SIGTERM to relaunch it (not a timeout) | Long jobs run as one blocking `wsl` call per job, see [`run-logged.sh`](../scripts/run-logged.sh) |
| Background jobs (`setsid nohup … &`) vanished after `wsl.exe` returned | WSL ends the distro's processes when the launching session exits | SITL, QGC and the fault steps run in **one** session ([`07-e2e-health-test.sh`](../scripts/07-e2e-health-test.sh)) |
| `echo EXIT=$?` printed `0` even when a script failed | PowerShell expanded `$?` before bash saw it | [`run-logged.sh`](../scripts/run-logged.sh) writes the real exit status into each log |
| Nested quotes in `wsl -- bash -c "…"` broke | PowerShell re-quotes arguments | Commands go in script files instead of inline strings |
| `git submodule update … -j8` printed usage and stopped the script | `git submodule update` takes `--jobs N`, not `-j` | Fixed in [`05-setup-ardupilot-sitl.sh`](../scripts/05-setup-ardupilot-sitl.sh) |
| SITL froze after ~8 packets | a background process that touches the terminal gets SIGTTIN | `< /dev/null` on background processes |
| SITL exited silently a few seconds after start | ArduPilot SITL exits when its parent process dies (`AP_HAL_SITL/SITL_State.cpp`) | SITL runs under a wrapper shell that stays alive ([`06-run-sitl.sh`](../scripts/06-run-sitl.sh)) |
