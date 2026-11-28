# Helpdesk lab scripts

[![CI](https://github.com/Jeannoel-eyebe/it-automation-scripts/actions/workflows/ci.yml/badge.svg)](https://github.com/Jeannoel-eyebe/it-automation-scripts/actions/workflows/ci.yml)

Personal portfolio project for Tier 1 and Tier 2 helpdesk work: CSV-driven account changes, disk cleanup, a local inventory, a short connectivity check, a stale-account report, and log collection for a ticket.

I am Jean Noel Eyebe. I have an MS in Cybersecurity, (ISC)² CC, and the Cisco Certified PC Technician certification, plus about two years of IT support, including ServiceNow ticketing. I wrote these scripts to practice that work in a lab.

This repository is not a production toolkit. I have not deployed it at an employer. There are no production metrics here. The only status badge is the GitHub Actions run for this repo. Sample people, ticket numbers, and the domain `corp.example.local` are fictional. The repo does not contain passwords or other secrets.

## Skills this shows

- PowerShell 7 scripts with comment-based help, validated parameters, errors, and logs
- Safe defaults: directory changes and file deletion are a dry run until you pass `-Execute`, and `-WhatIf` still works
- Active Directory user creation, unlock, password reset, enable, and disable through the RSAT module, gated so the dry run works without it
- The same CSV checks in Python, so a plan can be reviewed on a machine that is not domain-joined
- Bash tools for Linux hosts: cleanup, inventory, connectivity, and log collection
- A connectivity check with a cap of 100 hosts and 10 ports, plus a plain-language next step
- A stale-account report a technician can review before anyone is disabled
- Pester, pytest, PSScriptAnalyzer, ShellCheck, and GitHub Actions

## Safety

| Action | Default | How to apply it |
| --- | --- | --- |
| Create AD users | Plan only | `-Execute` on a management host with RSAT |
| Unlock, reset, enable, disable | Plan only | `-Execute` on a management host with RSAT |
| Delete aged files | List only | `-Execute` or `--execute` |
| Collect ticket logs | List only | `-Execute` or `--execute` |
| Inventory, connectivity, stale-account report | Read-only | No apply switch |

Temporary passwords are written to `-SecretPath` and are not written to the log. Delete that file after you deliver the passwords through an approved channel. A failed create can leave a partial account if Active Directory accepted the user and a later step failed. Read the Error column before you run the file again.

Do not point disk cleanup at a drive root, a home directory, or a system directory such as `/etc` or `C:\Windows`. The scripts refuse those paths. `/tmp` and a user's temp folder are allowed.

The network check is for a host you already have a ticket for. It is not a scanner.

## Requirements

- PowerShell 7 or newer for the `powershell/` scripts
- RSAT (Active Directory module) only for `-Execute` against a lab domain such as `corp.example.local`
- Python 3.10 or newer. The Python tools use the standard library
- Bash 4 or newer, plus `df`, `find`, `ping`, `getent`, and `tar`, for the shell scripts
- For local tests: [Pester 5.7](https://pester.dev/), PSScriptAnalyzer, pytest, and ShellCheck

## Layout

```text
bash/                 Linux cleanup, inventory, connectivity, and log collection
powershell/           Scripts a technician runs, plus the HelpdeskTools module
powershell/src/       Functions behind those scripts
python/helpdesk_tools/  Cross-platform checks and CSV plans
python/tests/         pytest
samples/              Fictional CSVs and a hosts file
tests/powershell/     Pester
.github/workflows/    PSScriptAnalyzer, Pester, pytest, and ShellCheck
```

Generated logs, plans, archives, and secret files are gitignored (`logs/`, `output/`, `*password*.csv`).

## PowerShell

Run these from the repository root with `pwsh`. Add `-Verbose` when you want the extra stream. Each script has comment-based help: `Get-Help ./powershell/New-UserOnboarding.ps1 -Full`.

### New users

`samples/new-users.csv` has four fictional users. A blank `SamAccountName` becomes `firstname.lastname` in lowercase, with punctuation removed (`Marie-Claire Ngo` becomes `marieclaire.ngo`). The UPN suffix defaults to `corp.example.local`.

```powershell
pwsh -File ./powershell/New-UserOnboarding.ps1 -CsvPath ./samples/new-users.csv
```

That writes `output/onboarding-plan.csv` and does not contact Active Directory.

```powershell
pwsh -File ./powershell/New-UserOnboarding.ps1 -CsvPath ./samples/new-users.csv -Execute -WhatIf
pwsh -File ./powershell/New-UserOnboarding.ps1 -CsvPath ./samples/new-users.csv -Execute
```

`-Execute` requires the ActiveDirectory module. It creates the user, sets the manager and groups when those columns are filled, forces a password change at next logon, and writes one-time passwords to `-SecretPath` (default `output/onboarding-passwords.csv`).

Required columns: `FirstName`, `LastName`, `Department`, `Title`, `OU`.
Optional columns: `SamAccountName`, `ManagerSam`, `Groups` (semicolon-separated), `Enabled`, `Email`.

### Account maintenance

```powershell
pwsh -File ./powershell/Invoke-AccountMaintenance.ps1 -CsvPath ./samples/account-actions.csv
pwsh -File ./powershell/Invoke-AccountMaintenance.ps1 -CsvPath ./samples/account-actions.csv -Execute
```

`Action` must be `Unlock`, `ResetPassword`, `Enable`, or `Disable`. Resets land in `-SecretPath` and require a change at next logon.

### Disk cleanup

```powershell
pwsh -File ./powershell/Clear-TempFile.ps1 -Path $env:TEMP -OlderThanDays 7
pwsh -File ./powershell/Clear-TempFile.ps1 -Path C:\Temp\ticket-scratch -OlderThanDays 14 -Execute
```

Only files older than the cutoff are in scope. Empty directories are left in place. Symbolic links are not followed.

### Inventory

```powershell
pwsh -File ./powershell/Get-SystemInventory.ps1 -OutputPath ./output/system-inventory.csv
```

One CSV row: computer name, OS, architecture, processors, memory, filesystem free space, and non-loopback IPv4 addresses. On Windows it uses CIM when that is available. On Linux it reads `/etc/os-release` and `/proc/meminfo`.

### Connectivity

```powershell
pwsh -File ./powershell/Test-HelpdeskConnectivity.ps1 -HostsFile ./samples/hosts.txt -Port 443 -TimeoutSeconds 2
pwsh -File ./powershell/Test-HelpdeskConnectivity.ps1 -ComputerName 127.0.0.1 -Port 443,445,3389
```

For each host the script resolves DNS, sends one ping, and tries the ports you name (default 443, 445, 3389). The Diagnosis column is a next step, not just a pass/fail. Hosts files ignore blank lines and `#` comments. One host per line.

### Stale accounts

```powershell
pwsh -File ./powershell/Get-StaleAccountReport.ps1 -CsvPath ./samples/ad-account-export.csv -AsOf 2026-11-28
```

This does not disable anyone. With `-InactiveDays 90` (the default), an enabled account is reported when:

- it never logged on and was created at least 90 days before `-AsOf`
- the last logon is at least 90 days before `-AsOf` (day 90 counts)
- the password was never set, or was last set at least 90 days before `-AsOf`

Disabled accounts are listed so they can be reviewed before anyone deletes them. Dates can be `yyyy-MM-dd`, `yyyy-MM-dd HH:mm:ss`, or `M/d/yyyy`.

### Ticket logs

```powershell
pwsh -File ./powershell/Export-TicketLog.ps1 -TicketNumber INC0012345 -SourcePath C:\Temp\case
pwsh -File ./powershell/Export-TicketLog.ps1 -TicketNumber INC0012345 -SourcePath C:\Temp\case -Execute
```

The ticket id must look like `INC0012345`, `REQ0001234`, `RITM0001234`, or `CHG0001234`, which is a common helpdesk format. The script keeps the newest `.log`, `.txt`, `.csv`, `.evtx`, and `.xml` files, skips anything over `-MaxFileSizeMB` (default 25), and copies rather than moves. `-Execute` writes a folder, `manifest.csv`, and a zip. It does not read the Windows event log directly. Export the events you need first, or point it at files you already collected.

## Python

Set `PYTHONPATH=python`, or run from a shell where that is already set. These commands plan and report. They do not change Active Directory.

```bash
export PYTHONPATH=python
python -m helpdesk_tools.onboarding --csv samples/new-users.csv
python -m helpdesk_tools.accounts actions --csv samples/account-actions.csv
python -m helpdesk_tools.accounts stale --csv samples/ad-account-export.csv --as-of 2026-11-28
python -m helpdesk_tools.inventory --output output/system-inventory.csv
python -m helpdesk_tools.network_check --host 127.0.0.1 --port 443 --timeout 2
python -m helpdesk_tools.disk_cleanup --path /path/to/scratch --older-than-days 7
python -m helpdesk_tools.disk_cleanup --path /path/to/scratch --execute
python -m helpdesk_tools.ticket_logs --ticket INC0012345 --source /path/to/logs
python -m helpdesk_tools.ticket_logs --ticket INC0012345 --source /path/to/logs --execute
```

`python -m helpdesk_tools` prints the same list.

## Bash

```bash
bash bash/disk-cleanup.sh --path /path/to/scratch --older-than-days 7
bash bash/disk-cleanup.sh --path /path/to/scratch --older-than-days 7 --execute
bash bash/system-inventory.sh --output output/system-inventory.csv
bash bash/network-troubleshoot.sh --hosts-file samples/hosts.txt --port 443 --timeout 2
bash bash/collect-logs.sh --ticket INC0012345 --source /path/to/logs
bash bash/collect-logs.sh --ticket INC0012345 --source /path/to/logs --execute
```

`system-inventory.sh` is for Linux. `collect-logs.sh` writes a `.tar.gz`. The PowerShell and Python collectors write a `.zip`.

## Tests

```powershell
Install-Module Pester -RequiredVersion 5.7.1 -Scope CurrentUser -Force
Install-Module PSScriptAnalyzer -Scope CurrentUser -Force
Invoke-ScriptAnalyzer -Path ./powershell -Recurse -Settings ./powershell/PSScriptAnalyzerSettings.psd1 -Severity Warning,Error
Invoke-Pester ./tests/powershell
```

```bash
python -m pip install -r requirements-dev.txt
python -m pytest
shellcheck bash/*.sh
```

Pester covers validation, the dry run, path refusals, diagnosis text, and the `-Execute` path through a stand-in directory command so CI does not need a domain controller. The scripts you run do not expose that test hook. The real `-Execute` path calls `New-ADUser`, `Unlock-ADAccount`, `Set-ADAccountPassword`, `Enable-ADAccount`, and `Disable-ADAccount`, and it stops with a clear error when RSAT is missing.

GitHub Actions runs those three checks on every push to `main` and on pull requests.

## Sample data

| File | What it is |
| --- | --- |
| `samples/new-users.csv` | Four fictional hires in `OU=Users,OU=Lab,DC=corp,DC=example,DC=local` |
| `samples/account-actions.csv` | Unlock, reset, enable, and disable rows for those same names |
| `samples/ad-account-export.csv` | A fake directory export. As of 2026-11-28, five of the eight accounts are reported |
| `samples/hosts.txt` | `127.0.0.1` and `localhost`, plus a commented fictional domain controller |

## License

MIT. See [LICENSE](LICENSE).
