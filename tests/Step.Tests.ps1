BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
}

Describe 'Invoke-Step administrator guard' {
    It 'stops before the step body when the window is not elevated' {
        $probe = Join-Path $TestDrive 'probe.ps1'
        Set-Content -Path $probe -Encoding ASCII -Value @(
            ('. "{0}"' -f (Join-Path $script:root 'lib\Step.ps1')),
            'function Test-IsAdmin { return $false }',
            'Invoke-Step -Body { Write-Host "BODY RAN" }'
        )
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $probe 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 1
        $out | Should -Not -Match 'BODY RAN'
        $out | Should -Match 'administrator'
    }
    It 'runs the step body when elevated' {
        $probe = Join-Path $TestDrive 'probe2.ps1'
        Set-Content -Path $probe -Encoding ASCII -Value @(
            ('. "{0}"' -f (Join-Path $script:root 'lib\Step.ps1')),
            'function Test-IsAdmin { return $true }',
            'Invoke-Step -Body { Write-Host "BODY RAN" }'
        )
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $probe 2>&1 | Out-String
        $out | Should -Match 'BODY RAN'
    }
}
