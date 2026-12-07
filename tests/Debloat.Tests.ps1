BeforeAll {
    . "$PSScriptRoot\..\lib\State.ps1"
    . "$PSScriptRoot\..\lib\Ui.ps1"
    . "$PSScriptRoot\..\lib\Tools.ps1"
    . "$PSScriptRoot\..\lib\Debloat.ps1"
    $script:paramsPath = Join-Path $PSScriptRoot '..\configs\win11debloat-params.json'
    $script:params = Get-Content -Raw $script:paramsPath | ConvertFrom-Json
    Mock Get-BootInfo { [pscustomobject]@{ bootId = 'seq:1'; bootSeq = 1; lastBootUtc = '2026-12-06T00:00:00Z'; uptimeSeconds = 10 } }
    function New-TestFolder {
        $p = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '\2210345_CSE216')
        New-Item -ItemType Directory -Force $p | Out-Null
        return $p
    }
    function Set-DebloatMocks {
        Mock Write-Host { }
        Mock Read-TypedAnswer { 'YES' }
        Mock Assert-ToolHash { }
        Mock Assert-ToolTree { }
        Mock Get-InstalledAppNames { @('Microsoft.BingNews', 'Microsoft.WindowsCalculator') }
        Mock Test-DebloatApplied { $true }
        $script:args = $null
        Mock Invoke-Win11Debloat { param($Arguments, $LogPath) $script:args = $Arguments; 0 }
        Mock Set-EdgeBackgroundOff { }
    }
}

Describe 'Invoke-DebloatStep' {
    BeforeEach { Set-DebloatMocks }
    It 'shows humanList before running and requires YES' {
        $f = New-TestFolder
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        Should -Invoke Read-TypedAnswer -Times 1 -Exactly
        Should -Invoke Write-Host -ParameterFilter { $Object -match 'Removes app' }
    }
    It 'does not run when the student types NO' {
        Mock Read-TypedAnswer { 'NO' }
        $f = New-TestFolder
        { Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath } | Should -Throw '*cancelled*'
        Should -Invoke Invoke-Win11Debloat -Times 0 -Exactly
    }
    It 'invokes with exactly the signed-off parameters and never the default switch' {
        $f = New-TestFolder
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        $script:args | Should -Be $script:params.parameters
        $script:args | Should -Not -Contain '-RunDefaults'
        $script:args | Should -Not -Contain '-CreateRestorePoint'
    }
    It 'game recording and update sharing are on the list, and Edge background running is turned off once' {
        $f = New-TestFolder
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        $script:args | Should -Contain '-DisableDVR'
        $script:args | Should -Contain '-DisableDeliveryOptimization'
        Should -Invoke Set-EdgeBackgroundOff -Times 1 -Exactly
        ($script:params.humanList -join '|') | Should -Match 'Stop Microsoft Edge running in the background'
        ($script:params.humanList -join '|') | Should -Match 'game/screen recording'
        ($script:params.humanList -join '|') | Should -Match 'sharing downloaded updates'
    }
    It 'Set-EdgeBackgroundOff writes the two Edge policies and nothing else' {
        $k = "TestRegistry:\Edge$(Get-Random)"
        & (Get-Command Set-EdgeBackgroundOff -CommandType Function).ScriptBlock -Key $k
        $p = Get-ItemProperty $k
        $p.StartupBoostEnabled | Should -Be 0
        $p.BackgroundModeEnabled | Should -Be 0
        (Get-Item $k).ValueCount | Should -Be 2
    }
    It 're-verifies the hash right before execution' {
        $f = New-TestFolder
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        Should -Invoke Assert-ToolHash -Times 1 -Exactly
        Should -Invoke Assert-ToolTree -Times 1 -Exactly
    }
    It 'resumes after interruption at ran without re-running' {
        $f = New-TestFolder
        Set-Substage -Folder $f -Stage 'debloat' -Value 'ran'
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        Should -Invoke Invoke-Win11Debloat -Times 0 -Exactly
        (Get-AssignmentState $f).stages.Contains('debloat') | Should -BeTrue
    }
    It 'resumes after interruption at confirmed and runs without asking again' {
        $f = New-TestFolder
        Set-Substage -Folder $f -Stage 'debloat' -Value 'confirmed'
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        Should -Invoke Read-TypedAnswer -Times 0 -Exactly
        Should -Invoke Invoke-Win11Debloat -Times 1 -Exactly
    }
    It 'records sub-stages and the app list' {
        $f = New-TestFolder
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        Get-Substage -Folder $f -Stage 'debloat' | Should -Be 'verified'
        Test-Path (Join-Path $f 'data\debloat.json') | Should -BeTrue
    }
    It 'a non-zero exit code stops the step' {
        Mock Invoke-Win11Debloat { 5 }
        $f = New-TestFolder
        { Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath } | Should -Throw '*exit code 5*'
        (Get-AssignmentState $f).stages.Contains('debloat') | Should -BeFalse
    }
}

Describe 'Signed-off parameter list' {
    It 'params file contains no excluded item' {
        ($script:params.humanList -join ' ') | Should -Not -Match 'Spooler|Printer|Printing|Fax|Hibernat|Fast Startup|Animation|Visual effect|Restore point'
        $script:params.parameters | Should -Not -Contain '-DisableFastStartup'
        $script:params.parameters | Should -Not -Contain '-DisableAnimations'
        $script:params.parameters | Should -Not -Contain '-DisableAISvcAutoStart'
    }
    It 'keeps apps that hold the student''s own data' {
        $apps = ($script:params.parameters[[array]::IndexOf($script:params.parameters, '-Apps') + 1]) -split ','
        foreach ($k in 'Microsoft.MicrosoftStickyNotes', 'Microsoft.Office.OneNote', 'MSTeams', 'SpotifyAB.SpotifyMusic') { $apps | Should -Not -Contain $k }
    }
}
