from pathlib import Path

import pytest

from helpdesk_tools.onboarding import build_plan, main, sam_from_name

ROOT = Path(__file__).resolve().parents[2]
SAMPLE = ROOT / "samples" / "new-users.csv"


def test_sample_plan_is_a_dry_run():
    plan = build_plan(SAMPLE)
    assert [row["SamAccountName"] for row in plan] == [
        "amina.diallo",
        "ben.carter",
        "marieclaire.ngo",
        "owen.brooks",
    ]
    assert {row["Mode"] for row in plan} == {"DryRun"}
    assert plan[2]["UserPrincipalName"] == "marieclaire.ngo@corp.example.local"
    assert plan[3]["Enabled"] == "False"


def test_generated_sam_drops_punctuation():
    assert sam_from_name("Marie-Claire", "Ngo") == "marieclaire.ngo"


def test_duplicate_sam_is_rejected(tmp_path: Path):
    csv_path = tmp_path / "users.csv"
    csv_path.write_text(
        "FirstName,LastName,SamAccountName,Department,Title,OU\n"
        'Amina,Diallo,amina.diallo,Support,Tech,"OU=Users,DC=corp,DC=example,DC=local"\n'
        'Ben,Carter,amina.diallo,Support,Tech,"OU=Users,DC=corp,DC=example,DC=local"\n',
        encoding="utf-8",
    )
    with pytest.raises(ValueError, match="Duplicate SamAccountName"):
        build_plan(csv_path)


def test_cli_writes_a_plan(tmp_path: Path):
    output = tmp_path / "plan.csv"
    assert main(["--csv", str(SAMPLE), "--output", str(output)]) == 0
    assert "marieclaire.ngo" in output.read_text(encoding="utf-8")
