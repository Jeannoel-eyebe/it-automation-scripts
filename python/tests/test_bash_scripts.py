import os
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASH = ROOT / "bash"


def run(script: str, args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["bash", str(BASH / script), *args],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
    )


def test_disk_cleanup_refuses_root():
    result = run("disk-cleanup.sh", ["--path", "/"])
    assert result.returncode == 2
    assert "root" in result.stderr.lower()


def test_disk_cleanup_dry_run_and_execute(tmp_path: Path):
    old = tmp_path / "old.tmp"
    new = tmp_path / "new.tmp"
    old.write_text("old", encoding="utf-8")
    new.write_text("new", encoding="utf-8")
    aged = time.time() - (30 * 86400)
    os.utime(old, (aged, aged))

    dry = run("disk-cleanup.sh", ["--path", str(tmp_path), "--older-than-days", "7"])
    assert dry.returncode == 0
    assert "DRY-RUN" in dry.stdout
    assert old.exists()

    executed = run(
        "disk-cleanup.sh",
        ["--path", str(tmp_path), "--older-than-days", "7", "--execute"],
    )
    assert executed.returncode == 0
    assert "Mode=Executed" in executed.stdout
    assert not old.exists()
    assert new.exists()


def test_inventory_csv_header():
    result = run("system-inventory.sh", [])
    assert result.returncode == 0
    assert result.stdout.splitlines()[0].startswith("ComputerName,OsCaption")


def test_network_diagnosis_function():
    script = BASH / "network-troubleshoot.sh"
    result = subprocess.run(
        ["bash", "-c", f'source "{script}"; connectivity_diagnosis 0 0 0 0'],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 0
    assert "does not resolve" in result.stdout


def test_network_loopback(tmp_path: Path):
    output = tmp_path / "net.csv"
    result = run(
        "network-troubleshoot.sh",
        ["--host", "127.0.0.1", "--port", "9", "--timeout", "1", "--output", str(output)],
    )
    assert result.returncode == 0, result.stderr
    text = output.read_text(encoding="utf-8")
    assert "127.0.0.1" in text
    assert "9=" in text


def test_collect_logs_dry_run_and_archive(tmp_path: Path):
    source = tmp_path / "logs"
    output = tmp_path / "out"
    source.mkdir()
    (source / "case.log").write_text("hello", encoding="utf-8")
    dry = run("collect-logs.sh", ["--ticket", "INC0012345", "--source", str(source), "--output-dir", str(output)])
    assert dry.returncode == 0
    assert "DRY-RUN" in dry.stdout
    assert (source / "case.log").exists()

    executed = run(
        "collect-logs.sh",
        ["--ticket", "INC0012345", "--source", str(source), "--output-dir", str(output), "--execute"],
    )
    assert executed.returncode == 0, executed.stderr
    archives = list(output.glob("*.tar.gz"))
    assert len(archives) == 1
    listed = subprocess.run(["tar", "-tzf", str(archives[0])], capture_output=True, text=True, check=False)
    assert "case.log" in listed.stdout
