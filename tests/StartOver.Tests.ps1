# Starting again from step 1, and one set of step numbers everywhere.
BeforeAll {
    . "$PSScriptRoot\..\lib\Step.ps1"
    . "$PSScriptRoot\..\lib\Orchestrator.ps1"
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:profileWas = $env:USERPROFILE
}
AfterAll { $env:USERPROFILE = $script:profileWas; if (Get-Variable CSE216Page -Scope Global -ErrorAction SilentlyContinue) { $global:CSE216Page.Folder = '' } }

Describe 'Start over' {
    BeforeEach {
        $env:USERPROFILE = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:f = Join-Path $env:USERPROFILE 'CSE216\2210345_CSE216'
        New-Item -ItemType Directory -Force $script:f | Out-Null
        Set-Content (Get-CurrentIdFile) '2210345'
        (Get-PageTable).Folder = $script:f
    }
    It 'is offered only when there is progress' {
        (Get-StartOverInfo).Can | Should -BeFalse
        Set-StageComplete $script:f 'check' -Data @{ geekbenchPreinstalled = $false }
        (Get-StartOverInfo).Can | Should -BeTrue
        (Get-StartOverInfo).Cleaned | Should -BeFalse
        Set-StageComplete $script:f 'debloat'
        (Get-StartOverInfo).Cleaned | Should -BeTrue
    }
    It 'never counts Geekbench from this assignment as the student''s own' {
        Set-StageComplete $script:f 'check' -Data @{ geekbenchPreinstalled = $false }
        Set-StageComplete $script:f 'cleanup'
        $null = Reset-Assignment -Folder $script:f
        (Get-PreviousAttempt)['geekbenchPreinstalled'] | Should -Be $false
        (Get-PreviousAttempt)['geekbenchPreinstalled'] | Should -Not -BeNullOrEmpty -Because '$null would look for Geekbench again'
    }
    It 'also works on the screen that asks for a skipped restart' {
        $t = Get-Content -Raw "$script:root\Run-Assignment.ps1"
        $t.IndexOf('Complete-Run -Folder') | Should -BeLessThan $t.IndexOf("-notlike 'StartOver*'")
    }
    It 'keeps the old files and remembers what the next attempt needs' {
        Set-StageComplete $script:f 'check' -Data @{ geekbenchPreinstalled = $false }
        Set-StageComplete $script:f 'restorePoint' -Data @{ ok = $true; createdUtc = '2026-12-08T01:02:03Z'; throttleOverridden = $true; throttlePrevious = 1440 }
        Set-StageComplete $script:f 'debloat'
        $to = Reset-Assignment -Folder $script:f
        Test-Path $script:f | Should -BeFalse
        Test-Path (Join-Path $to 'state.json') | Should -BeTrue
        Test-Path (Get-CurrentIdFile) | Should -BeFalse
        $p = Get-PreviousAttempt
        $p['attempts'] | Should -Be 1; $p['cleaned'] | Should -BeTrue; $p['geekbenchPreinstalled'] | Should -BeFalse
        $p['throttleOverridden'] | Should -BeTrue; $p['throttlePrevious'] | Should -Be 1440
    }
    It 'survives a second start over before step 1 is finished' {
        Set-StageComplete $script:f 'check' -Data @{ geekbenchPreinstalled = $false }
        Set-StageComplete $script:f 'restorePoint' -Data @{ ok = $true; createdUtc = '2026-12-08T01:02:03Z'; throttleOverridden = $true; throttlePrevious = $null }
        Set-StageComplete $script:f 'debloat'
        $null = Reset-Assignment -Folder $script:f
        Start-Sleep -Seconds 1
        New-Item -ItemType Directory -Force $script:f | Out-Null
        Set-StageComplete $script:f 'check' -Data @{ geekbenchPreinstalled = $false; attempt = 2; cleanedBefore = $true }
        $null = Reset-Assignment -Folder $script:f
        $p = Get-PreviousAttempt
        $p['attempts'] | Should -Be 2; $p['cleaned'] | Should -BeTrue; $p['restorePoint'] | Should -Not -BeNullOrEmpty; $p['throttleOverridden'] | Should -BeTrue
    }
    It 'keeps the first restore point if Windows still has it, and makes a new one if not' {
        $utc = [DateTime]::SpecifyKind([DateTime]'2026-12-08T01:02:03', 'Utc')
        $prev = @{ restorePoint = '2026-12-08T01:02:03Z'; throttleOverridden = $true; throttlePrevious = $null }
        Mock Get-ComputerRestorePoint { [pscustomobject]@{ Description = 'CSE216-Before-Tweaks'; CreationTime = $utc } }
        $k = Get-KeptRestorePoint -Previous $prev
        $k.Ok | Should -BeTrue; $k.CreatedUtc | Should -Be '2026-12-08T01:02:03Z'; $k.ThrottleOverridden | Should -BeTrue
        Mock Get-ComputerRestorePoint { }
        Get-KeptRestorePoint -Previous $prev | Should -BeNullOrEmpty
        Get-KeptRestorePoint -Previous $null | Should -BeNullOrEmpty
    }
    It 'passes the start-over signal to the launcher' {
        Mock Read-TypedAnswer { throw (New-StartOverError) }
        Set-StageComplete $script:f 'report'
        { Invoke-AssignmentRun -Folder $script:f -StudentId '2210345' -Runner { 0 } } | Should -Throw -ErrorId 'StartOver*'
        Remove-Item (Join-Path $script:f 'state.json')
        Invoke-AssignmentRun -Folder $script:f -StudentId '2210345' -Runner { 3 } | Should -Be 3
    }
}

