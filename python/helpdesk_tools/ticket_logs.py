"""Copy recent log files into a zip named for a ticket.

The default is a dry run. --execute copies files; it does not move them.
"""

from __future__ import annotations

import argparse
import csv
import re
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

from .logutil import write_log

TICKET_RE = re.compile(r"^(INC|REQ|RITM|CHG)\d{6,10}$")
ALLOWED = {".log", ".txt", ".csv", ".evtx", ".xml"}


def collect_logs(
    ticket_number: str,
    sources: list[Path],
    output_directory: Path,
    max_files: int = 50,
    max_file_size_mb: int = 25,
    execute: bool = False,
    log_path: Path | None = None,
) -> list[dict[str, str]]:
    if not TICKET_RE.fullmatch(ticket_number):
        raise ValueError("TicketNumber must look like INC0012345.")
    if not sources or len(sources) > 20:
        raise ValueError("Provide 1 to 20 source paths.")
    if max_files < 1 or max_files > 500:
        raise ValueError("Max files must be from 1 to 500.")
    if max_file_size_mb < 1 or max_file_size_mb > 200:
        raise ValueError("Max file size must be from 1 to 200 MB.")
    max_bytes = max_file_size_mb * 1024 * 1024
    candidates: list[Path] = []
    for source in sources:
        if source.is_symlink():
            raise ValueError(f"Refusing to follow a symbolic link: {source}")
        if not source.exists():
            raise ValueError(f"Source path not found: {source}")
        files = [source] if source.is_file() else [path for path in source.rglob("*") if path.is_file()]
        for file_path in files:
            if file_path.is_symlink():
                write_log(log_path, f"Skipping symbolic link {file_path}.", "WARN")
                continue
            if file_path.suffix.lower() not in ALLOWED:
                continue
            try:
                size = file_path.stat().st_size
            except OSError as exc:
                write_log(log_path, f"Skipping {file_path}: {exc}", "WARN")
                continue
            if size > max_bytes:
                write_log(log_path, f"Skipping {file_path} because it is larger than {max_file_size_mb} MB.", "WARN")
                continue
            candidates.append(file_path)
    selected = sorted(candidates, key=lambda item: item.stat().st_mtime, reverse=True)[:max_files]
    if execute and not selected:
        write_log(log_path, f"No matching log files for {ticket_number}.", "WARN")
        return []

    archive = ""
    destination: Path | None = None
    if execute:
        stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        destination = output_directory / f"{ticket_number}-{stamp}"
        destination.mkdir(parents=True, exist_ok=True)
        archive = str(destination.with_suffix(".zip"))

    used: set[str] = set()
    manifest: list[dict[str, str]] = []
    for file_path in selected:
        leaf = file_path.name
        suffix = 1
        while leaf in used:
            suffix += 1
            leaf = f"{file_path.stem}_{suffix}{file_path.suffix}"
        used.add(leaf)
        if execute and destination is not None:
            target = destination / leaf
            target.write_bytes(file_path.read_bytes())
            write_log(log_path, f"Copied {file_path} for {ticket_number}.")
            mode = "Copied"
        else:
            write_log(log_path, f"DRY-RUN would collect {file_path} for {ticket_number}.")
            mode = "DryRun"
        modified = datetime.fromtimestamp(file_path.stat().st_mtime, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        manifest.append(
            {
                "TicketNumber": ticket_number,
                "Source": str(file_path),
                "Bytes": str(file_path.stat().st_size),
                "LastWriteTimeUtc": modified,
                "Mode": mode,
                "Archive": archive,
            }
        )

    if execute and destination is not None and manifest:
        manifest_path = destination / "manifest.csv"
        with manifest_path.open("w", newline="", encoding="utf-8") as handle:
            writer = csv.DictWriter(handle, fieldnames=list(manifest[0]))
            writer.writeheader()
            writer.writerows(manifest)
        with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as bundle:
            for item in destination.iterdir():
                bundle.write(item, arcname=item.name)
        write_log(log_path, f"Collected {len(selected)} files for {ticket_number} into {archive}.")
    return manifest


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Collect log files for a ticket.")
    parser.add_argument("--ticket", required=True)
    parser.add_argument("--source", required=True, action="append", type=Path, dest="sources")
    parser.add_argument("--output-dir", type=Path, default=Path("output"))
    parser.add_argument("--max-files", type=int, default=50)
    parser.add_argument("--max-size-mb", type=int, default=25)
    parser.add_argument("--execute", action="store_true")
    parser.add_argument("--log", type=Path, default=None)
    args = parser.parse_args(argv)
    try:
        manifest = collect_logs(
            args.ticket,
            args.sources,
            args.output_dir,
            args.max_files,
            args.max_size_mb,
            args.execute,
            args.log,
        )
    except (OSError, ValueError) as exc:
        write_log(args.log, str(exc), "ERROR")
        return 1
    print(f"Ticket {args.ticket} matched {len(manifest)} file(s).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
