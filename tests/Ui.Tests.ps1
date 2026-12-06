BeforeAll {
    . "$PSScriptRoot\..\lib\Ui.ps1"
}

Describe 'Format-HeaderCard' {
    It 'header row 1 matches the approved layout' {
        $l = Format-HeaderCard -Step 3 -StudentId '2210345'
        ($l[1] -replace '^\W+', '') | Should -Match '^CSE 216   \|   PC OPTIMIZATION ASSIGNMENT   \|   ID 2210345\s+STEP 3 OF 9'
        $l | Where-Object { $_ -match 'NOW\s+Step 3: Measure before' } | Should -Not -BeNullOrEmpty
    }
    It 'every line is exactly 76 columns' {
        Format-HeaderCard 9 '2210345' -ExtraRows @((Format-CardRow 'PC' 'Laptop')) | ForEach-Object { $_.Length | Should -Be 76 }
    }
    It 'uses box-drawing corners' {
        $l = Format-HeaderCard 1 '2210345'
        $l[0][0] | Should -Be ([char]0x250C)
        $l[-1][-1] | Should -Be ([char]0x2518)
    }
    It 'adds extra rows inside the card' {
        $l = Format-HeaderCard 1 '2210345' -ExtraRows @((Format-CardRow 'RELEASE' 'v2026-autumn'))
        $l | Where-Object { $_ -match 'RELEASE\s+v2026-autumn' } | Should -Not -BeNullOrEmpty
    }
    It 'step names are the exact list' {
        $StepNames | Should -Be @('Checks', 'Restore point', 'Measure before', 'Debloat', 'Startup apps', 'Optional tweaks', 'Prediction', 'Measure after', 'Report and submit')
    }
}

Describe 'Format-ProgressRow' {
    It 'progress row for step 3' { Format-ProgressRow 3 | Should -Match 'Step 3 of 9 in progress .* Next: Debloat' }
    It 'step 9 points to Classroom' { Format-ProgressRow 9 | Should -Match 'Next: upload to Classroom' }
    It 'has 3 filled and 6 empty squares' {
        $r = Format-ProgressRow 3
        ([regex]::Matches($r, [string][char]0x25A0)).Count | Should -Be 3
        ([regex]::Matches($r, [string][char]0x25A1)).Count | Should -Be 6
    }
}

Describe 'Format-WarningBox' {
    It 'shows all fields and fits 76 columns' {
        $l = Format-WarningBox -Title 'TURN OFF ANIMATIONS' -Disables 'Window and menu animations' -Risk 'No security risk.' -Undo 'Settings > Accessibility > Visual effects > Animation effects: On, which is a long line that must wrap' -Default 'Animations stay ON unless you choose this.'
        $l | ForEach-Object { $_.Length | Should -Be 76 }
        ($l -join "`n") | Should -Match 'OPTIONAL .* Not required .* No extra marks'
        ($l -join "`n") | Should -Match 'HOW TO UNDO'
    }
}

Describe 'Format-Stamp' {
    It 'formats <k>' -ForEach @(@{ k = 'OK'; p = '^  \[ OK \]   hi$' }, @{ k = 'NOTE'; p = '^  \[NOTE\]   hi$' }, @{ k = 'STOP'; p = '^  \[STOP\]   hi$' }, @{ k = 'COMPLETE'; p = '^  COMPLETE   hi$' }) {
        Format-Stamp -Kind $k -Text 'hi' | Should -Match $p
    }
}

Describe 'Format-Bar' {
    It 'is 50 cells' {
        $b = Format-Bar -Fraction 0.5
        $b.Length | Should -Be 50
        ([regex]::Matches($b, [string][char]0x2588)).Count | Should -Be 25
    }
}

Describe 'Read-TypedAnswer' {
    BeforeEach { $script:i = 0; $env:CSE216_TEST_ANSWERS = $null }
    It 'Read-TypedAnswer re-prompts on invalid input' {
        Mock Write-Host { }
        Mock Read-Host { $script:i++; @('maybe', 'yes')[$script:i - 1] }
        Read-TypedAnswer 'x' @('YES', 'SKIP') | Should -Be 'YES'
        Should -Invoke Read-Host -Times 2 -Exactly
    }
    It 'accepts free text when no allowed list is given' {
        Mock Write-Host { }
        Mock Read-Host { '  2210345 ' }
        Read-TypedAnswer 'id' | Should -Be '2210345'
    }
    It 'reads from the test answer file when CSE216_TEST_ANSWERS is set' {
        $p = Join-Path $TestDrive 'answers.json'
        '{"rules":[{"match":"recovery key","answer":"SAVED"},{"match":"YES or SKIP","answer":"skip"}]}' | Set-Content -Path $p -Encoding ASCII
        $env:CSE216_TEST_ANSWERS = $p
        Mock Write-Host { }
        Mock Read-Host { throw 'should not prompt' }
        Read-TypedAnswer 'Type YES or SKIP' @('YES', 'SKIP') | Should -Be 'SKIP'
        Read-TypedAnswer 'Type SAVED when your recovery key is saved' @('SAVED') | Should -Be 'SAVED'
        $env:CSE216_TEST_ANSWERS = $null
    }
    It 'throws in test mode when no rule matches' {
        $p = Join-Path $TestDrive 'answers2.json'
        '{"rules":[]}' | Set-Content -Path $p -Encoding ASCII
        $env:CSE216_TEST_ANSWERS = $p
        Mock Write-Host { }
        { Read-TypedAnswer 'Type YES' @('YES') } | Should -Throw
        $env:CSE216_TEST_ANSWERS = $null
    }
}

Describe 'Wait-Enter in test mode' {
    AfterEach { $env:CSE216_TEST_ANSWERS = $null; $env:CSE216_TEST_PAUSE_SECONDS = $null }
    It 'returns at once without a pause setting' {
        Mock Write-Host { }; Mock Start-Sleep { }
        $env:CSE216_TEST_ANSWERS = 'x.json'
        Wait-Enter 'Press Enter'
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }
    It 'pauses for the tester when CSE216_TEST_PAUSE_SECONDS is set' {
        Mock Write-Host { }; Mock Start-Sleep { }
        $env:CSE216_TEST_ANSWERS = 'x.json'; $env:CSE216_TEST_PAUSE_SECONDS = '45'
        Wait-Enter 'Press Enter'
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 45 }
    }
}
