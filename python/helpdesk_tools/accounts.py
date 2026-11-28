"""Stale-account reports and account-action plans from CSV exports.

Neither command changes a directory. Use the PowerShell maintenance script
when a reviewed change should actually be applied.
"""

from __future__ import annotations

import argparse
import csv
import re
import sys
from datetime import date, datetime
from pathlib import Path

from .logutil import write_log

SAM_RE = re.compile(r"^[a-z][a-z0-9.-]{1,19}$")
ACTIONS = {
    "unlock": "Unlock",
    "resetpassword": "ResetPassword",
    "enable": "Enable",
    "disable": "Disable",
}
STALE_FIELDS = (
    "SamAccountName",
    "Enabled",
    "Department",
    "LastLogonDate",
    "DaysSinceLogon",
    "PasswordLastSet",
    "DaysSincePasswordSet",
    "Reason",
    "RecommendedAction",
)


def parse_bool(value: str, default: bool) -> bool:
    text = (value or "").strip().lower()
    if not text:
        return default
    if text in {"true", "yes", "1", "enabled"}:
        return True
    if text in {"false", "no", "0", "disabled"}:
        return False
    raise ValueError(f"Expected a true/false value, got {value!r}.")


def parse_date(value: str, label: str) -> date | None:
    text = (value or "").strip()
    if not text:
        return None
    for fmt in ("%Y-%m-%d", "%Y-%m-%dT%H:%M:%S", "%Y-%m-%d %H:%M:%S", "%m/%d/%Y"):
        try:
            return datetime.strptime(text, fmt).date()
        except ValueError:
            continue
    match = re.fullmatch(r"(\d{1,2})/(\d{1,2})/(\d{4})", text)
    if match:
        month, day, year = (int(part) for part in match.groups())
        try:
            return date(year, month, day)
        except ValueError:
            pass
    raise ValueError(f"Could not parse {label} date {value!r}. Use yyyy-MM-dd.")


def _read_rows(csv_path: Path, required: tuple[str, ...]) -> list[dict[str, str]]:
    with csv_path.open(newline="", encoding="utf-8-sig") as handle:
        reader = csv.DictReader(handle)
        if reader.fieldnames is None:
            raise ValueError(f"CSV file is empty: {csv_path}")
        missing = [column for column in required if column not in reader.fieldnames]
        if missing:
            raise ValueError(f"CSV is missing required columns: {', '.join(missing)}. File: {csv_path}")
        rows = [{key: (value or "") for key, value in row.items()} for row in reader]
    if not rows:
        raise ValueError(f"CSV has no data rows: {csv_path}")
    return rows


def plan_account_actions(csv_path: Path) -> list[dict[str, str]]:
    rows = _read_rows(csv_path, ("SamAccountName", "Action"))
    problems: list[str] = []
    actions: list[dict[str, str]] = []
    for offset, row in enumerate(rows, start=2):
        sam = row.get("SamAccountName", "").strip().lower()
        action_text = row.get("Action", "").strip()
        if not sam and not action_text:
            problems.append(f"Row {offset}: the row is blank.")
            continue
        if not SAM_RE.fullmatch(sam):
            problems.append(
                f"Row {offset}: SamAccountName '{sam}' must be 2-20 characters, start with a letter, "
                "and use only lowercase letters, digits, periods, or hyphens."
            )
            continue
        canonical = ACTIONS.get(action_text.lower())
        if canonical is None:
            problems.append(f"Row {offset}: Action '{action_text}' must be Unlock, ResetPassword, Enable, or Disable.")
            continue
        actions.append({"RowNumber": str(offset), "SamAccountName": sam, "Action": canonical, "Mode": "DryRun", "Error": ""})

    seen: dict[str, str] = {}
    for action in actions:
        key = f"{action['SamAccountName']}|{action['Action']}"
        if key in seen:
            problems.append(
                f"Duplicate action {action['Action']} for '{action['SamAccountName']}' "
                f"on rows {seen[key]} and {action['RowNumber']}."
            )
        else:
            seen[key] = action["RowNumber"]
    if problems:
        raise ValueError("Account CSV failed validation:\n" + "\n".join(problems))
    for action in actions:
        action.pop("RowNumber", None)
    return actions


def stale_account_report(csv_path: Path, inactive_days: int = 90, as_of: date | None = None) -> list[dict[str, str]]:
    if inactive_days < 1 or inactive_days > 3650:
        raise ValueError("Inactive days must be from 1 to 3650.")
    report_day = as_of or date.today()
    rows = _read_rows(csv_path, ("SamAccountName", "Enabled", "LastLogonDate", "WhenCreated", "PasswordLastSet"))
    problems: list[str] = []
    findings: list[dict[str, str]] = []
    for offset, row in enumerate(rows, start=2):
        try:
            finding = _classify_row(row, offset, report_day, inactive_days)
        except ValueError as exc:
            problems.append(str(exc))
            continue
        if finding is not None:
            findings.append(finding)
    if problems:
        raise ValueError("Stale-account CSV failed validation:\n" + "\n".join(problems))
    return findings


