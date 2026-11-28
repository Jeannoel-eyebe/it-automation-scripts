"""Validate a new-user CSV and write a provisioning plan.

This does not create directory accounts. New-UserOnboarding.ps1 is the
lab tool that can apply the same file with -Execute.
"""

from __future__ import annotations

import argparse
import csv
import re
import sys
import unicodedata
from pathlib import Path

from .logutil import write_log

SAM_RE = re.compile(r"^[a-z][a-z0-9.-]{1,19}$")
OU_RE = re.compile(r"(?i)^(OU|CN)=[^;]+(,\s*DC=[A-Za-z0-9-]+)+$")
EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
SUFFIX_RE = re.compile(
    r"^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$"
)
GROUP_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 ._()\-]{0,63}$")
TEXT_RE = re.compile(r"^[\w .,&()'/+\-]{1,80}$", re.UNICODE)
REQUIRED = ("FirstName", "LastName", "Department", "Title", "OU")


def _valid_name(value: str) -> bool:
    if not value or len(value) > 50:
        return False
    if not value[0].isalpha():
        return False
    for char in value:
        if char.isalpha() or char in " .'-":
            continue
        if unicodedata.category(char).startswith("M"):
            continue
        return False
    return True


def sam_from_name(given_name: str, surname: str) -> str:
    given = re.sub(r"[^a-z0-9]", "", given_name.lower())
    family = re.sub(r"[^a-z0-9]", "", surname.lower())
    if not given or not family:
        raise ValueError(
            f"Could not generate a SamAccountName from '{given_name} {surname}'. "
            "Provide SamAccountName explicitly."
        )
    sam = f"{given}.{family}"
    if len(sam) > 20:
        sam = sam[:20].rstrip(".")
    if not SAM_RE.fullmatch(sam):
        raise ValueError(f"Generated SamAccountName '{sam}' is not valid. Provide SamAccountName explicitly.")
    return sam


def _parse_bool(value: str, default: bool = True) -> bool:
    text = value.strip().lower()
    if not text:
        return default
    if text in {"true", "yes", "1", "enabled"}:
        return True
    if text in {"false", "no", "0", "disabled"}:
        return False
    raise ValueError(f"Expected a true/false Enabled value, got {value!r}.")


def build_plan(csv_path: Path, upn_suffix: str = "corp.example.local") -> list[dict[str, str]]:
    if not SUFFIX_RE.fullmatch(upn_suffix):
        raise ValueError(f"Upn suffix '{upn_suffix}' must look like a DNS name, for example corp.example.local.")
    with csv_path.open(newline="", encoding="utf-8-sig") as handle:
        reader = csv.DictReader(handle)
        if reader.fieldnames is None:
            raise ValueError(f"CSV file is empty: {csv_path}")
        missing = [column for column in REQUIRED if column not in reader.fieldnames]
        if missing:
            raise ValueError(f"CSV is missing required columns: {', '.join(missing)}. File: {csv_path}")
        raw_rows = list(reader)
    if not raw_rows:
        raise ValueError(f"CSV has no data rows: {csv_path}")

    problems: list[str] = []
    users: list[dict[str, str]] = []
    for offset, row in enumerate(raw_rows, start=2):
        try:
            users.append(_convert_row(row, offset, upn_suffix))
        except ValueError as exc:
            problems.append(str(exc))

    seen: dict[str, int] = {}
    for user in users:
        sam = user["SamAccountName"]
        if sam in seen:
            problems.append(f"Duplicate SamAccountName '{sam}' on rows {seen[sam]} and {user['RowNumber']}.")
        else:
            seen[sam] = int(user["RowNumber"])
    if problems:
        raise ValueError("Onboarding CSV failed validation:\n" + "\n".join(problems))
    for user in users:
        user.pop("RowNumber", None)
    return users