Describe 'Step numbers' {
    It 'are the same six in the window, the page and the instructions' {
        $StepNames.Count | Should -Be 6
        $page = Get-Content -Raw (Join-Path $script:root 'page\index.html')
        $page | Should -Match ([regex]::Escape("const STEPS = ['" + ($StepNames -join "', '") + "'];"))
        $guide = Get-Content -Raw (Join-Path $script:root 'INSTRUCTIONS.html')
        $readme = Get-Content -Raw (Join-Path $script:root 'README.md')
        for ($i = 1; $i -le 6; $i++) {
            $guide | Should -Match "<h2>$i $($StepNames[$i - 1])</h2>"
            $guide | Should -Match "<th>$i $($StepNames[$i - 1])</th>"
            $readme | Should -Match ([regex]::Escape("| **$i $($StepNames[$i - 1])** |"))
        }
    }
    It 'never mention a step above 6 or an old command' {
        $files = @(Get-ChildItem (Join-Path $script:root 'steps'), (Join-Path $script:root 'lib'), (Join-Path $script:root 'page') -File) + @(Get-ChildItem $script:root -File | Where-Object Extension -in '.md', '.html', '.ps1', '.cmd')
        $files | Select-String -Pattern '\bsteps? [7-9]\b|of 9\b|same command|steps\\0[0-9]' | Should -BeNullOrEmpty
    }
    It 'window and page show the same number in every step file' {
        foreach ($f in Get-ChildItem (Join-Path $script:root 'steps') -Filter *.ps1) {
            $t = Get-Content -Raw $f.FullName
            $w = @([regex]::Matches($t, 'Write-HeaderCard -Step (\d)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
            $p = @([regex]::Matches($t, 'Set-PageScreen (\d)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
            if ($w.Count -and $p.Count) { ($w -join ',') | Should -Be ($p -join ',') -Because $f.Name }
        }
    }
}

Describe 'Answer length' {
    It 'is 30 words for every long answer' {
        foreach ($k in 'STARTUP', 'Q1', 'Q2') { (Get-ReflectionMinWords)[$k] | Should -Be 30 }
        (Get-PredictionMinWords)['PREDICTION'] | Should -Be 30
    }
}
