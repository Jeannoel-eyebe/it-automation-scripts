"""Report or delete aged files in a directory you name.

Nothing is deleted unless --execute is present. Roots and protected
directories are refused. Symbolic links are not followed.
"""

from __future__ import annotations

import argparse
import os
import sys
import time
from pathlib import Path

from .logutil import write_log
from .safety import safe_cleanup_path


def plan_cleanup(path: Path, older_than_days: int) -> tuple[Path, list[Path]]:
    if older_than_days < 1 or older_than_days > 3650:
        raise ValueError("--older-than-days must be from 1 to 3650.")
    resolved = safe_cleanup_path(path)
    cutoff = time.time() - (older_than_days * 86400)
    matches: list[Path] = []
    for root, dirnames, filenames in os.walk(resolved, followlinks=False):
        dirnames[:] = [name for name in dirnames if not (Path(root) / name).is_symlink()]
        for name in filenames:
            candidate = Path(root) / name
            if candidate.is_symlink():
                continue
            try:
                modified = candidate.stat().st_mtime
            except OSError:
                continue
            if modified < cutoff:
                matches.append(candidate)
    return resolved, matches


def clean_directory(
    path: Path,
    older_than_days: int = 7,
    execute: bool = False,
    log_path: Path | None = None,
) -> dict[str, str | int]:
    resolved, matches = plan_cleanup(path, older_than_days)
    write_log(log_path, f"Scanning {resolved} for files older than {older_than_days} days.")
    removed = 0
    failed = 0
    for candidate in matches:
        if not execute:
            write_log(log_path, f"DRY-RUN would delete {candidate}")
            continue
        try:
            candidate.unlink()
            removed += 1
            write_log(log_path, f"Deleted {candidate}")
        except OSError as exc:
            failed += 1
            write_log(log_path, f"Could not delete {candidate}: {exc}", "WARN")
    return {
        "Path": str(resolved),
        "Mode": "Executed" if execute else "DryRun",
        "OlderThanDays": older_than_days,
        "CandidateCount": len(matches),
        "RemovedCount": removed,
        "FailedCount": failed,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Report or delete aged files in one directory.")
    parser.add_argument("--path", required=True, type=Path)
    parser.add_argument("--older-than-days", type=int, default=7)
    parser.add_argument("--execute", action="store_true")
    parser.add_argument("--log", type=Path, default=None)
    args = parser.parse_args(argv)
    try:
        summary = clean_directory(args.path, args.older_than_days, args.execute, args.log)
    except (OSError, ValueError) as exc:
        write_log(args.log, str(exc), "ERROR")
        return 1
    print(
        f"{summary['Mode']}: {summary['CandidateCount']} files, "
        f"removed {summary['RemovedCount']}, failed {summary['FailedCount']}."
    )
    return 2 if int(summary["FailedCount"]) else 0


if __name__ == "__main__":
    sys.exit(main())
