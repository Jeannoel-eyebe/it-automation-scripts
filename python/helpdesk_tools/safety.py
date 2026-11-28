"""Path checks for cleanup tools.

A drive root, a home directory, and a short list of system directories are
refused. Temp folders such as /tmp and /var/tmp are allowed.
"""

from __future__ import annotations

from pathlib import Path

EXACT_DENY = {
    "/etc",
    "/usr",
    "/bin",
    "/sbin",
    "/lib",
    "/lib64",
    "/boot",
    "/home",
    "/root",
    "/var",
    "/sys",
    "/proc",
    "/dev",
    "/opt",
    "/system",
    "/applications",
    "/users",
}

PROTECTED_ROOT_CHILDREN = EXACT_DENY | {
    "/windows",
    "/program files",
    "/program files (x86)",
    "/programdata",
    "/system volume information",
    "/$recycle.bin",
}


def safe_cleanup_path(path: Path) -> Path:
    candidate = Path(path)
    if candidate.is_symlink():
        raise ValueError(f"Refusing to clean a symbolic link: {candidate}")
    try:
        resolved = candidate.resolve(strict=True)
    except FileNotFoundError as exc:
        raise ValueError(f"Cleanup path does not exist or is not a directory: {candidate}") from exc
    if not resolved.is_dir():
        raise ValueError(f"Cleanup path is not a directory: {resolved}")
    if resolved.parent == resolved:
        raise ValueError(f"Refusing to clean a filesystem root ({resolved}).")

    home = Path.home().resolve()
    if resolved == home:
        raise ValueError(f"Refusing to clean the home directory itself ({resolved}).")

    normalized = resolved.as_posix().rstrip("/")
    if normalized.lower() in EXACT_DENY:
        raise ValueError(f"Refusing to clean a protected directory ({resolved}).")

    parent = resolved.parent
    if parent.parent == parent:
        leaf = "/" + resolved.name.lower()
        if leaf in PROTECTED_ROOT_CHILDREN:
            raise ValueError(f"Refusing to clean a protected directory ({resolved}).")

    return resolved
