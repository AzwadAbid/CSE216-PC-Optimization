BeforeAll {
    . "$PSScriptRoot\..\lib\State.ps1"
    . "$PSScriptRoot\..\lib\Orchestrator.ps1"
    Mock Get-BootInfo { [pscustomobject]@{ bootId = 'seq:1'; bootSeq = 1; lastBootUtc = '2026-12-06T00:00:00Z'; uptimeSeconds = 10 } }
    function New-StateFolder([string[]]$Done) {
        $f = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force $f | Out-Null
        foreach ($k in $Done) { Set-StageComplete $f $k -Data @{} }
        return $f
    }
}

Describe 'Get-NextStageCommand' {
    It 'maps a fresh folder to step 00' {
        $c = Get-NextStageCommand -Folder (New-StateFolder @())
        $c.Script | Should -Be 'steps\00-check.ps1'
        $c.Arguments.Count | Should -Be 0
        $c.Arguments | Should -BeOfType [hashtable]
    }
    It 'passes -Stage After for the AFTER measurement' {
        $f = New-StateFolder @('check', 'restorePoint', 'measureBefore', 'benchBefore', 'debloat', 'startup', 'optional', 'predict')
        $c = Get-NextStageCommand -Folder $f
        $c.Script | Should -Be 'steps\02-measure.ps1'
        $c.Arguments.Stage | Should -Be 'After'
    }
    It 'returns nothing when every stage is done' {
        $all = @('check', 'restorePoint', 'measureBefore', 'benchBefore', 'debloat', 'startup', 'optional', 'predict', 'afterReboot1', 'measureAfter', 'benchAfter', 'report', 'cleanup')
        Get-NextStageCommand -Folder (New-StateFolder $all) | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-Assignment' {
    It 'after benchBefore it runs step 04 and nothing earlier' {
        $f = New-StateFolder @('check', 'restorePoint', 'measureBefore', 'benchBefore')
        $script:calls = @()
        Invoke-Assignment -Folder $f -StudentId '2210345' -Runner { param($s, $a) $script:calls += $s; return 1 } | Out-Null
        $script:calls | Should -Be @('steps\04-debloat.ps1')
    }
    It 'keeps going while each step finishes and stops after the report' {
        $f = New-StateFolder @('check', 'restorePoint', 'measureBefore', 'benchBefore', 'debloat', 'startup', 'optional', 'predict', 'afterReboot1', 'measureAfter')
        $script:calls = @()
        $runner = { param($s, $a)
            $script:calls += $s
            $n = Get-NextStageCommand -Folder $f
            Set-StageComplete $f (Get-NextStageName -Folder $f) -Data @{}
            return 0 }
        Invoke-Assignment -Folder $f -StudentId '2210345' -Runner $runner | Out-Null
        $script:calls | Should -Be @('steps\03-benchmark.ps1', 'steps\08-report.ps1')
    }
    It 'stops when a step does not finish its stage' {
        $f = New-StateFolder @('check')
        $script:calls = @()
        Invoke-Assignment -Folder $f -StudentId '2210345' -Runner { param($s, $a) $script:calls += $s; return 0 } | Out-Null
        $script:calls.Count | Should -Be 1
    }
    It 'passes the student ID to every step' {
        $f = New-StateFolder @()
        $script:args = $null
        Invoke-Assignment -Folder $f -StudentId '2210345' -Runner { param($s, $a) $script:args = $a; return 1 } | Out-Null
        $script:args | Should -BeOfType [hashtable]
        $script:args.StudentId | Should -Be '2210345'
    }
}

Describe 'Run-Assignment runner' {
    It 'named arguments reach the step as parameters' {
        $d = Join-Path $TestDrive 'steps'; New-Item -ItemType Directory -Force $d | Out-Null
        Set-Content (Join-Path $d 'probe.ps1') 'param([string]$StudentId, [string]$Stage) "$StudentId|$Stage"'
        $a = @{ Stage = 'After'; StudentId = '2210345' }
        & (Join-Path $d 'probe.ps1') @a | Should -Be '2210345|After'
    }
}
