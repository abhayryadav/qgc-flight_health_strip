# 2. Getting the source (git)

> **Using the zip on an Ubuntu PC?** This page records how the work was done on the Windows
> development machine (WSL2, folder `D:\qgc` = `/mnt/d/qgc`). On Ubuntu the folder is `~/qgc`:
> replace `/mnt/d/qgc` with `~/qgc`, and skip the WSL-specific parts. The step-by-step guide is
> [HOW-TO-RUN.md](../HOW-TO-RUN.md).

## 2.1 Which QGroundControl version

```bash
git ls-remote --heads --tags https://github.com/mavlink/qgroundcontrol.git
```

Relevant refs on 2026-12-12:

| Ref | Commit | Note |
|---|---|---|
| `master` | `4370ea0c` | development head, may be unstable |
| `Stable_V5.1` | `8229b895` | **used**: newest stable branch (2026-10-28, "fix(OnboardLogs): block log transfers while the vehicle is armed (backport #15401)") |
| `v5.1.5` | `94287222` | latest 5.1 release tag |
| `Stable_V5.0` | `b21fa4fa` | previous stable |

The feature is built on `Stable_V5.1` so it sits on a known-good base and so the build and test
results are about this change, not about churn on `master`.

## 2.2 Clone

```bash
bash /mnt/d/qgc/scripts/01-clone-qgc.sh          # log: logs/01-clone.log
```

[`01-clone-qgc.sh`](../scripts/01-clone-qgc.sh):

1. `git clone --branch Stable_V5.1 --recursive https://github.com/mavlink/qgroundcontrol.git ~/qgc-dev/qgroundcontrol`
2. `git config core.autocrlf false` in the clone, so Windows git settings can never turn LF into CRLF
3. `git switch -c feature/flight-health-strip`

Notes:

* QGC 5.x has **no git submodules**. Third-party libraries (MAVLink, libarchive, SDL3, zlib, …) are
  fetched by CMake's **CPM** during configure and cached in `qgroundcontrol/.cache/CPM`. The first
  configure therefore downloads several hundred MB.
* The repository contains `AGENTS.md` / `CLAUDE.md` / `CODING_STYLE.md` with the project's rules
  (Fact System, multi-vehicle null checks, no `Q_ASSERT`, Conventional Commits, …). The feature follows them;
  see [05-design.md](05-design.md).

## 2.3 ArduPilot (for SITL)

```bash
bash /mnt/d/qgc/scripts/05-setup-ardupilot-sitl.sh  # log: logs/05-ardupilot-sitl.log
```

* Tag **`Copter-4.7.3`** (newest Copter release tag), shallow clone with shallow submodules.
* ArduPilot's `install-prereqs-ubuntu.sh` was **not** used: it needs sudo, edits `~/.bashrc` and
  installs much more than SITL needs. The compiler came from step 1.3. The Python pieces
  (`empy==3.3.4`, `pymavlink`, `MAVProxy`, `future`, `pexpect`, …) go into `~/qgc-dev/.venv`.
* `./waf configure --board sitl && ./waf copter` builds `build/sitl/bin/arducopter` in 55 s.

## 2.4 Branch and changes

All work is on branch `feature/flight-health-strip` in `~/qgc-dev/qgroundcontrol`, **not committed**,
so it can be reviewed first. To see it:

```bash
cd ~/qgc-dev/qgroundcontrol
git status
git diff --stat HEAD
```

The same change, exported, is [`patches/0001-feat-FlyView-flight-health-strip.patch`](../patches/).
To apply it to a fresh `Stable_V5.1` clone:

```bash
git switch -c feature/flight-health-strip origin/Stable_V5.1
git apply --index /mnt/d/qgc/patches/0001-feat-FlyView-flight-health-strip.patch
```

A suggested commit message (Conventional Commits, as `AGENTS.md` requires) is in the patch header
and in [README.md](../README.md#source-changes-and-suggested-commit-message).

## 2.5 Files changed

See [05-design.md §5.6](05-design.md#56-files) for the list with the reason for each change.
