# CSE 216 PC Optimization Assignment - run the whole assignment with one command
# What it does: runs the next unfinished part of the six steps and keeps going until the PC must restart.
#               START-HERE.cmd runs this file. After each restart, double-click START-HERE again; it continues where you left off.
#               If the window is not an administrator window, it asks Windows to open one.
# What it changes: only what each step says it changes.
#               The questions appear on a page in your web browser. -Text asks them in this window instead.
param([string]$StudentId, [switch]$Text)
$ErrorActionPreference = 'Stop'

function Wait-BeforeClose {
    # A window opened with "Run with PowerShell" closes when the script ends; wait so the text can be read.
    if ($env:CSE216_TEST_ANSWERS) { return }
    Write-Host ''
    Write-Host '  Press Enter to close the assignment.' -ForegroundColor White
    try { $null = Read-Host } catch { }
}

function Stop-Launch {
    param([string[]]$Lines)
    Write-Host ''
    Write-Host '  [STOP]   The assignment could not start.' -ForegroundColor Red
    foreach ($l in $Lines) { Write-Host "           $l" -ForegroundColor White }
    Wait-BeforeClose
}

if (-not (Test-Path "$PSScriptRoot\lib\Step.ps1")) {
    Stop-Launch 'The other assignment files are missing. This happens when the script is opened inside the ZIP.', 'Right-click the downloaded ZIP, choose Extract All, and double-click START-HERE in the extracted folder.'
    exit 1
}
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    Stop-Launch 'PowerShell is in a restricted mode on this PC (often Smart App Control or a company policy).', 'This PC cannot run the assignment scripts. Use a different personal Windows PC.', 'Do not turn off Smart App Control or Microsoft Defender.'
    exit 1
}

$code = 1
try {
    . "$PSScriptRoot\lib\Step.ps1"
    . "$PSScriptRoot\lib\Orchestrator.ps1"
    Invoke-InWindowsPowerShell -ScriptPath $PSCommandPath -Arguments (Get-StepArgs $PSBoundParameters)

    if (-not (Test-IsAdmin)) {
        Write-Host ''
        Write-Host '  The assignment needs an administrator window. Windows now asks for permission: choose Yes.' -ForegroundColor White
        $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
        if ($Text) { $argLine += ' -Text' }
        if (Test-StudentId $StudentId) { $argLine += " -StudentId $StudentId" }
        $started = $false
        try {
            Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList $argLine -Verb RunAs
            $started = $true
        } catch { }
        if ($started) { Write-Host '  Continue in the new window.' -ForegroundColor White; exit 0 }
        Stop-Launch 'Windows did not open an administrator window.', 'Double-click START-HERE again and choose Yes when Windows asks for permission.'
        exit 1
    }

    if (-not $Text -and $env:CSE216_PAGE -ne '0') { $env:CSE216_PAGE = '1' }
    Initialize-Console
    $root = $PSScriptRoot
    $runner = {
        param($file, $arguments)
        $global:LASTEXITCODE = 0
        & (Join-Path $root $file) @arguments
        return [int]$global:LASTEXITCODE
    }
    if (-not (Test-PageMode)) { Write-Host '  To start again from step 1, type START OVER where this window asks you to type an answer.' -ForegroundColor Gray }
    while ($true) {
        try {
            $t = Get-PageTable; $t.Folder = ''; $t.StudentId = ''
            $StudentId = Resolve-StudentId $StudentId
            $folder = Get-WorkingFolder $StudentId
            $t.StudentId = $StudentId; $t.Folder = $folder
            if (-not (Test-Path $folder)) { New-Item -ItemType Directory -Force $folder | Out-Null }
            $code = Invoke-AssignmentRun -Folder $folder -StudentId $StudentId -Runner $runner
            if ($code -eq 0) { Complete-Run -Folder $folder }
        } catch {
            if ($_.FullyQualifiedErrorId -notlike 'StartOver*') { throw }
            $code = 3
        }
        if ($code -ne 3) { break }
        $old = Reset-Assignment -Folder $folder
        $StudentId = ''
        Initialize-Console
        Write-Stamp -Kind OK -Text 'Starting over from step 1. Your old files are in:' -More @($old)
    }
    if ($code -eq 0 -and -not (Get-NextStageName -Folder $folder)) { Write-Stamp -Kind COMPLETE -Text 'Every step is done.' }
} catch {
    $code = 1
    if (Get-Command Close-Page -ErrorAction SilentlyContinue) { Close-Page ('The assignment stopped: ' + $_.Exception.Message + ' Double-click START-HERE to try again.') }
    Write-Host ''
    Write-Host '  [STOP]   The assignment stopped because of an error.' -ForegroundColor Red
    Write-Host "           $($_.Exception.Message)" -ForegroundColor White
    Write-Host '           Double-click START-HERE to try again. If it keeps happening, reply on the Classroom assignment with a photo of this screen.' -ForegroundColor Gray
}
if (Get-Command Close-Page -ErrorAction SilentlyContinue) { Close-Page 'The assignment is closed. Nothing is lost. Double-click START-HERE to continue.' }
Wait-BeforeClose
exit $code
