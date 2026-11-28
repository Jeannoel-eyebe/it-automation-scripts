"""DNS, ping, and a short TCP check for hosts a technician names.

This is read-only. One run accepts at most 100 hosts and 10 ports.
"""

from __future__ import annotations

import argparse
import csv
import os
import re
import socket
import subprocess
import sys
from pathlib import Path

from .logutil import write_log

HOST_RE = re.compile(r"^[A-Za-z0-9]([A-Za-z0-9.-]{0,252}[A-Za-z0-9])?$")
DNS_FAIL = (
    "The name does not resolve. Verify the hostname, the DNS suffix, "
    "and which DNS server the workstation is using."
)
PING_ONLY = "The name resolves and the host answers ping. No TCP ports were requested."
PING_ONLY_FAIL = (
    "The name resolves, but ping failed. No TCP ports were requested, "
    "so check power, VLAN, and whether ICMP is blocked."
)
HEALTHY = "Basic connectivity looks healthy for the ports that opened."
PING_PORTS_CLOSED = (
    "The host answers ping, but every checked port is closed. "
    "Confirm the service is running and that a host firewall allows the port."
)
PORT_OPEN_NO_PING = (
    "The name resolves and at least one service port is open, but ping failed. "
    "ICMP is often blocked; treat the open port as the stronger signal."
)
ALL_CLOSED = (
    "The name resolves, but ping failed and every checked port is closed. "
    "Check that the host is powered on, on the right VLAN, and not blocked by a firewall."
)


def diagnose(dns_ok: bool, ping_ok: bool, open_ports: list[int], closed_ports: list[int]) -> str:
    if not dns_ok:
        return DNS_FAIL
    if not open_ports and not closed_ports:
        return PING_ONLY if ping_ok else PING_ONLY_FAIL
    if ping_ok and open_ports:
        return HEALTHY
    if ping_ok and not open_ports:
        return PING_PORTS_CLOSED
    if not ping_ok and open_ports:
        return PORT_OPEN_NO_PING
    return ALL_CLOSED


def read_hosts(path: Path) -> list[str]:
    if not path.is_file():
        raise ValueError(f"Hosts file not found: {path}")
    hosts: list[str] = []
    for line_number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        trimmed = line.strip()
        if not trimmed or trimmed.startswith("#"):
            continue
        if re.search(r"\s", trimmed):
            raise ValueError(f"Hosts file line {line_number} must contain one host and no spaces: {trimmed}")
        hosts.append(trimmed)
    if not hosts:
        raise ValueError(f"Hosts file has no hosts: {path}")
    if len(hosts) > 100:
        raise ValueError(f"Hosts file has {len(hosts)} hosts. The limit is 100 per run.")
    return hosts


def _validate_host(host: str) -> None:
    if not HOST_RE.fullmatch(host):
        raise ValueError(f"Invalid host: {host}")


def resolve_host(host: str) -> list[str]:
    try:
        infos = socket.getaddrinfo(host, None)
    except socket.gaierror:
        return []
    addresses: list[str] = []
    for info in infos:
        address = info[4][0]
        if address not in addresses:
            addresses.append(address)
    return addresses


def ping_host(host: str, timeout: int) -> bool:
    if os.name == "nt":
        command = ["ping", "-n", "1", "-w", str(timeout * 1000), host]
    else:
        command = ["ping", "-c", "1", "-W", str(timeout), host]
    completed = subprocess.run(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    return completed.returncode == 0


def tcp_open(host: str, port: int, timeout: float) -> bool:
    try:
        with socket.create_connection((host, port), timeout=timeout):
            return True
    except OSError:
        return False


def check_hosts(
    hosts: list[str],
    ports: list[int],
    timeout: int = 2,
    log_path: Path | None = None,
    resolve=resolve_host,
    ping=ping_host,
    tcp=tcp_open,
) -> list[dict[str, str]]:
    if not hosts or len(hosts) > 100:
        raise ValueError("Provide 1 to 100 hosts.")
    if len(ports) > 10:
        raise ValueError("Provide at most 10 ports.")
    for port in ports:
        if port < 1 or port > 65535:
            raise ValueError(f"Port {port} is outside 1-65535.")
    results: list[dict[str, str]] = []
    for host in hosts:
        trimmed = host.strip()
        if not trimmed:
            continue
        _validate_host(trimmed)
        write_log(log_path, f"Checking {trimmed}.")
        addresses = list(resolve(trimmed))
        dns_ok = bool(addresses)
        ping_ok = False
        open_ports: list[int] = []
        closed_ports: list[int] = []
        if dns_ok:
            ping_ok = bool(ping(trimmed, timeout))
            for port in ports:
                if tcp(trimmed, port, timeout):
                    open_ports.append(port)
                else:
                    closed_ports.append(port)
        summary = ";".join([*(f"{port}=open" for port in open_ports), *(f"{port}=closed" for port in closed_ports)])
        message = diagnose(dns_ok, ping_ok, open_ports, closed_ports)
        write_log(log_path, f"{trimmed} diagnosis: {message}")
        results.append(
            {
                "ComputerName": trimmed,
                "DnsOk": str(dns_ok),
                "Addresses": ";".join(addresses),
                "PingOk": str(ping_ok),
                "Ports": summary,
                "Diagnosis": message,
            }
        )
    return results


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Check DNS, ping, and a few TCP ports.")
    parser.add_argument("--host", action="append", default=[], dest="hosts")
    parser.add_argument("--hosts-file", type=Path)
    parser.add_argument("--port", action="append", type=int, default=[], dest="ports")
    parser.add_argument("--timeout", type=int, default=2)
    parser.add_argument("--output", type=Path, default=Path("output/connectivity.csv"))
    parser.add_argument("--log", type=Path, default=None)
    args = parser.parse_args(argv)
    hosts = list(args.hosts)
    try:
        if args.hosts_file:
            hosts.extend(read_hosts(args.hosts_file))
        ports = args.ports or [443, 445, 3389]
        if args.timeout < 1 or args.timeout > 15:
            raise ValueError("Timeout must be from 1 to 15 seconds.")
        results = check_hosts(hosts, ports, args.timeout, args.log)
    except (OSError, ValueError) as exc:
        write_log(args.log, str(exc), "ERROR")
        return 1
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(
            handle,
            fieldnames=["ComputerName", "DnsOk", "Addresses", "PingOk", "Ports", "Diagnosis"],
        )
        writer.writeheader()
        writer.writerows(results)
    write_log(args.log, f"Connectivity results written to {args.output}. Hosts={len(results)}.")
    print(f"Wrote {len(results)} rows to {args.output}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
