BeforeDiscovery {
    $script:root = Split-Path $PSScriptRoot -Parent
}
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:ps1 = Get-ChildItem -Path $script:root -Recurse -Filter *.ps1 | Where-Object { $_.FullName -notmatch '\\\.superpowers\\|\\grading\\' }
}

Describe 'Repo rules' {
    It 'all ps1 files are ASCII' {
        $bad = foreach ($f in $script:ps1) { if ([IO.File]::ReadAllBytes($f.FullName) | Where-Object { $_ -gt 127 } | Select-Object -First 1) { $f.Name } }
        $bad | Should -BeNullOrEmpty
    }
    It 'never uses iex/Invoke-Expression/DownloadString/Start-Transcript/manage-bde protectors' {
        $src = $script:ps1 | Where-Object { $_.Name -notlike '*.Tests.ps1' }
        if (-not $src) { Set-ItResult -Skipped -Because 'no scripts yet'; return }
        Select-String -Path $src.FullName -Pattern '\biex\b|Invoke-Expression|DownloadString|Start-Transcript|-protectors' | Should -BeNullOrEmpty
    }
    It 'never disables Defender or Smart App Control' {
        $src = $script:ps1 | Where-Object { $_.Name -notlike '*.Tests.ps1' }
        if (-not $src) { Set-ItResult -Skipped -Because 'no scripts yet'; return }
        Select-String -Path $src.FullName -Pattern 'Set-MpPreference|DisableRealtimeMonitoring' | Should -BeNullOrEmpty
    }
    It 'reads the Smart App Control state in one place and never writes it' {
        $src = $script:ps1 | Where-Object { $_.Name -notlike '*.Tests.ps1' }
        $hits = @(Select-String -Path $src.FullName -Pattern 'VerifiedAndReputablePolicyState')
        $hits.Count | Should -Be 1
        $hits[0].Line | Should -Match 'Get-ItemProperty'
        $hits[0].Line | Should -Not -Match 'Set-|New-|Remove-|reg(\.exe)? '
    }
    It 'every script parses without errors' {
        $bad = foreach ($f in $script:ps1) {
            $tok = $null; $err = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tok, [ref]$err)
            if ($err) { "$($f.Name): $($err[0].Message)" }
        }
        $bad | Should -BeNullOrEmpty
    }
    It 'every step file loads lib\Step.ps1 and has the relaunch guard' {
        foreach ($f in (Get-ChildItem (Join-Path $script:root 'steps') -Filter *.ps1)) {
            $t = Get-Content -Raw $f.FullName
            $t | Should -Match ([regex]::Escape('lib\Step.ps1'))
            $t | Should -Match 'Invoke-InWindowsPowerShell'
        }
    }
    It 'every command used by the step files and libraries exists after loading lib\Step.ps1' {
        $probe = Join-Path $TestDrive 'probe.ps1'
        $lines = @(
            ('. "{0}"' -f (Join-Path $script:root 'lib\Step.ps1')),
            ('. "{0}"' -f (Join-Path $script:root 'lib\Orchestrator.ps1')),
            'foreach ($f in $args) {',
            '  $ast = [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$null)',
            '  $own = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object Name)',
            '  $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } |',
            '    Where-Object { $_ -and $_ -match ''^[A-Za-z]+-[A-Za-z]+$'' -and $own -notcontains $_ -and -not (Get-Command $_ -ErrorAction SilentlyContinue) } |',
            '    ForEach-Object { (Split-Path $f -Leaf) + '': '' + $_ }',
            '}'
        )
        Set-Content -Path $probe -Value $lines -Encoding ASCII
        $files = @(Get-ChildItem (Join-Path $script:root 'steps'), (Join-Path $script:root 'lib') -Filter *.ps1 | ForEach-Object FullName) + (Join-Path $script:root 'Run-Assignment.ps1')
        $missing = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $probe @files 2>&1
        $missing | Sort-Object -Unique | Should -BeNullOrEmpty
    }
    It 'has .gitattributes forcing CRLF for ps1' {
        Get-Content (Join-Path $script:root '.gitattributes') | Should -Contain '*.ps1 text eol=crlf'
    }
}
