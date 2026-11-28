"""Small log writer shared by the Python tools."""

from __future__ import annotations

from datetime import datetime, timezone
from pathlib import Path


def write_log(log_path: Path | None, message: str, level: str = "INFO") -> None:
    if level not in {"INFO", "WARN", "ERROR"}:
        raise ValueError(f"Unknown log level: {level}")
    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S")
    line = f"{stamp} [{level}] {message}"
    print(line)
    if log_path is None:
        return
    log_path.parent.mkdir(parents=True, exist_ok=True)
    with log_path.open("a", encoding="utf-8") as handle:
        handle.write(line + "\n")
