BeforeAll {
    $manifest = Join-Path $PSScriptRoot '../../powershell/HelpdeskTools.psd1'
    Remove-Module HelpdeskTools -ErrorAction SilentlyContinue
    Import-Module $manifest -Force
}

Describe 'Get-ConnectivityDiagnosis' {
    It 'explains a DNS failure' {
        $message = Get-ConnectivityDiagnosis -DnsOk $false -PingOk $false
        $message | Should -Be 'The name does not resolve. Verify the hostname, the DNS suffix, and which DNS server the workstation is using.'
    }

    It 'explains ping with no ports requested' {
        Get-ConnectivityDiagnosis -DnsOk $true -PingOk $true | Should -Be 'The name resolves and the host answers ping. No TCP ports were requested.'
    }

    It 'treats an open port as stronger than a failed ping' {
        $message = Get-ConnectivityDiagnosis -DnsOk $true -PingOk $false -OpenPort 443 -ClosedPort 445
        $message | Should -Be 'The name resolves and at least one service port is open, but ping failed. ICMP is often blocked; treat the open port as the stronger signal.'
    }

    It 'explains a host that answers ping while every port is closed' {
        $message = Get-ConnectivityDiagnosis -DnsOk $true -PingOk $true -ClosedPort 3389
        $message | Should -Be 'The host answers ping, but every checked port is closed. Confirm the service is running and that a host firewall allows the port.'
    }

    It 'explains a host that answers neither ping nor a port' {
        $message = Get-ConnectivityDiagnosis -DnsOk $true -PingOk $false -ClosedPort 443
        $message | Should -Be 'The name resolves, but ping failed and every checked port is closed. Check that the host is powered on, on the right VLAN, and not blocked by a firewall.'
    }
}

Describe 'Get-HelpdeskHostList' {
    It 'skips comments and blank lines' {
        $file = New-TemporaryFile
        @(
            '# lab controller dc1.corp.example.local'
            ''
            '127.0.0.1'
            '   '
            'localhost'
        ) | Set-Content -LiteralPath $file -Encoding utf8
        $hosts = Get-HelpdeskHostList -Path $file
        $hosts | Should -Be @('127.0.0.1', 'localhost')
    }

    It 'rejects a line with more than one host' {
        $file = New-TemporaryFile
        Set-Content -LiteralPath $file -Value 'dc1.corp.example.local extra' -Encoding utf8
        { Get-HelpdeskHostList -Path $file } | Should -Throw -ExpectedMessage '*one host*'
    }
}

Describe 'Test-HelpdeskConnectivity' {
    It 'reports an open local port and a healthy diagnosis' {
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $listener.Start()
        $port = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
        $log = New-TemporaryFile
        try {
            $result = Test-HelpdeskConnectivity -ComputerName '127.0.0.1' -Port $port -TimeoutSeconds 2 -LogPath $log
            $result.DnsOk | Should -BeTrue
            $result.PingOk | Should -BeTrue
            $result.Ports | Should -Be "$port=open"
            $result.Diagnosis | Should -Be 'Basic connectivity looks healthy for the ports that opened.'
        }
        finally {
            $listener.Stop()
            Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
        }
    }
}