def _classify_row(row: dict[str, str], row_number: int, as_of: date, inactive_days: int) -> dict[str, str] | None:
    sam = row.get("SamAccountName", "").strip().lower()
    if not SAM_RE.fullmatch(sam):
        raise ValueError(f"Row {row_number}: SamAccountName '{sam}' is not valid.")
    try:
        enabled = parse_bool(row.get("Enabled", ""), default=False)
    except ValueError as exc:
        raise ValueError(f"Row {row_number}: {exc}") from exc
    last_logon = parse_date(row.get("LastLogonDate", ""), f"LastLogonDate on row {row_number}")
    created = parse_date(row.get("WhenCreated", ""), f"WhenCreated on row {row_number}")
    password_set = parse_date(row.get("PasswordLastSet", ""), f"PasswordLastSet on row {row_number}")
    if created is None:
        raise ValueError(f"Row {row_number}: WhenCreated is required.")
    latest_allowed = date.fromordinal(as_of.toordinal() + 1)
    for candidate in (last_logon, created, password_set):
        if candidate is not None and candidate > latest_allowed:
            raise ValueError(f"Row {row_number}: a date is after the report date {as_of.isoformat()}.")

    reasons: list[str] = []
    days_since_logon: int | None = None
    days_since_password: int | None = None
    if not enabled:
        reasons.append("Disabled")
    if last_logon is None:
        if (as_of - created).days >= inactive_days:
            reasons.append("NeverLoggedOn")
    else:
        days_since_logon = (as_of - last_logon).days
        if days_since_logon >= inactive_days:
            reasons.append("Inactive")
    if password_set is None:
        if enabled:
            reasons.append("PasswordNeverSet")
    else:
        days_since_password = (as_of - password_set).days
        if enabled and days_since_password >= inactive_days:
            reasons.append("PasswordAge")
    if not reasons:
        return None

    action = "Review the account with the manager."
    if "Disabled" in reasons:
        action = "Leave the account disabled. Confirm with the manager before deleting it."
    elif "NeverLoggedOn" in reasons:
        action = "Confirm the person still needs the account before they start."
    elif "Inactive" in reasons:
        action = "Confirm with the manager, then disable the account if it is unused."
    elif "PasswordAge" in reasons or "PasswordNeverSet" in reasons:
        action = "Have the user change the password, or reset it and require a change at next logon."

    return {
        "SamAccountName": sam,
        "Enabled": str(enabled),
        "Department": (row.get("Department") or "").strip(),
        "LastLogonDate": "" if last_logon is None else last_logon.isoformat(),
        "DaysSinceLogon": "" if days_since_logon is None else str(days_since_logon),
        "PasswordLastSet": "" if password_set is None else password_set.isoformat(),
        "DaysSincePasswordSet": "" if days_since_password is None else str(days_since_password),
        "Reason": ";".join(reasons),
        "RecommendedAction": action,
    }


def _write_csv(path: Path, fieldnames: list[str], rows: list[dict[str, str]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Plan account actions or report stale accounts.")
    subparsers = parser.add_subparsers(dest="command", required=True)

    actions = subparsers.add_parser("actions", help="Validate an unlock/reset/enable/disable CSV.")
    actions.add_argument("--csv", required=True, type=Path, dest="csv_path")
    actions.add_argument("--output", type=Path, default=Path("output/account-actions-plan.csv"))
    actions.add_argument("--log", type=Path, default=None)

    stale = subparsers.add_parser("stale", help="Report stale accounts from an export.")
    stale.add_argument("--csv", required=True, type=Path, dest="csv_path")
    stale.add_argument("--inactive-days", type=int, default=90)
    stale.add_argument("--as-of", default="")
    stale.add_argument("--output", type=Path, default=Path("output/stale-accounts.csv"))
    stale.add_argument("--log", type=Path, default=None)

    args = parser.parse_args(argv)
    try:
        if args.command == "actions":
            rows = plan_account_actions(args.csv_path)
            _write_csv(args.output, ["SamAccountName", "Action", "Mode", "Error"], rows)
            write_log(args.log, f"DRY-RUN account plan wrote {len(rows)} rows to {args.output}.")
            print(f"Wrote {len(rows)} rows to {args.output}")
            return 0
        report_day = date.today() if not args.as_of else parse_date(args.as_of, "as-of")
        if report_day is None:
            raise ValueError("--as-of is required when provided as an empty value.")
        findings = stale_account_report(args.csv_path, args.inactive_days, report_day)
        _write_csv(args.output, list(STALE_FIELDS), findings)
        write_log(
            args.log,
            f"Stale-account report as of {report_day.isoformat()} wrote {len(findings)} rows to {args.output}.",
        )
        print(f"Wrote {len(findings)} findings to {args.output}")
        return 0
    except (OSError, ValueError) as exc:
        write_log(getattr(args, "log", None), str(exc), "ERROR")
        return 1


if __name__ == "__main__":
    sys.exit(main())
