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
        Select-String -Path $src.FullName -Pattern 'Set-MpPreference|DisableRealtimeMonitoring|VerifiedAndReputablePolicyState' | Should -BeNullOrEmpty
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
    It 'has .gitattributes forcing CRLF for ps1' {
        Get-Content (Join-Path $script:root '.gitattributes') | Should -Contain '*.ps1 text eol=crlf'
    }
}
