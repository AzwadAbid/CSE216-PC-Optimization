BeforeAll {
    . "$PSScriptRoot\..\lib\State.ps1"
    . "$PSScriptRoot\..\lib\Restore.ps1"
    function New-TestFolder {
        $p = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '\2210345_CSE216')
        New-Item -ItemType Directory -Force $p | Out-Null
        return $p
    }
    function Set-RpMocks {
        $script:calls = New-Object System.Collections.Generic.List[string]
        Mock Enable-ComputerRestore { $script:calls.Add('enable') }
        Mock Get-ShadowStorageInfo { $script:calls.Add('size'); [pscustomobject]@{ MaxSpace = 1GB; VolumeSize = 100GB } }
        Mock Invoke-ShadowResize { $script:calls.Add('resize'); 0 }
        Mock Get-ThrottleValue { $null }
        Mock Set-ThrottleValue { $script:calls.Add('throttle') }
        Mock Checkpoint-Computer { $script:calls.Add('create') }
        Mock Get-ComputerRestorePoint { $script:calls.Add('verify'); [pscustomobject]@{ Description = 'CSE216-Before-Tweaks'; CreationTime = (Get-Date).AddMinutes(1) } }
    }
    Mock Get-BootInfo { [pscustomobject]@{ bootId = 'seq:1'; bootSeq = 1; lastBootUtc = '2026-12-06T00:00:00Z'; uptimeSeconds = 10 } }
}

Describe 'New-AssignmentRestorePoint' {
    BeforeEach { Set-RpMocks }
    It 'order: enable, size storage, override throttle, create, verify' {
        $r = New-AssignmentRestorePoint -RunStartUtc ([DateTime]::UtcNow.AddMinutes(-1))
        $r.Ok | Should -BeTrue
        Should -Invoke Enable-ComputerRestore -Times 1 -Exactly
        ($script:calls -join ',') | Should -Be 'enable,size,resize,throttle,create,verify'
    }
    It 'does not resize when storage is already 5 percent or more' {
        Mock Get-ShadowStorageInfo { $script:calls.Add('size'); [pscustomobject]@{ MaxSpace = 10GB; VolumeSize = 100GB } }
        $null = New-AssignmentRestorePoint -RunStartUtc ([DateTime]::UtcNow.AddMinutes(-1))
        Should -Invoke Invoke-ShadowResize -Times 0 -Exactly
    }
    It 'verification rejects a same-named point older than the run' {
        Mock Get-ComputerRestorePoint { [pscustomobject]@{ Description = 'CSE216-Before-Tweaks'; CreationTime = (Get-Date).AddDays(-1) } }
        (New-AssignmentRestorePoint -RunStartUtc ([DateTime]::UtcNow)).Ok | Should -BeFalse
    }
    It 'accepts a WMI datetime string' {
        $wmi = [Management.ManagementDateTimeConverter]::ToDmtfDateTime((Get-Date).AddMinutes(2))
        Mock Get-ComputerRestorePoint { [pscustomobject]@{ Description = 'CSE216-Before-Tweaks'; CreationTime = $wmi } }
        (New-AssignmentRestorePoint -RunStartUtc ([DateTime]::UtcNow)).Ok | Should -BeTrue
    }
    It 'reports the error when creation throws' {
        Mock Checkpoint-Computer { throw 'System Restore is turned off by policy' }
        $r = New-AssignmentRestorePoint -RunStartUtc ([DateTime]::UtcNow)
        $r.Ok | Should -BeFalse
        $r.Error | Should -Match 'turned off by policy'
    }
    It 'throttle override is recorded for cleanup' {
        Mock Get-ThrottleValue { 1440 }
        $r = New-AssignmentRestorePoint -RunStartUtc ([DateTime]::UtcNow.AddMinutes(-1))
        $r.ThrottleOverridden | Should -BeTrue
        $r.ThrottlePrevious | Should -Be 1440
    }
}

Describe 'Restore-point exception' {
    It 'rejects an acknowledgement shorter than 15 words' {
        Test-AcknowledgementText 'I have backed up my files' | Should -BeFalse
    }
    It 'exception requires a typed acknowledgement of at least 15 words and records it' {
        $f = New-TestFolder
        $ack = 'The restore point failed with a policy error. I have backed up my files to OneDrive and I accept that there is no restore point.'
        Test-AcknowledgementText $ack | Should -BeTrue
        $r = [pscustomobject]@{ Ok = $false; Name = 'CSE216-Before-Tweaks'; CreatedUtc = $null; Error = 'policy'; ThrottleOverridden = $true; ThrottlePrevious = $null }
        Complete-RestorePointStage -Folder $f -Result $r -Acknowledgement $ack
        $s = Get-AssignmentState $f
        $s.stages.restorePoint.data.exception | Should -BeTrue
        $s.stages.restorePoint.data.ok | Should -BeFalse
        $s.stages.restorePoint.data.throttleOverridden | Should -BeTrue
        Test-Path (Join-Path $f 'restore-point-exception.txt') | Should -BeTrue
        (Get-Content -Raw (Join-Path $f 'restore-point-exception.txt')) | Should -Match 'backed up my files'
    }
    It 'a normal success records ok and no exception file' {
        $f = New-TestFolder
        $r = [pscustomobject]@{ Ok = $true; Name = 'CSE216-Before-Tweaks'; CreatedUtc = '2026-12-06T10:00:00Z'; Error = $null; ThrottleOverridden = $true; ThrottlePrevious = $null }
        Complete-RestorePointStage -Folder $f -Result $r
        (Get-AssignmentState $f).stages.restorePoint.data.exception | Should -BeFalse
        Test-Path (Join-Path $f 'restore-point-exception.txt') | Should -BeFalse
    }
}
