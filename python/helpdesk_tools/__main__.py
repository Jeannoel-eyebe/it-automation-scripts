"""Short index of the lab commands."""

from __future__ import annotations


def main() -> int:
    print("Helpdesk lab tools. Run one module:")
    print("  python -m helpdesk_tools.onboarding --csv samples/new-users.csv")
    print("  python -m helpdesk_tools.accounts stale --csv samples/ad-account-export.csv --as-of 2026-11-28")
    print("  python -m helpdesk_tools.accounts actions --csv samples/account-actions.csv")
    print("  python -m helpdesk_tools.inventory --output output/system-inventory.csv")
    print("  python -m helpdesk_tools.network_check --host 127.0.0.1 --port 443")
    print("  python -m helpdesk_tools.disk_cleanup --path /path/to/temp")
    print("  python -m helpdesk_tools.ticket_logs --ticket INC0012345 --source /path/to/logs")
    print("Directory changes are the PowerShell scripts. These commands plan or report.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