def _convert_row(row: dict[str, str | None], row_number: int, upn_suffix: str) -> dict[str, str]:
    def value(name: str) -> str:
        raw = row.get(name) or ""
        return raw.strip()

    given = value("FirstName")
    surname = value("LastName")
    if not given and not surname:
        raise ValueError(f"Row {row_number}: the row is blank.")
    if not _valid_name(given):
        raise ValueError(
            f"Row {row_number}: FirstName {given!r} must start with a letter and use only "
            "letters, spaces, hyphens, apostrophes, or periods."
        )
    if not _valid_name(surname):
        raise ValueError(
            f"Row {row_number}: LastName {surname!r} must start with a letter and use only "
            "letters, spaces, hyphens, apostrophes, or periods."
        )
    sam = value("SamAccountName").lower()
    if not sam:
        sam = sam_from_name(given, surname)
    elif not SAM_RE.fullmatch(sam):
        raise ValueError(
            f"Row {row_number}: SamAccountName '{sam}' must be 2-20 characters, start with a letter, "
            "and use only lowercase letters, digits, periods, or hyphens."
        )
    manager = value("ManagerSam").lower()
    if manager and not SAM_RE.fullmatch(manager):
        raise ValueError(f"Row {row_number}: ManagerSam '{manager}' is not a valid SamAccountName.")
    department = value("Department")
    title = value("Title")
    if not TEXT_RE.fullmatch(department):
        raise ValueError(f"Row {row_number}: Department is required and contains unsupported characters.")
    if not TEXT_RE.fullmatch(title):
        raise ValueError(f"Row {row_number}: Title is required and contains unsupported characters.")
    organizational_unit = value("OU")
    if not OU_RE.fullmatch(organizational_unit):
        raise ValueError(f"Row {row_number}: OU must look like OU=Users,OU=Lab,DC=corp,DC=example,DC=local.")
    groups: list[str] = []
    for group in value("Groups").split(";"):
        group = group.strip()
        if not group:
            continue
        if not GROUP_RE.fullmatch(group):
            raise ValueError(f"Row {row_number}: group name '{group}' has unsupported characters.")
        groups.append(group)
    enabled = _parse_bool(value("Enabled"), default=True)
    email = value("Email")
    if not email:
        email = f"{sam}@{upn_suffix}"
    elif not EMAIL_RE.fullmatch(email):
        raise ValueError(f"Row {row_number}: Email '{email}' is not a valid address.")
    return {
        "RowNumber": str(row_number),
        "SamAccountName": sam,
        "UserPrincipalName": f"{sam}@{upn_suffix}",
        "DisplayName": f"{given} {surname}",
        "GivenName": given,
        "Surname": surname,
        "Department": department,
        "Title": title,
        "ManagerSam": manager,
        "OrganizationalUnit": organizational_unit,
        "Groups": ";".join(groups),
        "Enabled": str(enabled),
        "EmailAddress": email,
        "ChangePasswordAtLogon": "True",
        "Mode": "DryRun",
        "Error": "",
    }


def write_plan(rows: list[dict[str, str]], output: Path) -> None:
    output.parent.mkdir(parents=True, exist_ok=True)
    fieldnames = [
        "SamAccountName",
        "UserPrincipalName",
        "DisplayName",
        "GivenName",
        "Surname",
        "Department",
        "Title",
        "ManagerSam",
        "OrganizationalUnit",
        "Groups",
        "Enabled",
        "EmailAddress",
        "ChangePasswordAtLogon",
        "Mode",
        "Error",
    ]
    with output.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Validate a new-user CSV and write a dry-run plan.")
    parser.add_argument("--csv", required=True, type=Path, dest="csv_path")
    parser.add_argument("--upn-suffix", default="corp.example.local")
    parser.add_argument("--output", type=Path, default=Path("output/onboarding-plan.csv"))
    parser.add_argument("--log", type=Path, default=None)
    args = parser.parse_args(argv)
    try:
        rows = build_plan(args.csv_path, args.upn_suffix)
    except (OSError, ValueError) as exc:
        write_log(args.log, str(exc), "ERROR")
        return 1
    write_plan(rows, args.output)
    write_log(args.log, f"DRY-RUN onboarding plan wrote {len(rows)} rows to {args.output}.")
    print(f"Wrote {len(rows)} rows to {args.output}")
    print("This plan does not create accounts. Apply it with powershell/New-UserOnboarding.ps1 -Execute on a lab host.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
