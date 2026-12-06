BeforeAll {
    . "$PSScriptRoot\..\lib\State.ps1"
    . "$PSScriptRoot\..\lib\Measure.ps1"
    Mock Start-Sleep { }
    Mock Write-Host { }
}

Describe 'Get-BootLoad' {
    BeforeEach {
        Mock Get-UptimeSeconds { 480 }
        Mock Get-RawCpu { [pscustomobject]@{ IdleSeconds = @(400.0, 380.0, 470.0, 470.0) } }
        Mock Get-LoginOffset { 41 }
        Mock Get-TopProcessesByTotalCpu { @([pscustomobject]@{ name = 'svchost'; cpuSeconds = 30.5 }) }
    }
    It 'boot load uses raw counter deltas' {
        $b = Get-BootLoad
        $b.BusySeconds | Should -Be 200
        $b.ReadAtUptime | Should -Be 480
    }
    It 'late login flagged after 120 s' {
        Mock Get-LoginOffset { 150 }
        (Get-BootLoad).LateLogin | Should -BeTrue
    }
    It 'login at 41 s is not late' { (Get-BootLoad).LateLogin | Should -BeFalse }
    It 'returns top boot processes' { (Get-BootLoad).TopBootProcesses[0].name | Should -Be 'svchost' }
}

Describe 'Test-FreshBoot' {
    It 'stale boot -> no measurement, offers restart' { Mock Get-UptimeSeconds { 3600 }; Test-FreshBoot | Should -BeFalse }
    It 'fresh boot' { Mock Get-UptimeSeconds { 200 }; Test-FreshBoot | Should -BeTrue }
}

Describe 'Wait-Settle' {
    It 'settle gate caps at 600 s and reports not met' {
        Mock Get-CpuPct { 50 }
        $r = Wait-Settle -CapSeconds 600
        $r.Met | Should -BeFalse
        $r.Seconds | Should -BeGreaterOrEqual 600
    }
    It 'met once the rolling 60 s average is below the threshold' {
        Mock Get-CpuPct { 3 }
        $r = Wait-Settle
        $r.Met | Should -BeTrue
        $r.Seconds | Should -Be 60
    }
}

Describe 'Get-IdleSamples' {
    BeforeEach {
        Mock Get-MemoryNow { [pscustomobject]@{ CommittedGB = 3.0; AvailableGB = 4.0 } }
        Mock Get-ProcessCount { 150 }
        Mock Get-RunningServiceCount { 90 }
        Mock Get-StartupEnabledCount { 6 }
        Mock Measure-Interval { [pscustomobject]@{ CpuPct = 2.5; ContextSwitchesPerSec = 3000; Processes = @(
                    [pscustomobject]@{ name = 'MsMpEng'; cpuPct = 1.2; ramMB = 200 },
                    [pscustomobject]@{ name = 'explorer'; cpuPct = 0.3; ramMB = 120 }) } }
    }
    It 'busy flag when MsMpEng is top' {
        $s = Get-IdleSamples -Count 3 -Seconds 60
        $s.BusyFlag | Should -BeTrue
        $s.Processes | Should -Be 150
        $s.StartupEnabled | Should -Be 6
    }
    It 'no busy flag when only explorer is busy' {
        Mock Measure-Interval { [pscustomobject]@{ CpuPct = 1; ContextSwitchesPerSec = 1000; Processes = @([pscustomobject]@{ name = 'explorer'; cpuPct = 0.3; ramMB = 120 }) } }
        (Get-IdleSamples -Count 3 -Seconds 60).BusyFlag | Should -BeFalse
    }
    It 'reports medians' {
        $script:k = 0
        Mock Get-MemoryNow { $script:k++; [pscustomobject]@{ CommittedGB = @(3.0, 9.0, 4.0)[$script:k - 1]; AvailableGB = 4.0 } }
        (Get-IdleSamples -Count 3 -Seconds 60).CommittedGB | Should -Be 4.0
    }
    It 'reports the spread (max - min) of the three readings' {
        $script:k = 0
        Mock Get-MemoryNow { $script:k++; [pscustomobject]@{ CommittedGB = @(3.0, 9.0, 4.0)[$script:k - 1]; AvailableGB = 4.0 } }
        $s = Get-IdleSamples -Count 3 -Seconds 60
        $s.Spread.committedGB | Should -Be 6.0
        $s.Spread.availableGB | Should -Be 0
        $s.Spread.processes | Should -Be 0
    }
}

Describe 'Printer safety' {
    It 'spooler stop between before and after is detected' {
        $b = [pscustomobject]@{ spoolerStatus = 'Running'; printers = @('HP LaserJet', 'Microsoft Print to PDF') }
        $a = [pscustomobject]@{ spoolerStatus = 'Stopped'; printers = @('HP LaserJet', 'Microsoft Print to PDF') }
        (Compare-PrinterSafety -Before $b -After $a).Affected | Should -BeTrue
    }
    It 'a missing printer is detected' {
        $b = [pscustomobject]@{ spoolerStatus = 'Running'; printers = @('HP LaserJet', 'Microsoft Print to PDF') }
        $a = [pscustomobject]@{ spoolerStatus = 'Running'; printers = @('Microsoft Print to PDF') }
        $c = Compare-PrinterSafety -Before $b -After $a
        $c.Affected | Should -BeTrue
        $c.MissingPrinters | Should -Be @('HP LaserJet')
    }
    It 'no change is fine' {
        $b = [pscustomobject]@{ spoolerStatus = 'Running'; printers = @('X') }
        (Compare-PrinterSafety -Before $b -After $b).Affected | Should -BeFalse
    }
}

Describe 'Get-Fingerprint' {
    It 'is a 64-hex SHA-256 that depends on the tag' {
        Mock Get-MachineUuid { '4C4C4544-0042-3510-8058-B4C04F4B4E32' }
        $a = Get-Fingerprint -SemesterTag 'v2026-autumn'
        $a | Should -Match '^[0-9a-f]{64}$'
        Get-Fingerprint -SemesterTag 'other' | Should -Not -Be $a
    }
}
