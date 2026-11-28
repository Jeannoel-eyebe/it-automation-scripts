# Reads local operating system, memory, disk, and IPv4 details.
# This is a report only. It does not change the computer.

function Get-InventoryCaption {
    [CmdletBinding()]
    param()

    if ($IsLinux -and (Test-Path -LiteralPath '/etc/os-release')) {
        $pretty = Select-String -LiteralPath '/etc/os-release' -Pattern '^PRETTY_NAME=' |
            Select-Object -First 1
        if ($null -ne $pretty) {
            $value = $pretty.Line.Split('=', 2)[1].Trim().Trim('"')
            if (-not [string]::IsNullOrWhiteSpace($value)) {
                return $value
            }
        }
    }

    if ($IsWindows) {
        try {
            $operatingSystem = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
            if (-not [string]::IsNullOrWhiteSpace($operatingSystem.Caption)) {
                return [string]$operatingSystem.Caption
            }
        }
        catch {
            Write-Verbose "Win32_OperatingSystem was not available: $($_.Exception.Message)"
        }

        return 'Windows'
    }

    if ($IsMacOS) {
        return 'macOS'
    }

    return [System.Environment]::OSVersion.Platform.ToString()
}

function Get-InventoryMemoryMb {
    [CmdletBinding()]
    param()

    if ($IsWindows) {
        try {
            $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
            return [int][math]::Round($computer.TotalPhysicalMemory / 1MB, 0)
        }
        catch {
            Write-Verbose "Win32_ComputerSystem was not available: $($_.Exception.Message)"
        }
    }

    if (Test-Path -LiteralPath '/proc/meminfo') {
        $memLine = Select-String -LiteralPath '/proc/meminfo' -Pattern '^MemTotal:\s+(\d+)\s+kB' |
            Select-Object -First 1
        if ($null -ne $memLine) {
            $kilobytes = [int]$memLine.Matches[0].Groups[1].Value
            return [int][math]::Round($kilobytes / 1024, 0)
        }
    }

    return $null
}

function Get-InventoryIPv4 {
    [CmdletBinding()]
    param()

    $addresses = [System.Collections.Generic.List[string]]::new()
    $interfaces = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()
    foreach ($interface in $interfaces) {
        if ($interface.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) {
            continue
        }

        if ($interface.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) {
            continue
        }

        $properties = $interface.GetIPProperties()
        foreach ($unicast in $properties.UnicastAddresses) {
            if ($unicast.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
                $addresses.Add($unicast.Address.IPAddressToString)
            }
        }
    }

    return , @($addresses.ToArray())
}

function Get-InventoryDiskSummary {
    [CmdletBinding()]
    param()

    $parts = [System.Collections.Generic.List[string]]::new()
    foreach ($drive in @(Get-PSDrive -PSProvider FileSystem)) {
        if ($null -eq $drive.Used -or $null -eq $drive.Free) {
            continue
        }

        $total = [double]$drive.Used + [double]$drive.Free
        $freeGb = [math]::Round($drive.Free / 1GB, 1)
        $totalGb = [math]::Round($total / 1GB, 1)
        $parts.Add("$($drive.Name)=$freeGb`GB free/$totalGb`GB")
    }

    return ($parts -join '; ')
}

function Get-SystemInventory {
    [CmdletBinding()]
    param()

    $memory = Get-InventoryMemoryMb
    $addresses = Get-InventoryIPv4
    return [pscustomobject]@{
        ComputerName      = [System.Environment]::MachineName
        OsCaption         = Get-InventoryCaption
        OsVersion         = [System.Environment]::OSVersion.Version.ToString()
        Architecture      = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
        LogicalProcessors = [System.Environment]::ProcessorCount
        MemoryMB          = $memory
        DiskSummary       = Get-InventoryDiskSummary
        IPv4              = ($addresses -join ';')
        CollectedAtUtc    = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    }
}
