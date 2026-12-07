# lib/Step.ps1 - loads the libraries and holds what every step file shares.
Set-StrictMode -Version 2.0
. "$PSScriptRoot\State.ps1"
. "$PSScriptRoot\Ui.ps1"
. "$PSScriptRoot\Checks.ps1"
. "$PSScriptRoot\Tools.ps1"
. "$PSScriptRoot\Restore.ps1"
. "$PSScriptRoot\Measure.ps1"
. "$PSScriptRoot\Startup.ps1"
. "$PSScriptRoot\Debloat.ps1"
. "$PSScriptRoot\Answers.ps1"
. "$PSScriptRoot\Report.ps1"
. "$PSScriptRoot\StartOver.ps1"

function Get-CurrentIdFile { return (Join-Path $env:USERPROFILE 'CSE216\current-id.txt') }

function Resolve-StudentId {
    param([string]$StudentId)
    $f = Get-CurrentIdFile
    if (-not $StudentId -and (Test-Path $f)) {
        $saved = (Get-Content -Raw -Encoding UTF8 $f).Trim()
        if (Test-StudentId $saved) { return $saved }
    }
    $bad = ''
    while (-not (Test-StudentId $StudentId)) {
        Set-PageScreen 1 'Welcome' 'read' @('You will measure your PC, clean it up, and measure it again. This page guides you through every step.', 'Allow 1 to 1.5 hours. You can stop and continue later. Back up your coursework first, and keep a laptop plugged in.', 'Your report includes your hardware details, such as processor, memory, graphics card and disks. It never includes serial numbers.', $(if ((Get-Command Get-PreviousFile -ErrorAction SilentlyContinue) -and (Test-Path -LiteralPath (Get-PreviousFile))) { 'You are starting over. Your earlier files are in the folder old-attempts.' }))
        if ($StudentId) { Write-Host '  A student ID is exactly 7 digits, for example 2210345.' -ForegroundColor Yellow }
        $StudentId = Read-TypedAnswer 'Type your 7-digit student ID' -Page @{ Label = 'Your 7-digit student ID'; Hint = 'For example 2210345'; Pattern = '^[0-9]{7}$'; Error = $bad }
        $bad = 'A student ID is exactly 7 digits.'
    }
    New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
    Write-Utf8File -Path $f -Text $StudentId
    return $StudentId
}

function Get-RestartsLeft {
    param($State)
    $done = @('restorePoint', 'predict', 'afterReboot1' | Where-Object { $State['stages'].Contains($_) }).Count
    return (3 - $done)
}

function Get-StepArgs {
    param([hashtable]$Bound)
    $a = @()
    foreach ($k in $Bound.Keys) {
        $v = $Bound[$k]
        if ($v -is [switch]) { if ($v) { $a += "-$k" } } else { $a += "-$k"; $a += [string]$v }
    }
    return $a
}

function Write-StepLog {
    param([string]$Folder, [string]$Text)
    try {
        if ($Folder -and (Test-Path $Folder)) {
            $line = '{0}  {1}' -f [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'), $Text
            [IO.File]::AppendAllText((Join-Path $Folder 'log.txt'), $line + [Environment]::NewLine, (New-Object System.Text.UTF8Encoding $false))
        }
    } catch { }
}

function Invoke-Step {
    # Runs a step body with the shared error handling. Exit codes: 0 done, 1 stopped, 2 wrong order, 3 start over.
    param([Parameter(Mandatory)][scriptblock]$Body, [string]$Folder)
    try {
        # Every step needs an elevated window; a normal window would make the restore point fail.
        if (-not (Test-IsAdmin)) { throw 'This window is not running as administrator. Close it, double-click START-HERE and choose Yes.' }
        & $Body
    } catch {
        $e = $_
        if ($e.FullyQualifiedErrorId -like 'StartOver*') { exit 3 }
        if ($e.FullyQualifiedErrorId -like 'PrereqMissing*') {
            Write-Stamp -Kind NOTE -Text 'This step cannot run yet.'
            Write-Para $e.Exception.Message 'White' 11
            (Get-PageTable).Stop = [string]$e.Exception.Message
            exit 2
        }
        if ($e.FullyQualifiedErrorId -like 'You chose not to*') {
            Write-Stamp -Kind NOTE -Text 'This step is waiting for you.'
            Write-Para $e.Exception.Message 'White' 11
            (Get-PageTable).Stop = [string]$e.Exception.Message
            exit 1
        }
        Write-Host ''
        Write-Stamp -Kind STOP -Text 'The step stopped because of an error.'
        Write-Para ([string]$e.Exception.Message) 'White' 11
        (Get-PageTable).Stop = [string]$e.Exception.Message
        Write-Para 'Nothing more was changed. Fix the problem above if you can, then click Try again on the page or double-click START-HERE. If it keeps happening, reply on the Classroom assignment with a photo of this screen.' 'Gray' 11
        Write-StepLog -Folder $Folder -Text ("ERROR " + $e.Exception.Message + " @ " + $e.InvocationInfo.PositionMessage)
        exit 1
    }
}
