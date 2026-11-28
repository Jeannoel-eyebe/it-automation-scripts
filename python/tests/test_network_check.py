from pathlib import Path

from helpdesk_tools.network_check import (
    ALL_CLOSED,
    DNS_FAIL,
    HEALTHY,
    PING_PORTS_CLOSED,
    PORT_OPEN_NO_PING,
    check_hosts,
    diagnose,
    main,
    read_hosts,
)


def test_diagnosis_messages():
    assert diagnose(False, False, [], []) == DNS_FAIL
    assert diagnose(True, True, [443], []) == HEALTHY
    assert diagnose(True, True, [], [3389]) == PING_PORTS_CLOSED
    assert diagnose(True, False, [443], [445]) == PORT_OPEN_NO_PING
    assert diagnose(True, False, [], [443]) == ALL_CLOSED


def test_hosts_file_skips_comments(tmp_path: Path):
    path = tmp_path / "hosts.txt"
    path.write_text("# dc1.corp.example.local\n\n127.0.0.1\nlocalhost\n", encoding="utf-8")
    assert read_hosts(path) == ["127.0.0.1", "localhost"]


def test_checks_use_injected_results(tmp_path: Path):
    results = check_hosts(
        ["pc1.corp.example.local"],
        [443],
        timeout=1,
        log_path=tmp_path / "net.log",
        resolve=lambda _host: ["10.0.0.8"],
        ping=lambda _host, _timeout: False,
        tcp=lambda _host, _port, _timeout: True,
    )
    assert results[0]["DnsOk"] == "True"
    assert results[0]["PingOk"] == "False"
    assert results[0]["Ports"] == "443=open"
    assert results[0]["Diagnosis"] == PORT_OPEN_NO_PING


def test_cli_against_loopback(tmp_path: Path):
    output = tmp_path / "connectivity.csv"
    code = main(["--host", "127.0.0.1", "--port", "9", "--timeout", "1", "--output", str(output)])
    assert code == 0
    text = output.read_text(encoding="utf-8")
    assert "127.0.0.1" in text
    assert "9=closed" in text or "9=open" in text
