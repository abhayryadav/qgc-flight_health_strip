# readme/ — guides and explanations

Start with the guide that matches what you want to do.

| I want to… | Read |
|---|---|
| build and run our QGroundControl on Ubuntu, connect it to SITL and see the strip react to faults | [../HOW-TO-RUN.md](../HOW-TO-RUN.md) |
| understand how QGroundControl is built inside (links, MAVLink, Vehicle, Facts, QML) | [02-how-qgc-works.md](02-how-qgc-works.md) |
| see how data flows, as diagrams | [03-data-flow-diagrams.md](03-data-flow-diagrams.md) |
| understand every line of the Flight Health Strip code | [04-feature-code-walkthrough.md](04-feature-code-walkthrough.md) |
| know what every file in this workspace is, and every line of every script | [05-workspace-file-reference.md](05-workspace-file-reference.md) |

The engineering record (what was done, measured results, problems met and how they were solved)
is in [`../docs/`](../docs/), and the project overview is [`../README.md`](../README.md).

## The feature in one picture

```
 ArduPilot / PX4  ──MAVLink──►  QGC  Vehicle ──► FlightHealthFactGroup (C++)  ──►  Fly View (QML)
 (real or SITL)                 battery %, GPS sats/fix,   grades OK / Warning /      ┌──────────────────────────────┐
                                packet loss, comm-lost     Critical every 500 ms,     │ Battery 25%  GPS 10  Link 0% │
                                (existing QGC Facts)       raises each alert once     └──────────────────────────────┘
                                                                                       [WARNING Battery low: 25% remaining ✕]
```

## Quick start

See [../HOW-TO-RUN.md](../HOW-TO-RUN.md) for every step with checks. In short:

```bash
bash ~/qgc/scripts/build-on-ubuntu.sh                # fetch QGC, apply our patch, build (30-90 min)
bash ~/qgc/scripts/05-setup-ardupilot-sitl.sh        # once, ArduPilot SITL (10-25 min)
bash ~/qgc/scripts/06-run-sitl.sh start              # simulated drone
~/qgc-dev/qgroundcontrol/build/Debug/QGroundControl  # connects by itself
source ~/qgc-dev/.venv/bin/activate && python3 ~/qgc/scripts/fault_inject.py battery 25
```
