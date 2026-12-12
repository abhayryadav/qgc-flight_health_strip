#!/usr/bin/env python3
"""sitl_link_proxy.py - UDP relay between ArduPilot SITL and QGroundControl with controllable loss.

    SITL --(udpclient 127.0.0.1:14560)--> [proxy] --(udp 127.0.0.1:14550)--> QGroundControl
                                          [proxy] <--------- replies ---------

The drop percentage is read from a control file (default /tmp/qgc_link_drop):
    0    -> pass everything (healthy link)
    30   -> drop ~30% of packets in both directions (degraded link -> "Warning")
    100  -> drop everything (link lost -> "Critical")
fault_inject.py writes this file; it can also be written by hand:  echo 100 > /tmp/qgc_link_drop

This simulates a radio link problem while the simulated vehicle keeps running, which is closer to
reality than pausing the SITL process.
"""

from __future__ import annotations

import argparse
import os
import random
import selectors
import socket
import time

CONTROL_FILE_DEFAULT = "/tmp/qgc_link_drop"


class DropControl:
    """Caches the drop percentage and re-reads the control file at most every 200 ms."""

    def __init__(self, path: str) -> None:
        self.path = path
        self.percent = 0.0
        self._next_check = 0.0
        self._mtime = None

    def current(self) -> float:
        now = time.monotonic()
        if now < self._next_check:
            return self.percent
        self._next_check = now + 0.2
        try:
            mtime = os.stat(self.path).st_mtime
            if mtime != self._mtime:
                self._mtime = mtime
                with open(self.path, encoding="ascii") as f:
                    value = float(f.read().strip() or 0)
                new = min(max(value, 0.0), 100.0)
                if new != self.percent:
                    print(f"[proxy] drop now {new:.0f}%", flush=True)
                self.percent = new
        except (OSError, ValueError):
            self.percent = 0.0
        return self.percent


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--sitl-port", type=int, default=14560, help="port SITL sends to (udpclient target)")
    parser.add_argument("--gcs-host", default="127.0.0.1")
    parser.add_argument("--gcs-port", type=int, default=14550, help="QGroundControl UDP autoconnect port")
    parser.add_argument("--control-file", default=CONTROL_FILE_DEFAULT)
    args = parser.parse_args()

    with open(args.control_file, "w", encoding="ascii") as f:
        f.write("0\n")

    sitl_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sitl_sock.bind(("127.0.0.1", args.sitl_port))
    gcs_sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    gcs_sock.bind(("127.0.0.1", 0))
    gcs_addr = (args.gcs_host, args.gcs_port)
    sitl_addr = None

    control = DropControl(args.control_file)
    sel = selectors.DefaultSelector()
    sel.register(sitl_sock, selectors.EVENT_READ)
    sel.register(gcs_sock, selectors.EVENT_READ)
    stats = {"fwd": 0, "drop": 0}
    last_report = time.monotonic()

    print(f"[proxy] SITL -> 127.0.0.1:{args.sitl_port}  <->  QGC {gcs_addr}  control={args.control_file}", flush=True)
    while True:
        for key, _ in sel.select(timeout=1.0):
            data, addr = key.fileobj.recvfrom(65535)
            if key.fileobj is sitl_sock:
                sitl_addr = addr
                dest_sock, dest = gcs_sock, gcs_addr
            else:
                if sitl_addr is None:
                    continue
                dest_sock, dest = sitl_sock, sitl_addr

            if random.uniform(0.0, 100.0) < control.current():
                stats["drop"] += 1
                continue
            dest_sock.sendto(data, dest)
            stats["fwd"] += 1

        now = time.monotonic()
        if now - last_report >= 10.0:
            print(f"[proxy] last 10 s: forwarded={stats['fwd']} dropped={stats['drop']} "
                  f"drop={control.current():.0f}%", flush=True)
            stats = {"fwd": 0, "drop": 0}
            last_report = now


if __name__ == "__main__":
    main()
