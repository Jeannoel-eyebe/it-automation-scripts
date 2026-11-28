# Ping, DNS, and a short TCP port check, plus a plain-language next step.
# This is a read-only troubleshooter for a host a technician already names.
# It is not a network scanner: at most 100 hosts and 10 ports per run.

function Get-ConnectivityDiagnosis {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [bool]$DnsOk,

        [Parameter(Mandatory)]
        [bool]$PingOk,

        [Parameter()]
        [int[]]$OpenPort,

        [Parameter()]
        [int[]]$ClosedPort
    )

    if (-not $DnsOk) {
        return 'The name does not resolve. Verify the hostname, the DNS suffix, and which DNS server the workstation is using.'
    }

    $openPorts = @($OpenPort | Where-Object { $null -ne $_ })
    $closedPorts = @($ClosedPort | Where-Object { $null -ne $_ })
    if ($openPorts.Count -eq 0 -and $closedPorts.Count -eq 0) {
        if ($PingOk) {
            return 'The name resolves and the host answers ping. No TCP ports were requested.'
        }

        return 'The name resolves, but ping failed. No TCP ports were requested, so check power, VLAN, and whether ICMP is blocked.'
    }

    if ($PingOk -and $openPorts.Count -gt 0) {
        return 'Basic connectivity looks healthy for the ports that opened.'
    }

    if ($PingOk -and $openPorts.Count -eq 0) {
        return 'The host answers ping, but every checked port is closed. Confirm the service is running and that a host firewall allows the port.'
    }

    if (-not $PingOk -and $openPorts.Count -gt 0) {
        return 'The name resolves and at least one service port is open, but ping failed. ICMP is often blocked; treat the open port as the stronger signal.'
    }

    return 'The name resolves, but ping failed and every checked port is closed. Check that the host is powered on, on the right VLAN, and not blocked by a firewall.'
}

function Get-HelpdeskAddress {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName
    )

    try {
        $resolved = [System.Net.Dns]::GetHostAddresses($ComputerName)
        return , @($resolved | ForEach-Object { $_.IPAddressToString })
    }
    catch {
        return , @()
    }
}

function Test-IcmpReply {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName,

        [Parameter()]
        [ValidateRange(1, 30)]
        [int]$TimeoutSeconds = 2
    )

    $ping = [System.Net.NetworkInformation.Ping]::new()
    try {
        $reply = $ping.Send($ComputerName, $TimeoutSeconds * 1000)
        return ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success)
    }
    catch {
        return $false
    }
    finally {
        $ping.Dispose()
    }
}

function Test-TcpPortOpen {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [ValidateRange(1, 65535)]
        [int]$Port,

        [Parameter()]
        [ValidateRange(200, 30000)]
        [int]$TimeoutMilliseconds = 2000
    )

    $client = [System.Net.Sockets.TcpClient]::new()
    try {
        $async = $client.BeginConnect($ComputerName, $Port, $null, $null)
        $connected = $async.AsyncWaitHandle.WaitOne($TimeoutMilliseconds, $false)
        if (-not $connected) {
            return $false
        }

        $client.EndConnect($async)
        return $true
    }
    catch {
        return $false
    }
    finally {
        $client.Dispose()
    }
}

function Get-HelpdeskHostList {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Hosts file not found: $Path"
    }

    $hosts = [System.Collections.Generic.List[string]]::new()
    $lineNumber = 0
    foreach ($line in @(Get-Content -LiteralPath $Path -Encoding utf8)) {
        $lineNumber++
        $trimmed = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed.StartsWith('#')) {
            continue
        }

        if ($trimmed -match '\s') {
            throw "Hosts file line $lineNumber must contain one host and no spaces: $trimmed"
        }

        $hosts.Add($trimmed)
    }

    if ($hosts.Count -eq 0) {
        throw "Hosts file has no hosts: $Path"
    }

    if ($hosts.Count -gt 100) {
        throw "Hosts file has $($hosts.Count) hosts. The limit is 100 per run."
    }

    return , @($hosts.ToArray())
}

function Test-HelpdeskConnectivity {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateCount(1, 100)]
        [string[]]$ComputerName,

        [Parameter()]
        [ValidateCount(1, 10)]
        [ValidateRange(1, 65535)]
        [int[]]$Port = @(443, 445, 3389),

        [Parameter()]
        [ValidateRange(1, 15)]
        [int]$TimeoutSeconds = 2,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$LogPath
    )

    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($name in $ComputerName) {
        $trimmed = $name.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) {
            continue
        }

        Write-HelpdeskLog -LogPath $LogPath -Message "Checking $trimmed."
        $addresses = Get-HelpdeskAddress -ComputerName $trimmed
        $dnsOk = $addresses.Count -gt 0
        $pingOk = $false
        $open = [System.Collections.Generic.List[int]]::new()
        $closed = [System.Collections.Generic.List[int]]::new()
        if ($dnsOk) {
            $pingOk = Test-IcmpReply -ComputerName $trimmed -TimeoutSeconds $TimeoutSeconds
            foreach ($portNumber in $Port) {
                $timeoutMs = $TimeoutSeconds * 1000
                $isOpen = Test-TcpPortOpen -ComputerName $trimmed -Port $portNumber -TimeoutMilliseconds $timeoutMs
                if ($isOpen) {
                    $open.Add($portNumber)
                }
                else {
                    $closed.Add($portNumber)
                }
            }
        }

        $portSummary = @(
            @($open | ForEach-Object { "$_=open" })
            @($closed | ForEach-Object { "$_=closed" })
        ) -join ';'
        $diagnosis = Get-ConnectivityDiagnosis -DnsOk $dnsOk -PingOk $pingOk -OpenPort @($open.ToArray()) -ClosedPort @($closed.ToArray())
        Write-HelpdeskLog -LogPath $LogPath -Message "$trimmed diagnosis: $diagnosis"
        $results.Add([pscustomobject]@{
                ComputerName = $trimmed
                DnsOk        = $dnsOk
                Addresses    = ($addresses -join ';')
                PingOk       = $pingOk
                Ports        = $portSummary
                Diagnosis    = $diagnosis
            })
    }

    return , $results.ToArray()
}
