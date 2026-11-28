import zipfile
from pathlib import Path

import pytest

from helpdesk_tools.ticket_logs import collect_logs


def test_bad_ticket_is_rejected(tmp_path: Path):
    with pytest.raises(ValueError, match="INC0012345"):
        collect_logs("TICKET-1", [tmp_path], tmp_path)


def test_dry_run_lists_logs_without_copying(tmp_path: Path):
    source = tmp_path / "source"
    output = tmp_path / "out"
    source.mkdir()
    (source / "app.log").write_text("one", encoding="utf-8")
    (source / "skip.exe").write_text("no", encoding="utf-8")
    manifest = collect_logs("INC0012345", [source], output, execute=False)
    assert len(manifest) == 1
    assert manifest[0]["Mode"] == "DryRun"
    assert list(output.glob("*")) == []
    assert (source / "app.log").exists()


def test_execute_zips_a_copy(tmp_path: Path):
    source = tmp_path / "source"
    output = tmp_path / "out"
    source.mkdir()
    (source / "app.log").write_text("one", encoding="utf-8")
    manifest = collect_logs("INC0012345", [source], output, execute=True)
    archive = Path(manifest[0]["Archive"])
    assert archive.is_file()
    with zipfile.ZipFile(archive) as bundle:
        assert "app.log" in bundle.namelist()
    assert (source / "app.log").read_text(encoding="utf-8") == "one"
