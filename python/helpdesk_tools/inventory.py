"""Write a one-row CSV inventory of this computer. Read-only."""

from __future__ import annotations

import argparse
import csv
import os
import platform
import shutil
import socket
import sys
from datetime import datetime, timezone
from pathlib import Path

from .logutil import write_log


def _caption() -> str:
    release = Path("/etc/os-release")
    if release.is_file():
        for line in release.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith("PRETTY_NAME="):
                return line.split("=", 1)[1].strip().strip('"')
    return platform.platform()


def _memory_mb() -> int | None:
    meminfo = Path("/proc/meminfo")
    if meminfo.is_file():
        for line in meminfo.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith("MemTotal:"):
                kilobytes = int(line.split()[1])
                return round(kilobytes / 1024)
    return None


def _ipv4() -> list[str]:
    found: list[str] = []
    try:
        infos = socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET)
    except socket.gaierror:
        infos = []
    for info in infos:
        address = info[4][0]
        if address.startswith("127.") or address in found:
            continue
        found.append(address)
    return found


def _disk_summary() -> str:
    mounts: list[str] = ["/"]
    mounts_file = Path("/proc/mounts")
    if mounts_file.is_file():
        mounts = []
        for line in mounts_file.read_text(encoding="utf-8", errors="replace").splitlines():
            fields = line.split()
            if len(fields) < 2 or not fields[1].startswith("/"):
                continue
            mount = fields[1]
            if mount.startswith(("/proc", "/sys", "/dev", "/run")):
                continue
            if mount not in mounts:
                mounts.append(mount)
    parts: list[str] = []
    seen: set[str] = set()
    for mount in mounts:
        if mount in seen:
            continue
        seen.add(mount)
        try:
            usage = shutil.disk_usage(mount)
        except OSError:
            continue
        free_gb = round(usage.free / (1024**3), 1)
        total_gb = round(usage.total / (1024**3), 1)
        parts.append(f"{mount}={free_gb}GB free/{total_gb}GB")
    return "; ".join(parts)


def collect_inventory() -> dict[str, str]:
    memory = _memory_mb()
    return {
        "ComputerName": platform.node(),
        "OsCaption": _caption(),
        "OsVersion": platform.release(),
        "Architecture": platform.machine(),
        "LogicalProcessors": str(os.cpu_count() or 0),
        "MemoryMB": "" if memory is None else str(memory),
        "DiskSummary": _disk_summary(),
        "IPv4": ";".join(_ipv4()),
        "CollectedAtUtc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }


def write_inventory(inventory: dict[str, str], output: Path) -> None:
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(inventory))
        writer.writeheader()
        writer.writerow(inventory)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Write a one-row inventory CSV for this computer.")
    parser.add_argument("--output", type=Path, default=Path("output/system-inventory.csv"))
    parser.add_argument("--log", type=Path, default=None)
    args = parser.parse_args(argv)
    try:
        inventory = collect_inventory()
        write_inventory(inventory, args.output)
    except OSError as exc:
        write_log(args.log, str(exc), "ERROR")
        return 1
    write_log(args.log, f"Inventory for {inventory['ComputerName']} written to {args.output}.")
    print(f"Wrote inventory for {inventory['ComputerName']} to {args.output}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
