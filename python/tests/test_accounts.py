from datetime import date
from pathlib import Path

import pytest

from helpdesk_tools.accounts import main, plan_account_actions, stale_account_report

ROOT = Path(__file__).resolve().parents[2]
AS_OF = date(2026, 11, 28)


def test_sample_stale_report_matches_the_lab_rules():
    findings = stale_account_report(ROOT / "samples" / "ad-account-export.csv", 90, AS_OF)
    assert [row["SamAccountName"] for row in findings] == [
        "ben.carter",
        "chen.wei",
        "dana.okoye",
        "gabriel.rossi",
        "hana.berg",
    ]
    by_sam = {row["SamAccountName"]: row for row in findings}
    assert by_sam["ben.carter"]["Reason"] == "Inactive;PasswordAge"
    assert "disable the account" in by_sam["ben.carter"]["RecommendedAction"]
    assert by_sam["chen.wei"]["Reason"] == "NeverLoggedOn;PasswordAge"
    assert by_sam["dana.okoye"]["Reason"] == "Disabled;Inactive"
    assert by_sam["hana.berg"]["Reason"] == "PasswordNeverSet"


def test_threshold_day_is_stale(tmp_path: Path):
    stale_day = date(2026, 11, 28).fromordinal(AS_OF.toordinal() - 90).isoformat()
    fresh_day = date(2026, 11, 28).fromordinal(AS_OF.toordinal() - 89).isoformat()
    csv_path = tmp_path / "accounts.csv"
    csv_path.write_text(
        "SamAccountName,Enabled,LastLogonDate,WhenCreated,PasswordLastSet\n"
        f"stale.user,true,{stale_day},2024-01-01,{AS_OF.isoformat()}\n"
        f"fresh.user,true,{fresh_day},2024-01-01,{AS_OF.isoformat()}\n",
        encoding="utf-8",
    )
    findings = stale_account_report(csv_path, 90, AS_OF)
    assert [row["SamAccountName"] for row in findings] == ["stale.user"]
    assert findings[0]["DaysSinceLogon"] == "90"


def test_account_actions_stay_a_dry_run():
    actions = plan_account_actions(ROOT / "samples" / "account-actions.csv")
    assert [row["Action"] for row in actions] == ["Unlock", "ResetPassword", "Enable", "Disable"]
    assert {row["Mode"] for row in actions} == {"DryRun"}


def test_unknown_action_is_rejected(tmp_path: Path):
    csv_path = tmp_path / "actions.csv"
    csv_path.write_text("SamAccountName,Action\namina.diallo,Delete\n", encoding="utf-8")
    with pytest.raises(ValueError, match="Action"):
        plan_account_actions(csv_path)


def test_stale_cli(tmp_path: Path):
    output = tmp_path / "stale.csv"
    code = main(
        [
            "stale",
            "--csv",
            str(ROOT / "samples" / "ad-account-export.csv"),
            "--as-of",
            "2026-11-28",
            "--output",
            str(output),
        ]
    )
    assert code == 0
    assert "ben.carter" in output.read_text(encoding="utf-8")
    assert "amina.diallo" not in output.read_text(encoding="utf-8")
