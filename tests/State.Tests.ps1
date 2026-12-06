BeforeAll {
    . "$PSScriptRoot\..\lib\State.ps1"
    function New-TestFolder {
        $p = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '\2210345_CSE216')
        New-Item -ItemType Directory -Force $p | Out-Null
        return $p
    }
    function Set-FakeBoot([long]$Seq, [double]$Up) {
        $script:fakeBoot = [pscustomobject]@{ bootId = "seq:$Seq"; bootSeq = $Seq; lastBootUtc = '2026-12-06T00:00:00Z'; uptimeSeconds = $Up }
    }
}

Describe 'Test-StudentId' {
    It 'accepts 7 digits' { Test-StudentId '2210345' | Should -BeTrue }
    It 'rejects <v>' -ForEach @(
        @{ v = '' }, @{ v = '22 10345' }, @{ v = '22103AB' }, @{ v = '22103456' },
        @{ v = "2210345`n" }, @{ v = ' 2210345' }
    ) { Test-StudentId $v | Should -BeFalse }
    It 'rejects non-ASCII (Bengali) digits' {
        $bn = -join ([char[]](0x09E8, 0x09E8, 0x09E7, 0x09E6, 0x09E9, 0x09EA, 0x09EB))
        Test-StudentId $bn | Should -BeFalse
    }
    It 'rejects null' { Test-StudentId $null | Should -BeFalse }
}

Describe 'Get-WorkingFolder' {
    It 'is under the user profile and named ID_CSE216' {
        Get-WorkingFolder -StudentId '2210345' | Should -Be (Join-Path $env:USERPROFILE 'CSE216\2210345_CSE216')
    }
    It 'refuses a bad id' { { Get-WorkingFolder -StudentId 'abc' } | Should -Throw }
}

Describe 'Get-AssignmentState / Set-StageComplete' {
    BeforeEach { Set-FakeBoot 5 100; Mock Get-BootInfo { $script:fakeBoot } }
    It 'creates a fresh schemaVersion 1 state with the id from the folder name' {
        $f = New-TestFolder
        $s = Get-AssignmentState -Folder $f
        $s.schemaVersion | Should -Be 1
        $s.studentId | Should -Be '2210345'
        @($s.stages.Keys).Count | Should -Be 0
    }
    It 'records utc, uptime, boot id and data' {
        $f = New-TestFolder
        Set-StageComplete -Folder $f -Stage 'check' -Data @{ profile = 'A' }
        $s = Get-AssignmentState -Folder $f
        $s.stages.check.bootId | Should -Be 'seq:5'
        $s.stages.check.uptimeSeconds | Should -Be 100
        $s.stages.check.data.profile | Should -Be 'A'
        $s.stages.check.utc | Should -Match '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$'
        Test-Path (Join-Path $f 'state.json.tmp') | Should -BeFalse
    }
    It 'rejects an unknown stage key' {
        $f = New-TestFolder
        { Set-StageComplete -Folder $f -Stage 'bogus' } | Should -Throw
    }
}

Describe 'Assert-Prerequisite' {
    BeforeEach { Set-FakeBoot 5 100; Mock Get-BootInfo { $script:fakeBoot } }
    It 'allows check on an empty folder' {
        $f = New-TestFolder
        { Assert-Prerequisite $f 'check' } | Should -Not -Throw
    }
    It 'refuses debloat before benchBefore and names the next command' {
        $f = New-TestFolder; Set-StageComplete $f 'check'; Set-StageComplete $f 'restorePoint'
        { Assert-Prerequisite $f 'debloat' } | Should -Throw -ErrorId 'PrereqMissing'
        (Get-PrereqError $f 'debloat').NextCommand | Should -Be '.\steps\02-measure.ps1 -Stage Before'
    }
    It 'requires a restart between restorePoint and measureBefore' {
        $f = New-TestFolder; Set-StageComplete $f 'check'; Set-StageComplete $f 'restorePoint'
        $e = Get-PrereqError $f 'measureBefore'
        $e.Reason | Should -Be 'RestartNeeded'
        Set-FakeBoot 6 50
        Get-PrereqError $f 'measureBefore' | Should -BeNullOrEmpty
    }
    It 'requires a restart between afterReboot1 and measureAfter' {
        $f = New-TestFolder
        foreach ($k in 'check', 'restorePoint') { Set-StageComplete $f $k }
        Set-FakeBoot 6 50
        foreach ($k in 'measureBefore', 'benchBefore', 'debloat', 'startup', 'optional', 'predict') { Set-StageComplete $f $k }
        Set-FakeBoot 7 40
        Set-StageComplete $f 'afterReboot1'
        (Get-PrereqError $f 'measureAfter').Reason | Should -Be 'RestartNeeded'
        Set-FakeBoot 8 40
        Get-PrereqError $f 'measureAfter' | Should -BeNullOrEmpty
    }
    It 'requires a restart between predict and afterReboot1' {
        $f = New-TestFolder
        foreach ($k in 'check', 'restorePoint') { Set-StageComplete $f $k }
        Set-FakeBoot 6 50
        foreach ($k in 'measureBefore', 'benchBefore', 'debloat', 'startup', 'optional', 'predict') { Set-StageComplete $f $k }
        (Get-PrereqError $f 'afterReboot1').Reason | Should -Be 'RestartNeeded'
    }
    It 'orders by uptime+bootId, not local clock' {
        # same boot, local clock moved back 6 h between stages -> still valid order
        $f = New-TestFolder
        Set-StageComplete $f 'check'
        $s = Get-AssignmentState $f
        $s.stages.check.utc = '2026-12-06T18:00:00Z'
        Save-AssignmentState -Folder $f -State $s
        Set-FakeBoot 5 200
        Set-StageComplete $f 'restorePoint'
        $s = Get-AssignmentState $f
        $s.stages.restorePoint.utc = '2026-12-06T12:00:00Z'
        Save-AssignmentState -Folder $f -State $s
        Test-StageOrder -Folder $f | Should -BeTrue
    }
    It 'detects uptime going backwards within one boot' {
        $f = New-TestFolder
        Set-FakeBoot 5 500; Set-StageComplete $f 'check'
        Set-FakeBoot 5 100; Set-StageComplete $f 'restorePoint'
        Test-StageOrder -Folder $f | Should -BeFalse
    }
}
