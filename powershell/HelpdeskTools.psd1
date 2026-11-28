@{
    RootModule        = 'HelpdeskTools.psm1'
    ModuleVersion     = '1.0.0'
    GUID              = 'badcfc3a-29e8-43e2-99f7-60835f3c3685'
    Author            = 'Jean Noel Eyebe'
    CompanyName       = 'Personal portfolio'
    Copyright         = '(c) 2026 Jean Noel Eyebe. MIT License.'
    Description       = 'Personal lab helpers for helpdesk and sysadmin scripts. This module is not a production tool and is not connected to an employer directory.'
    PowerShellVersion = '7.0'
    FunctionsToExport = @(
        'Write-HelpdeskLog'
        'Write-HelpdeskCsv'
        'Get-SafeCleanupPath'
        'New-TemporaryPassword'
        'Get-SamAccountName'
        'Invoke-UserOnboarding'
        'Invoke-AccountMaintenance'
        'Clear-TempFile'
        'Get-SystemInventory'
        'Get-ConnectivityDiagnosis'
        'Get-HelpdeskHostList'
        'Test-HelpdeskConnectivity'
        'Get-StaleAccountReport'
        'Export-TicketLog'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{
        PSData = @{
            Tags       = @('Helpdesk', 'Lab', 'Portfolio')
            LicenseUri = 'https://github.com/Jeannoel-eyebe/it-automation-scripts/blob/main/LICENSE'
            ProjectUri = 'https://github.com/Jeannoel-eyebe/it-automation-scripts'
        }
    }
}
