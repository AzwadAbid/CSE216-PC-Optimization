BeforeAll {
    . "$PSScriptRoot\..\lib\State.ps1"
    . "$PSScriptRoot\..\lib\Measure.ps1"
    Mock Start-Sleep { }
    Mock Write-Host { }
    Mock Get-BootInfo { [pscustomobject]@{ bootId = 'seq:1'; bootSeq = 1; lastBootUtc = '2026-12-06T00:00:00Z'; uptimeSeconds = 10 } }
    function New-TestFolder {
        $p = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '\2210345_CSE216')
        New-Item -ItemType Directory -Force $p | Out-Null
        return $p
    }
}

Describe 'Test-GeekbenchUrl' {
    It 'accepts a public CPU result link' { Test-GeekbenchUrl 'https://browser.geekbench.com/v6/cpu/12345678' | Should -BeTrue }
    It 'rejects non-geekbench links' -ForEach @(
        @{ u = 'http://browser.geekbench.com/v6/cpu/1' }, @{ u = 'https://evil.example/v6/cpu/1' },
        @{ u = 'https://browser.geekbench.com/v6/cpu/1?x' }, @{ u = 'https://browser.geekbench.com/v5/cpu/1' },
        @{ u = 'https://browser.geekbench.com/v6/cpu/1/claim?key=abc' }, @{ u = '' }
    ) { Test-GeekbenchUrl $u | Should -BeFalse }
}

Describe 'ConvertFrom-GeekbenchOutput' {
    It 'finds the result link and scores, not the claim link' {
        $out = @'
Uploading results to the Geekbench Browser. This could take a minute or two
depending on the speed of your internet connection.

Upload succeeded. Visit the following link and view your results online:

  https://browser.geekbench.com/v6/cpu/9876543

Visit the following link and add this result to your profile:

  https://browser.geekbench.com/v6/cpu/9876543/claim?key=123456

  Single-Core Score             2311
  Multi-Core Score             11807
'@
        $r = ConvertFrom-GeekbenchOutput $out
        $r.Url | Should -Be 'https://browser.geekbench.com/v6/cpu/9876543'
        $r.ClaimUrl | Should -Match '/claim\?key='
        $r.Single | Should -Be 2311
        $r.Multi | Should -Be 11807
    }
}

Describe 'Invoke-BenchStage' {
    It 'upload failure keeps measurements and marks link missing' {
        $f = New-TestFolder
        Mock Invoke-Geekbench { throw 'offline' }
        $r = Invoke-BenchStage -Stage Before -Folder $f
        $r.Links.Count | Should -Be 0
        (Get-AssignmentState $f).stages.benchBefore.data.linkMissing | Should -BeTrue
    }
    It 'BEFORE: two runs with a 60 s cool-down between them' {
        $f = New-TestFolder
        $script:n = 0
        Mock Invoke-Geekbench { $script:n++; "https://browser.geekbench.com/v6/cpu/10$($script:n)`n Single-Core Score 1000`n Multi-Core Score 4000" }
        $r = Invoke-BenchStage -Stage Before -Folder $f
        $r.Links.Count | Should -Be 2
        Should -Invoke Start-Sleep -ParameterFilter { $Seconds -eq 60 } -Times 1 -Exactly
        (Get-AssignmentState $f).stages.benchBefore.data.linkMissing | Should -BeFalse
    }
    It 'AFTER: one run, no cool-down, and the link is not reported as missing' {
        $f = New-TestFolder
        Mock Invoke-Geekbench { "https://browser.geekbench.com/v6/cpu/201`n Single-Core Score 1000`n Multi-Core Score 4000" }
        $r = Invoke-BenchStage -Stage After -Folder $f
        $r.Links.Count | Should -Be 1
        Should -Invoke Start-Sleep -Times 0 -Exactly
        $s = Get-AssignmentState $f
        $s.stages.benchAfter.data.linkMissing | Should -BeFalse
        Test-Path (Join-Path $f 'data\bench-after.json') | Should -BeTrue
    }
    It 'runs Geekbench once more after a crash, following a cool-down' {
        $f = New-TestFolder
        $script:n = 0
        Mock Invoke-Geekbench { $script:n++; if ($script:n -eq 1) { throw 'Geekbench exit code -1073741819' }; "https://browser.geekbench.com/v6/cpu/30$($script:n)`n Single-Core Score 1000`n Multi-Core Score 4000" }
        $r = Invoke-BenchStage -Stage After -Folder $f
        $r.Links.Count | Should -Be 1
        $r.LinkMissing | Should -BeFalse
        Should -Invoke Start-Sleep -ParameterFilter { $Seconds -eq 60 } -Times 1 -Exactly
    }
    It 'gives up after a second crash' {
        Mock Invoke-Geekbench { throw 'Geekbench exit code -1073741819' }
        $r = Invoke-BenchStage -Stage After -Folder (New-TestFolder)
        $r.LinkMissing | Should -BeTrue
        Should -Invoke Invoke-Geekbench -Times 2 -Exactly
    }
    It 'does not repeat the benchmark for an ordinary failure such as no internet' {
        Mock Invoke-Geekbench { throw 'Geekbench exit code -1' }   # what Geekbench 6 returns offline
        $null = Invoke-BenchStage -Stage After -Folder (New-TestFolder)
        Should -Invoke Invoke-Geekbench -Times 1 -Exactly
    }
    It 'claim links stay in local-only' {
        $f = New-TestFolder
        Mock Invoke-Geekbench { "https://browser.geekbench.com/v6/cpu/77`nhttps://browser.geekbench.com/v6/cpu/77/claim?key=9`n Single-Core Score 1`n Multi-Core Score 2" }
        $null = Invoke-BenchStage -Stage Before -Folder $f
        (Get-Content -Raw (Join-Path $f 'data\bench-before.json')) | Should -Not -Match 'claim'
        (Get-Content -Raw (Join-Path $f 'local-only\geekbench-claim-links.txt')) | Should -Match 'claim'
    }
}

Describe 'Typed Geekbench scores' {
    BeforeAll { . "$PSScriptRoot\..\lib\Ui.ps1" }
    BeforeEach { Mock Start-Process { } }
    It 'asks for the scores from the result page when Geekbench does not print them' {
        Mock Invoke-GeekbenchRun { [pscustomobject]@{ Index = $Index; Url = "https://browser.geekbench.com/v6/cpu/5$Index"; ClaimUrl = $null; Single = $null; Multi = $null; Utc = 'x' } }
        $script:q = New-Object System.Collections.Queue
        foreach ($a in '1200', 'abc', '5800', '1210', '5824') { $script:q.Enqueue($a) }
        Mock Read-TypedAnswer { $script:q.Dequeue() }
        $r = Invoke-BenchStage -Stage Before -Folder (New-TestFolder)
        $r.Links[0].single | Should -Be 1200
        $r.Links[0].multi | Should -Be 5800
        $r.Links[1].single | Should -Be 1210
        $r.Links[1].multi | Should -Be 5824
        $r.Links[0].scoresTyped | Should -BeTrue
    }
    It 'keeps printed scores without asking' {
        Mock Invoke-GeekbenchRun { [pscustomobject]@{ Index = $Index; Url = "https://browser.geekbench.com/v6/cpu/6$Index"; ClaimUrl = $null; Single = 1000; Multi = 4000; Utc = 'x' } }
        Mock Read-TypedAnswer { '1' }
        $r = Invoke-BenchStage -Stage Before -Folder (New-TestFolder)
        Should -Invoke Read-TypedAnswer -Times 0 -Exactly
        $r.Links[0].scoresTyped | Should -BeFalse
    }
}
