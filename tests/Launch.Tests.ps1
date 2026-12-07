# Starting the assignment without typing a command (START-HERE.cmd, or Run with PowerShell): the window must
# never close before the message can be read, and a normal window must ask for administrator rights.
BeforeAll {
    $script:root = Split-Path $PSScriptRoot -Parent
    function New-ReleaseCopy {
        param([string]$Name, [string]$Override = '')
        $d = Join-Path $TestDrive $Name
        New-Item -ItemType Directory -Force (Join-Path $d 'profile\CSE216') | Out-Null
        Copy-Item (Join-Path $script:root 'Run-Assignment.ps1'), (Join-Path $script:root 'lib'), (Join-Path $script:root 'steps') $d -Recurse
        Set-Content (Join-Path $d 'profile\CSE216\current-id.txt') '2210345' -NoNewline
        Add-Content (Join-Path $d 'lib\Orchestrator.ps1') ("`r`n" + $Override)
        return $d
    }
    function Invoke-Launch {
        param([string]$Dir, [string[]]$Before = @())
        $savedProfile = $env:USERPROFILE; $savedAnswers = $env:CSE216_TEST_ANSWERS
        try {
            $env:USERPROFILE = Join-Path $Dir 'profile'; $env:CSE216_TEST_ANSWERS = $null; $env:CSE216_PAGE = '0'
            $cmd = ($Before + "& '$Dir\Run-Assignment.ps1'; exit `$LASTEXITCODE") -join '; '
            $out = '' | & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $cmd 2>&1 | Out-String
            return [pscustomobject]@{ Out = $out; Code = $LASTEXITCODE }
        } finally { $env:USERPROFILE = $savedProfile; $env:CSE216_TEST_ANSWERS = $savedAnswers; $env:CSE216_PAGE = $null }
    }
}

Describe 'Run-Assignment start' {
    It 'opened inside the ZIP (no lib folder): says Extract All and keeps the window open' {
        $d = Join-Path $TestDrive 'single'; New-Item -ItemType Directory $d | Out-Null
        Copy-Item (Join-Path $script:root 'Run-Assignment.ps1') $d
        $r = Invoke-Launch $d
        $r.Code | Should -Be 1
        $r.Out | Should -Match 'Extract All'
        $r.Out | Should -Match 'Press Enter to close'
    }
    It 'restricted PowerShell mode: says so and keeps the window open' {
        $r = Invoke-Launch (New-ReleaseCopy 'clm') -Before "`$ExecutionContext.SessionState.LanguageMode = 'ConstrainedLanguage'"
        $r.Out | Should -Match 'different personal Windows PC'
        $r.Out | Should -Match 'Press Enter to close'
    }
    It 'a step that stops keeps the window open and keeps the exit code' {
        $r = Invoke-Launch (New-ReleaseCopy 'stop' 'function Test-IsAdmin { $true }; function Invoke-Assignment { Write-Host "STEP STOPPED"; return 1 }')
        $r.Code | Should -Be 1
        $r.Out | Should -Match '(?s)STEP STOPPED.*Press Enter to close'
    }
    It 'an unexpected error is shown and keeps the window open' {
        $r = Invoke-Launch (New-ReleaseCopy 'error' 'function Test-IsAdmin { $true }; function Invoke-Assignment { throw "BOOM" }')
        $r.Code | Should -Be 1
        $r.Out | Should -Match '(?s)BOOM.*Press Enter to close'
    }
    It 'a normal window asks for administrator rights and runs no step itself' {
        $o = 'function Test-IsAdmin { $false }; function Invoke-Assignment { Write-Host "STEP RAN"; return 0 }; function Start-Process { param($FilePath, $ArgumentList, $Verb) Write-Host "START $Verb $ArgumentList" }'
        $r = Invoke-Launch (New-ReleaseCopy 'with space' $o)
        $r.Code | Should -Be 0
        $r.Out | Should -Match 'START RunAs .*-File "[^"]*with space\\Run-Assignment\.ps1"'
        $r.Out | Should -Not -Match 'STEP RAN'
    }
    It 'choosing No in the administrator prompt is explained and keeps the window open' {
        $o = 'function Test-IsAdmin { $false }; function Start-Process { throw "The operation was canceled by the user." }'
        $r = Invoke-Launch (New-ReleaseCopy 'no' $o)
        $r.Code | Should -Be 1
        $r.Out | Should -Match '(?s)choose Yes.*Press Enter to close'
    }
}

Describe 'START-HERE.cmd' {
    # Windows 11 "Run with PowerShell" does not bypass the default script policy, so it can never start the script.
    It 'starts the script although the script policy is Restricted' {
        $d = New-ReleaseCopy 'cmd (1) & x' 'function Test-IsAdmin { $true }; function Invoke-Assignment { Write-Host "STEP RAN"; return 0 }'
        Copy-Item (Join-Path $script:root 'START-HERE.cmd') $d
        $savedProfile = $env:USERPROFILE; $savedPolicy = $env:PSExecutionPolicyPreference; $savedAnswers = $env:CSE216_TEST_ANSWERS; $savedPage = $env:CSE216_PAGE
        try {
            $env:USERPROFILE = Join-Path $d 'profile'; $env:PSExecutionPolicyPreference = 'Restricted'; $env:CSE216_TEST_ANSWERS = $null; $env:CSE216_PAGE = '0'
            $out = '' | & (Join-Path $d 'START-HERE.cmd') 2>&1 | Out-String
        } finally { $env:USERPROFILE = $savedProfile; $env:PSExecutionPolicyPreference = $savedPolicy; $env:CSE216_TEST_ANSWERS = $savedAnswers; $env:CSE216_PAGE = $savedPage }
        $out | Should -Match '(?s)STEP RAN.*Press Enter to close'
    }
    It 'opened inside the ZIP: says Extract All and waits' {
        $d = Join-Path $TestDrive 'cmdonly'; New-Item -ItemType Directory $d | Out-Null
        Copy-Item (Join-Path $script:root 'START-HERE.cmd') $d
        $out = '' | & (Join-Path $d 'START-HERE.cmd') 2>&1 | Out-String
        $out | Should -Match '(?s)Extract All.*Press any key'
    }
}
