import os
import time
from pathlib import Path

import pytest

from helpdesk_tools.disk_cleanup import clean_directory
from helpdesk_tools.safety import safe_cleanup_path


def test_root_and_home_are_refused():
    with pytest.raises(ValueError, match="root"):
        safe_cleanup_path(Path("/"))
    with pytest.raises(ValueError, match="home"):
        safe_cleanup_path(Path.home())


def test_private_directory_is_allowed(tmp_path: Path):
    assert safe_cleanup_path(tmp_path) == tmp_path.resolve()


def _age(path: Path, days: int) -> None:
    when = time.time() - (days * 86400)
    os.utime(path, (when, when))


def test_dry_run_keeps_files(tmp_path: Path):
    old = tmp_path / "old.tmp"
    new = tmp_path / "new.tmp"
    old.write_text("old", encoding="utf-8")
    new.write_text("new", encoding="utf-8")
    _age(old, 30)
    summary = clean_directory(tmp_path, older_than_days=7, execute=False)
    assert summary["Mode"] == "DryRun"
    assert summary["CandidateCount"] == 1
    assert old.exists()
    assert new.exists()


def test_execute_deletes_only_aged_files(tmp_path: Path):
    old = tmp_path / "old.tmp"
    new = tmp_path / "new.tmp"
    old.write_text("old", encoding="utf-8")
    new.write_text("new", encoding="utf-8")
    _age(old, 30)
    summary = clean_directory(tmp_path, older_than_days=7, execute=True)
    assert summary["Mode"] == "Executed"
    assert summary["RemovedCount"] == 1
    assert not old.exists()
    assert new.exists()
