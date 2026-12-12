#!/usr/bin/env python3
"""fault_inject.py - inject battery / GPS / link faults into a running ArduPilot SITL.

Talks to SITL over its SERIAL1 MAVLink port (tcp:127.0.0.1:5762), i.e. NOT through the QGC link,
so faults can be injected (and removed) even while the QGC link is being cut.

Commands
    status                 show battery %, GPS fix/satellites and proxy drop % as SITL reports them
    battery <percent>      set remaining battery % (MAV_CMD_BATTERY_RESET)            -> battery health
    gps-sats <n>           simulated satellites in view (SIM_GPS1_NUMSATS)            -> GPS Warning/Critical
    gps-off | gps-on       disable / enable the simulated GPS (SIM_GPS1_ENABLE)       -> GPS lost
    link-drop <percent>    drop % of packets between SITL and QGC (sitl_link_proxy)   -> link Warning
    link-cut | link-restore  drop 100% / 0% of packets                                -> link lost / OK
    reset                  battery 100%, GPS on with 10 satellites, link 0% drop
    scenario               run the full test sequence used in docs/06-testing.md

Examples
    python3 fault_inject.py battery 25
    python3 fault_inject.py scenario
"""

from __future__ import annotations

import argparse
import sys
import time

from pymavlink import mavutil

SITL_URL = "tcp:127.0.0.1:5762"
CONTROL_FILE = "/tmp/qgc_link_drop"


def log(msg: str) -> None:
    print(f"{time.strftime('%H:%M:%S')}  {msg}", flush=True)


class Sitl:
    def __init__(self, url: str) -> None:
        # source_system 250 so we never collide with QGC (255) or MAVProxy.
        self.m = mavutil.mavlink_connection(url, source_system=250, source_component=191, autoreconnect=True)
        self.m.wait_heartbeat(timeout=30)
        # ArduPilot streams telemetry on a port only after it is requested (QGC does this for its own link).
        self.m.mav.request_data_stream_send(self.m.target_system, self.m.target_component,
                                            mavutil.mavlink.MAV_DATA_STREAM_ALL, 4, 1)
        log(f"connected to SITL sysid={self.m.target_system} via {url}")

    def set_param(self, name: str, value: float) -> None:
        for _ in range(5):
            self.m.mav.param_set_send(self.m.target_system, self.m.target_component, name.encode(),
                                      float(value), mavutil.mavlink.MAV_PARAM_TYPE_REAL32)
            msg = self.m.recv_match(type="PARAM_VALUE", blocking=True, timeout=2)
            while msg is not None and msg.param_id != name:
                msg = self.m.recv_match(type="PARAM_VALUE", blocking=True, timeout=2)
            if msg is not None and abs(msg.param_value - value) < 1e-3:
                log(f"param {name} = {value:g}")
                return
        raise RuntimeError(f"failed to set {name}")

    def command(self, cmd: int, *params: float) -> None:
        p = list(params) + [0.0] * (7 - len(params))
        self.m.mav.command_long_send(self.m.target_system, self.m.target_component, cmd, 0, *p)
        ack = self.m.recv_match(type="COMMAND_ACK", blocking=True, timeout=5)
        while ack is not None and ack.command != cmd:
            ack = self.m.recv_match(type="COMMAND_ACK", blocking=True, timeout=5)
        if ack is None or ack.result != mavutil.mavlink.MAV_RESULT_ACCEPTED:
            raise RuntimeError(f"command {cmd} not accepted: {ack}")

    def status(self) -> None:
        batt = self.m.recv_match(type="BATTERY_STATUS", blocking=True, timeout=5)
        gps = self.m.recv_match(type="GPS_RAW_INT", blocking=True, timeout=5)
        b = f"{batt.battery_remaining}%" if batt else "n/a"
        g = f"fix_type={gps.fix_type} satellites={gps.satellites_visible}" if gps else "n/a (no GPS_RAW_INT)"
        log(f"battery={b}  gps: {g}  link drop={read_drop()}%")


def read_drop() -> str:
    try:
        with open(CONTROL_FILE, encoding="ascii") as f:
            return f.read().strip()
    except OSError:
        return "n/a (proxy not running)"


def set_drop(percent: float) -> None:
    with open(CONTROL_FILE, "w", encoding="ascii") as f:
        f.write(f"{percent:g}\n")
    log(f"link drop = {percent:g}%")


def battery(s: Sitl, percent: float) -> None:
    s.command(mavutil.mavlink.MAV_CMD_BATTERY_RESET, 1, percent)   # mask bit 0 = first battery
    log(f"battery remaining set to {percent:g}%")


def reset(s: Sitl) -> None:
    set_drop(0)
    s.set_param("SIM_GPS1_ENABLE", 1)
    s.set_param("SIM_GPS1_NUMSATS", 10)
    battery(s, 100)


def scenario(s: Sitl, hold: float) -> None:
    """Each step degrades one metric, holds so the strip/banner can be observed, then restores."""
    steps = [
        ("baseline: everything OK", lambda: reset(s)),
        ("battery 25% -> expect Battery WARNING banner", lambda: battery(s, 25)),
        ("battery 25% again -> expect NO duplicate banner", lambda: battery(s, 25)),
        ("battery 10% -> expect Battery CRITICAL banner", lambda: battery(s, 10)),
        ("battery 100% -> strip back to OK, banner cleared", lambda: battery(s, 100)),
        ("6 satellites -> expect GPS WARNING banner", lambda: s.set_param("SIM_GPS1_NUMSATS", 6)),
        ("GPS disabled -> expect GPS CRITICAL (no 3D fix) banner", lambda: s.set_param("SIM_GPS1_ENABLE", 0)),
        ("GPS restored", lambda: (s.set_param("SIM_GPS1_ENABLE", 1), s.set_param("SIM_GPS1_NUMSATS", 10))),
        ("link 40% packet loss -> expect Link WARNING banner", lambda: set_drop(40)),
        ("link cut -> expect Link CRITICAL banner", lambda: set_drop(100)),
        ("link restored", lambda: set_drop(0)),
    ]
    for i, (title, action) in enumerate(steps, 1):
        log(f"--- step {i}/{len(steps)}: {title}")
        action()
        time.sleep(hold)
        if read_drop() != "100":
            s.status()
    log("scenario complete")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command")
    parser.add_argument("value", nargs="?", type=float)
    parser.add_argument("--url", default=SITL_URL)
    parser.add_argument("--hold", type=float, default=12.0, help="seconds per scenario step")
    args = parser.parse_args()

    # Link commands only touch the proxy control file; no MAVLink connection needed.
    if args.command == "link-drop":
        set_drop(args.value or 0)
        return 0
    if args.command == "link-cut":
        set_drop(100)
        return 0
    if args.command == "link-restore":
        set_drop(0)
        return 0

    s = Sitl(args.url)
    if args.command == "status":
        s.status()
    elif args.command == "battery":
        battery(s, args.value)
    elif args.command == "gps-sats":
        s.set_param("SIM_GPS1_NUMSATS", args.value)
    elif args.command == "gps-off":
        s.set_param("SIM_GPS1_ENABLE", 0)
    elif args.command == "gps-on":
        s.set_param("SIM_GPS1_ENABLE", 1)
    elif args.command == "reset":
        reset(s)
    elif args.command == "scenario":
        scenario(s, args.hold)
    else:
        parser.print_help()
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
