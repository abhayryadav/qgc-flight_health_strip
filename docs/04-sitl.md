# 4. Connecting QGroundControl to ArduPilot SITL

SITL (Software-In-The-Loop) runs the real ArduCopter firmware on Linux with a built-in physics model,
so QGC talks to it exactly as it would to a real drone.

## 4.0 Step by step

| # | Do | Command | You should see |
|---|---|---|---|
| 1 | Build QGC (once) | `bash ~/qgc/scripts/build-on-ubuntu.sh` | `>> Done. Start QGroundControl with: …` ([03-build.md](03-build.md#30-on-a-fresh-ubuntu-pc)) |
| 2 | Build ArduPilot SITL (once, 10–25 min) | `bash ~/qgc/scripts/05-setup-ardupilot-sitl.sh` | a listing of `build/sitl/bin/` with `arducopter` |
| 3 | Open QGC | `~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl` | the Fly View map, no vehicle |
| 4 | Start SITL + link proxy | `bash ~/qgc/scripts/06-run-sitl.sh start` | `sitl: running (pid …)`, `proxy: running (pid …)` |
| 5 | Connect | nothing to do: QGC auto-connects on UDP 14550 | within 5–15 s: vehicle in the toolbar, drone at Canberra on the map, strip **Battery 100 % · GPS 10 sats · Link 0 % loss**, all green |
| 6 | Activate the Python tools (2nd terminal) | `source ~/qgc-dev/.venv/bin/activate && cd ~/qgc/scripts` | prompt starts with `(.venv)` |
| 7 | Inject faults | `python3 fault_inject.py battery 25` … ([§4.3](#43-fault-injection)) | strip cell turns orange/red, banner below it |
| 8 | Check what SITL reports | `python3 fault_inject.py status` | `battery=25%  gps: fix_type=6 satellites=10  link drop=0%` |
| 9 | Put everything back | `python3 fault_inject.py reset` | all green |
| 10 | Stop | `bash ~/qgc/scripts/06-run-sitl.sh stop`, close QGC | `stopped` |

Start order of QGC and SITL does not matter. Order 3–5 can also be 4, then 3.

**Connecting by hand** (if UDP auto-connect has been turned off,
or another program holds port 14550): *Q icon → Application Settings → Comm Links → Add*, type
**UDP**, port **14550**, OK, select it, **Connect**. Only one program can listen on 14550: close
other QGC or MAVProxy instances first.

**Without the proxy** (SITL straight into QGC, no link-fault simulation): from `~/qgc-dev/ardupilot`,
`build/sitl/bin/arducopter --model + -I0 --home -35.363261,149.165230,584,353 --defaults Tools/autotest/default_params/copter.parm --serial0 udpclient:127.0.0.1:14550`.

**Automatic run** of steps 3–10 with screenshots (close your own QGC and stop SITL first):
`bash ~/qgc/scripts/07-e2e-health-test.sh` → `docs/screenshots/`, `logs/e2e-alerts.txt`
(see [06-testing.md](06-testing.md#63-end-to-end-with-ardupilot-sitl)).

## 4.1 Topology

```
                         UDP 14560                        UDP 14550 (QGC auto-connect)
 arducopter SITL  SERIAL0 ─────────▶ sitl_link_proxy.py ─────────▶ QGroundControl
   (Copter 4.7.3)        ◀─────────   drop 0..100 %     ◀─────────
                  SERIAL1  TCP 5762 ◀── fault_inject.py  (battery / GPS / link faults)
```

* **SERIAL0 → proxy → QGC**: the link under test. QGC's default UDP auto-connect on port 14550 picks
  it up; nothing needs configuring in QGC.
* **[`sitl_link_proxy.py`](../scripts/sitl_link_proxy.py)** forwards UDP both ways and drops the
  percentage of packets written in `/tmp/qgc_link_drop` (0 = healthy, 40 = degraded, 100 = lost).
  This simulates a radio link problem **while the vehicle keeps flying**, which is closer to a real
  failure than pausing the SITL process.
* **SERIAL1 (TCP 5762) ← [`fault_inject.py`](../scripts/fault_inject.py)**: a second, independent
  MAVLink connection used to inject faults. Because it does not go through the proxy, faults can be
  injected and removed even while the QGC link is cut.

## 4.2 Start / stop

```bash
bash ~/qgc/scripts/06-run-sitl.sh start     # SITL + proxy; logs in ~/qgc-dev/sitl-run/
bash ~/qgc/scripts/06-run-sitl.sh status    # both running? last SITL log lines
~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl   # connects automatically within a few seconds
bash ~/qgc/scripts/06-run-sitl.sh stop
```

SITL command used ([`06-run-sitl.sh`](../scripts/06-run-sitl.sh)):

```bash
arducopter --model + --speedup 1 -I0 --home -35.363261,149.165230,584,353 \
  --defaults Tools/autotest/default_params/copter.parm \
  --serial0 udpclient:127.0.0.1:14560 --serial1 tcp:5762
```

Two launch problems found and fixed (details in [01 §1.5](01-wsl-setup.md#15-wsl-pitfalls-found-during-setup)):

1. A backgrounded SITL that touches the terminal gets **SIGTTIN** and freezes, so it gets `< /dev/null`.
2. **ArduPilot SITL exits when its parent process dies** (`AP_HAL_SITL/SITL_State.cpp`:
   `if (kill(_parent_pid, 0) != 0) exit(1);`), so it runs under a wrapper shell that stays alive.

## 4.3 Fault injection

Run from `~/qgc/scripts` with the venv active (`source ~/qgc-dev/.venv/bin/activate`), e.g.
`python3 fault_inject.py battery 25`. Wait about 10 s between commands to watch the strip.
`python3 fault_inject.py scenario` runs a full sequence by itself (12 s per step).

| Command | What it does in SITL | Expected Flight Health result (default thresholds) |
|---|---|---|
| `fault_inject.py battery 25` | `MAV_CMD_BATTERY_RESET` mask 1, 25 % | Battery **Warning** (≤ 30 %) |
| `fault_inject.py battery 10` | same, 10 % | Battery **Critical** (≤ 15 %) |
| `fault_inject.py gps-sats 6` | `SIM_GPS1_NUMSATS = 6` | GPS **Warning** (< 8 sats) |
| `fault_inject.py gps-sats 4` | `SIM_GPS1_NUMSATS = 4` | GPS **Critical** (< 5 sats) |
| `fault_inject.py gps-off` | `SIM_GPS1_ENABLE = 0` | GPS **Critical**: no 3D fix |
| `fault_inject.py link-drop 40` | proxy drops 40 % of packets | Link **Warning** (≥ 10 % loss) |
| `fault_inject.py link-cut` | proxy drops 100 % | Link **Critical** (QGC comm-lost after 3.5 s) |
| `fault_inject.py link-restore` / `reset` | undo the link fault / undo everything | back to **OK** |
| `fault_inject.py gps-on` | `SIM_GPS1_ENABLE = 1` only; the satellite count stays at its last value | OK only if sats ≥ 8 (after `gps-sats 6` it returns to **Warning**; add `gps-sats 10`) |
| `fault_inject.py status` | prints battery %, GPS fix / sats, proxy drop % as SITL reports them | — |

`MAV_CMD_BATTERY_RESET` is ArduPilot's "set remaining capacity" command
(`GCS_MAVLINK::handle_command_battery_reset` → `AP_BattMonitor::reset_remaining_mask`). It sets the
reported remaining % directly, so low battery is reproducible without flying until the battery drains.

## 4.4 Tooling self-test (no QGC)

[`scripts/tests/sitl-tooling-selftest.sh`](../scripts/tests/sitl-tooling-selftest.sh) applies each
fault and reads it back from SITL's own telemetry. Result
([`logs/sitl-tooling-selftest.log`](../logs/sitl-tooling-selftest.log)):

```
battery=100%  gps: fix_type=6 satellites=10   <- baseline
battery=25%                                   <- battery 25
battery=10%                                   <- battery 10
gps: fix_type=6 satellites=6                  <- gps-sats 6
gps: fix_type=1 satellites=3                  <- gps-off  (fix_type 1 = NO_FIX)
gps: fix_type=6 satellites=10                 <- gps-on + gps-sats 10
battery=100%  gps: fix_type=6 satellites=10   <- reset
```

`fix_type=6` is RTK-fixed: SITL's simulated GPS reports a perfect fix. The strip treats any fix ≥ 3D
as good.

## 4.5 PX4 SITL

The feature only uses generic MAVLink data (`BATTERY_STATUS`, `GPS_RAW_INT`, heartbeat / sequence
numbers) through QGC's Vehicle layer, so it should be firmware-independent. It has only been
tested against ArduPilot (SITL, plus QGC's ArduPilot MockLink in the unit tests). PX4 SITL was not set up here because the task needs only one
autopilot. To use PX4: `make px4_sitl` in a PX4-Autopilot clone. It sends to UDP 14550, so QGC
connects the same way. The link proxy would then need PX4's port.
