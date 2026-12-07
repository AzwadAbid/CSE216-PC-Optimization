# lib/Orchestrator.ps1 - runs the next unfinished step, so START-HERE is the only thing to open.
# Changes nothing by itself; each step it starts says what it changes.
Set-StrictMode -Version 2.0

function Get-NextStageName {
    param([Parameter(Mandatory)][string]$Folder)
    foreach ($k in $script:StageOrder) { if (-not (Test-StageDone $Folder $k)) { return $k } }
    return $null
}

function Get-NextStageCommand {
    # -> @{ Stage; Script = 'steps\NN-name.ps1'; Arguments = @{ Name = value } } or $null when everything is done.
    # Arguments is a hashtable: only hashtable splatting passes named parameters to a script.
    param([Parameter(Mandatory)][string]$Folder)
    $k = Get-NextStageName -Folder $Folder
    if (-not $k) { return $null }
    $parts = @($script:StageCommand[$k] -split '\s+' | Where-Object { $_ })
    $named = @{}
    for ($i = 1; $i -lt $parts.Count; $i += 2) { $named[$parts[$i].TrimStart('-')] = $parts[$i + 1] }
    return [pscustomobject]@{ Stage = $k; Script = ($parts[0] -replace '^\.\\', ''); Arguments = $named }
}

function Complete-Run {
    # After the last step that can run now: ask for a restart that was skipped, or say that everything is done.
    param([Parameter(Mandatory)][string]$Folder)
    if ((Get-PageTable).Restarting) { return }
    $k = Get-NextStageName -Folder $Folder
    $pre = if ($k) { Get-PrereqError -Folder $Folder -Stage $k } else { $null }
    if ($pre -and $pre.Reason -eq 'RestartNeeded') {
        if (-not (Test-PageMode)) { Write-Host ''; Write-Para 'The next step needs a fresh start. Save your work, close all other apps and type RESTART. Log in straight away, double-click START-HERE and choose Yes.' 'White' }
        Set-PageScreen $(if ($k -eq 'measureBefore') { 1 } else { 5 }) 'Restart the PC to continue' 'read' @('The next step needs a fresh start.') @((New-PageBlock steps -Rows @('Save your work and close all other apps.', 'Click Restart the PC now.', 'Log in straight away. Do not open anything else.', 'Double-click START-HERE and choose Yes.')))
        if ((Read-TypedAnswer 'Type RESTART to restart now' @('RESTART', 'LATER')) -eq 'RESTART') { Restart-Computer -Force }
        return
    }
    if ((Test-PageMode) -and (Test-StageDone $Folder 'report')) {
        Set-PageScreen 6 'You are finished' 'read' @('Make sure your ZIP is turned in on Google Classroom.', 'If anything is wrong later, use System Restore and choose CSE216-Before-Tweaks. You can close this page and the black window.')
        Close-Page 'Everything is done.' 'done'
    }
}

function Invoke-Assignment {
    # Runs steps in order until one stops, needs a restart, or the report is done. Returns the exit code.
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$StudentId, [Parameter(Mandatory)][scriptblock]$Runner)
    while ($true) {
        $c = Get-NextStageCommand -Folder $Folder
        if (-not $c) { return 0 }
        $pre = Get-PrereqError -Folder $Folder -Stage $c.Stage
        if ($pre -and $pre.Reason -eq 'RestartNeeded') { return 0 }
        $named = $c.Arguments.Clone(); $named['StudentId'] = $StudentId
        $code = & $Runner $c.Script $named
        if ($code -ne 0) { return $code }
        if (-not (Test-StageDone $Folder $c.Stage)) { return 0 }
        if ($c.Stage -eq 'report' -or $c.Stage -eq 'cleanup') { return 0 }
    }
}

function Invoke-AssignmentRun {
    # One visit: a menu when the ZIP is ready, otherwise the next steps. Returns the exit code (3: start over).
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$StudentId, [Parameter(Mandatory)][scriptblock]$Runner)
    if (Test-StageDone $Folder 'report') {
        $zip = Join-Path $Folder ('{0}_CSE216.zip' -f $StudentId)
        Write-HeaderCard -Step 6 -StudentId $StudentId
        Write-Stamp -Kind OK -Text 'Your ZIP is ready:' -More @($zip)
        $choices = if (Test-StageDone $Folder 'cleanup') { @('SHOW', 'CLOSE') } else { @('SHOW', 'CLEANUP', 'CLOSE') }
        while ($true) {
            Set-PageScreen 6 'Your ZIP is ready' 'read' @('You have finished all six steps. Turn in your ZIP on Google Classroom if you have not done it yet.', 'If you start over and make a new ZIP, turn in the new one.') @((New-PageBlock fields -Rows @(, @('Your file', $zip))))
            $a = Read-TypedAnswer ('Type ' + ($choices -join ' or ')) $choices -Page @{ SHOW = 'Show my ZIP'; CLEANUP = 'Remove the tools'; CLOSE = 'Close' }
            if ($a -ne 'SHOW') { break }
            Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('/select,"{0}"' -f $zip)
        }
        if ($a -eq 'CLOSE') { return 0 }
    }
    while ($true) {
        (Get-PageTable).Stop = ''
        $code = Invoke-Assignment -Folder $Folder -StudentId $StudentId -Runner $Runner
        if ($code -eq 0 -or $code -eq 3 -or -not (Test-PageMode)) { return $code }
        $t = Get-PageTable
        if (-not $t.Screen) { Set-PageScreen 1 'The assignment stopped' 'read' }
        $a = Read-TypedAnswer 'Type RETRY or CLOSE' @('RETRY', 'CLOSE') -Page @{ Label = $(if ($t.Stop) { $t.Stop } else { 'The step stopped. Look at the black window for the reason.' }) }
        if ($a -ne 'RETRY') { return $code }
    }
}
