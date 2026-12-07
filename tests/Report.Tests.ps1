BeforeAll {
    . "$PSScriptRoot\..\lib\State.ps1"
    . "$PSScriptRoot\..\lib\Ui.ps1"
    . "$PSScriptRoot\..\lib\Answers.ps1"
    . "$PSScriptRoot\..\lib\Restore.ps1"
    . "$PSScriptRoot\..\lib\Measure.ps1"
    . "$PSScriptRoot\..\lib\Report.ps1"
    Mock Get-BootInfo { [pscustomobject]@{ bootId = 'seq:1'; bootSeq = 1; lastBootUtc = '2026-12-06T00:00:00Z'; uptimeSeconds = 10 } }
    $script:fx = Join-Path $PSScriptRoot 'fixtures'
    $script:allowed = @('report.html', 'data/before.json', 'data/after.json', 'data/diff.json', 'data/state.json', 'prediction.txt', 'reflection.txt')
    function New-FilledFolder {
        param([switch]$Exception)
        $f = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '\2210345_CSE216')
        New-Item -ItemType Directory -Force (Join-Path $f 'data'), (Join-Path $f 'local-only') | Out-Null
        foreach ($n in 'before', 'after', 'bench-before', 'bench-after', 'startup', 'debloat') { Copy-Item (Join-Path $script:fx "$n.json") (Join-Path $f "data\$n.json") }
        Set-Content (Join-Path $f 'local-only\processes-before.json') '[{"name":"secret","path":"C:\\Users\\rafiq\\x.exe"}]'
        $words = (1..45 | ForEach-Object { "w$_" }) -join ' '
        [IO.File]::WriteAllText((Join-Path $f 'prediction.txt'), "### PREDICTION ###`n$words C:\Users\rafiq\Desktop RAFIQ-PC`n")
        [IO.File]::WriteAllText((Join-Path $f 'reflection.txt'), "### STARTUP ###`n$words`n### OPTIONAL ###`nnone`n### SHARED-PC ###`nno`n### Q1 ###`n$words`n### Q2 ###`n$words`n### Q3 ###`n$words`n")
        foreach ($k in 'check', 'restorePoint', 'measureBefore', 'benchBefore', 'debloat', 'startup', 'optional', 'predict', 'afterReboot1', 'measureAfter', 'benchAfter') {
            $d = @{}
            if ($k -eq 'check') { $d = @{ geekbenchPreinstalled = $false; profile = @{ IsLaptop = $true } } }
            if ($k -eq 'restorePoint') { $d = @{ ok = (-not $Exception); exception = [bool]$Exception; name = 'CSE216-Before-Tweaks'; createdUtc = '2026-12-06T09:00:00Z'; throttleOverridden = $true; throttlePrevious = $null } }
            Set-StageComplete $f $k -Data $d
        }
        if ($Exception) { Set-Content (Join-Path $f 'restore-point-exception.txt') 'ack' }
        return $f
    }
    function Get-ZipEntries([string]$Zip) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $z = [IO.Compression.ZipFile]::OpenRead($Zip)
        try { return @($z.Entries | ForEach-Object { $_.FullName.Replace('\', '/') }) } finally { $z.Dispose() }
    }
    function Get-ZipText([string]$Zip) {
        $d = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Expand-Archive -LiteralPath $Zip -DestinationPath $d
        return ((Get-ChildItem $d -Recurse -File | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n")
    }
}

Describe 'New-Diff' {
    It 'percent suppressed for near-zero baseline' { (New-Diff @{ IdleCpuPct = 1.2 } @{ IdleCpuPct = 0.8 }).IdleCpuPct.Percent | Should -BeNullOrEmpty }
    It 'percent suppressed for small counts' { (New-Diff @{ StartupEnabled = 6 } @{ StartupEnabled = 2 }).StartupEnabled.Percent | Should -BeNullOrEmpty }
    It 'computes change and percent' {
        $d = New-Diff @{ BootBusySeconds = 600 } @{ BootBusySeconds = 450 }
        $d.BootBusySeconds.Change | Should -Be -150
        $d.BootBusySeconds.Percent | Should -Be -25
    }
}

Describe 'Get-SubmissionDiff' {
    It 'builds the process table, geekbench gap and printer state from the data files' {
        $f = New-FilledFolder
        $d = Get-SubmissionDiff -Folder $f
        @($d.processTable.gone | ForEach-Object { $_.name }) | Should -Contain 'Steam'
        @($d.processTable.new | ForEach-Object { $_.name }) | Should -Contain 'NewThing'
        $d.geekbench.before.links.Count | Should -Be 2
        $d.geekbench.after.links.Count | Should -Be 1
        $d.flags.linkMissingBefore | Should -BeFalse
        $d.flags.linkMissingAfter | Should -BeFalse
        $d.geekbench.multiGapPct | Should -BeGreaterThan 0
        $d.printing.affected | Should -BeFalse
        $d.startup.changed.Count | Should -Be 2
    }
}

Describe 'ConvertTo-ReportHtml' {
    It 'report shows the no-marks sentence first' {
        $f = New-FilledFolder
        $h = ConvertTo-ReportHtml -Diff (Get-SubmissionDiff -Folder $f) -State (Get-AssignmentState $f)
        $h | Should -Match 'No marks are given or lost for how much your PC improved or got worse'
        $first = [regex]::Match($h, '<p[^>]*>(.*?)</p>', 'Singleline').Groups[1].Value
        $first | Should -Match 'No marks are given or lost'
        $h | Should -Not -Match '<script'
        $h | Should -Match '<td>TransparencyOn</td>'
    }
    It 'shows the restore point exception banner' {
        $f = New-FilledFolder -Exception
        ConvertTo-ReportHtml -Diff (Get-SubmissionDiff -Folder $f) -State (Get-AssignmentState $f) | Should -Match 'Restore point exception: instructor review'
    }
}

Describe 'Protect-PersonalText' {
    It 'redacts profile paths and the computer name' {
        $env:COMPUTERNAME = 'RAFIQ-PC'
        $t = Protect-PersonalText -Text ('C:\Users\rafiq\Desktop and C:\\Users\\rafiq\\x on RAFIQ-PC')
        $t | Should -Not -Match 'rafiq|RAFIQ-PC'
        $t | Should -Match '%USERPROFILE%'
    }
}

Describe 'New-SubmissionZip' {
    BeforeEach { $script:oldU = $env:USERNAME; $script:oldC = $env:COMPUTERNAME }
    AfterEach { $env:USERNAME = $script:oldU; $env:COMPUTERNAME = $script:oldC }
    It 'zip contains exactly the allowed files' {
        $f = New-FilledFolder
        (Get-ZipEntries (New-SubmissionZip -Folder $f -StudentId '2210345')) | Sort-Object | Should -Be ($script:allowed | Sort-Object)
    }
    It 'includes the exception file when present' {
        $f = New-FilledFolder -Exception
        (Get-ZipEntries (New-SubmissionZip -Folder $f -StudentId '2210345')) | Should -Contain 'restore-point-exception.txt'
    }
    It 'no personal strings anywhere in the zip' {
        $env:USERNAME = 'rafiq'; $env:COMPUTERNAME = 'RAFIQ-PC'
        $f = New-FilledFolder
        Get-ZipText (New-SubmissionZip -Folder $f -StudentId '2210345') | Should -Not -Match 'rafiq|RAFIQ-PC|C:\\Users\\'
    }
    It 'full process lists are not in the zip' {
        $f = New-FilledFolder
        $t = Get-ZipText (New-SubmissionZip -Folder $f -StudentId '2210345')
        $t | Should -Not -Match 'Widgets.*Steam.*SearchApp'   # the whole BEFORE list
        $t | Should -Not -Match 'secret'
    }
    It 'copied files keep their content (state, prediction, reflection)' {
        $f = New-FilledFolder
        $d = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Expand-Archive -LiteralPath (New-SubmissionZip -Folder $f -StudentId '2210345') -DestinationPath $d
        $st = Get-Content -Raw (Join-Path $d 'data\state.json') | ConvertFrom-Json
        @($st.stages.PSObject.Properties.Name) | Should -Contain 'measureAfter'
        Get-Content -Raw (Join-Path $d 'reflection.txt') | Should -Match '### Q3 ###'
        Get-Content -Raw (Join-Path $d 'prediction.txt') | Should -Match '### PREDICTION ###'
    }
    It 'the zip is named STUDENTID_CSE216.zip' {
        $f = New-FilledFolder
        Split-Path (New-SubmissionZip -Folder $f -StudentId '2210345') -Leaf | Should -Be '2210345_CSE216.zip'
    }
}

Describe 'Invoke-ReportStep' {
    It 'zip not built until reflection passes' {
        $f = New-FilledFolder
        Mock Wait-AnswerFile { throw 'not yet' }
        Mock Compress-Archive { }
        { Invoke-ReportStep -Folder $f -StudentId '2210345' } | Should -Throw
        Should -Invoke Compress-Archive -Times 0 -Exactly
        Test-Path (Join-Path $f 'report.html') | Should -BeTrue
    }
}

Describe 'Invoke-Cleanup' {
    BeforeEach {
        Mock Uninstall-Geekbench { }
        Mock Remove-ToolsFolder { }
        Mock Set-ThrottleValue { }
    }
    It 'cleanup keeps a preinstalled Geekbench' {
        $f = New-FilledFolder
        $s = Get-AssignmentState $f; $s.stages.check.data.geekbenchPreinstalled = $true; Save-AssignmentState $f $s
        Invoke-Cleanup -Folder $f
        Should -Invoke Uninstall-Geekbench -Times 0 -Exactly
    }
    It 'uninstalls Geekbench we installed and restores the throttle' {
        $f = New-FilledFolder
        Invoke-Cleanup -Folder $f
        Should -Invoke Uninstall-Geekbench -Times 1 -Exactly
        Should -Invoke Set-ThrottleValue -Times 1 -Exactly -ParameterFilter { $null -eq $Value }
        Should -Invoke Remove-ToolsFolder -Times 1 -Exactly
    }
}

Describe 'Geekbench uninstall' {
    It 'finds the uninstaller in quoted, unquoted and argument forms' {
        $d = Join-Path $TestDrive 'Program Files (x86)\Geekbench 6'; New-Item -ItemType Directory -Force $d | Out-Null
        $u = Join-Path $d 'uninstall.exe'; Set-Content $u 'x'
        Get-UninstallerPath $u | Should -Be $u
        Get-UninstallerPath ('"{0}" /S' -f $u) | Should -Be $u
        Get-UninstallerPath ('{0} /S' -f $u) | Should -Be $u
    }
    It 'runs the uninstaller from an unquoted path with spaces and waits until Geekbench is gone' {
        $d = Join-Path $TestDrive 'P F\Geekbench 6'; New-Item -ItemType Directory -Force $d | Out-Null
        $u = Join-Path $d 'uninstall.exe'; Set-Content $u 'x'
        Mock Get-ItemProperty { [pscustomobject]@{ DisplayName = 'Geekbench 6'; UninstallString = $u } } -ParameterFilter { "$Path" -like '*WOW6432Node*' }
        Mock Get-ItemProperty { } -ParameterFilter { "$Path" -notlike '*WOW6432Node*' }
        Mock Start-Process { }
        Mock Start-Sleep { }
        $script:polls = 0
        Mock Get-GeekbenchExe { $script:polls++; if ($script:polls -lt 3) { 'C:\gb.exe' } else { $null } }
        Uninstall-Geekbench | Should -BeTrue
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq $u }
    }
    It 'cleanup says so when Geekbench could not be removed' {
        Mock Uninstall-Geekbench { $false }
        Mock Remove-ToolsFolder { }
        Mock Set-ThrottleValue { }
        $done = Invoke-Cleanup -Folder (New-FilledFolder)
        ($done -join "`n") | Should -Match 'NOTE: Geekbench could not be removed'
        ($done -join "`n") | Should -Not -Match 'Geekbench uninstalled'
    }
}

Describe 'Format-ResultRows' {
    It 'shows the five headline rows and a Geekbench verdict inside the card width' {
        $f = New-FilledFolder
        $rows = Format-ResultRows -Diff (Get-SubmissionDiff -Folder $f)
        ($rows -join "`n") | Should -Match 'Idle RAM used'
        ($rows -join "`n") | Should -Match 'Running processes'
        ($rows -join "`n") | Should -Match 'Startup apps on'
        ($rows -join "`n") | Should -Match 'Boot load'
        ($rows -join "`n") | Should -Match 'Geekbench multi-core'
        ($rows -join "`n") | Should -Match 'normal range|not real|real change'
        @($rows | Where-Object { $_.Length -gt 72 }).Count | Should -Be 0
    }
}
