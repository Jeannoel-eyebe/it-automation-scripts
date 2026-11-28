Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$sourceRoot = Join-Path $PSScriptRoot 'src'
$sourceFiles = @(
    'Common.ps1'
    'Onboarding.ps1'
    'AccountMaintenance.ps1'
    'TempFile.ps1'
    'Inventory.ps1'
    'Connectivity.ps1'
    'StaleAccount.ps1'
    'TicketLog.ps1'
)

foreach ($sourceFile in $sourceFiles) {
    $sourcePath = Join-Path $sourceRoot $sourceFile
    . $sourcePath
}

Export-ModuleMember -Function @(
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
