# CSE 216 PC Optimization Assignment - Step 2: Restore point
# What it does: creates a System Restore point named CSE216-Before-Tweaks, checks that it exists,
#               then restarts the PC.
# What it changes: turns on System Protection for the system drive (it stays on), may enlarge
#                  restore-point storage, temporarily lifts the once-a-day restore-point limit
#                  (step 9 puts it back), and restarts the PC.
param([string]$StudentId)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\lib\Step.ps1"
Invoke-InWindowsPowerShell -ScriptPath $PSCommandPath -Arguments (Get-StepArgs $PSBoundParameters)

Initialize-Console
$StudentId = Resolve-StudentId $StudentId
$folder = Get-WorkingFolder $StudentId
Invoke-Step -Folder $folder -Body {
    if (Test-StageDone $folder 'restorePoint') {
        Write-HeaderCard -Step 2 -StudentId $StudentId
        Write-Stamp -Kind OK -Text 'The restore point step is already done.'
        Write-NextCommand '.\steps\02-measure.ps1 -Stage Before' 'If you have not restarted since then, restart the PC first.'
        return
    }
    Assert-Prerequisite $folder 'restorePoint'
    if (Test-PageMode) {
        if (-not (Get-PageTable).Screen) { Set-PageScreen 1 'Create a restore point' 'change' @('Windows saves a restore point, so you can undo the changes later. This turns on System Protection. Then the PC restarts.') }
        Wait-Enter 'Back up your coursework first.' -Button 'Create the restore point'
        Set-PageBusy 'Creating the restore point. This can take a few minutes.'
    }
    $runStart = [DateTime]::UtcNow
    Write-HeaderCard -Step 2 -StudentId $StudentId -ExtraRows @((Format-CardRow 'STATUS' 'CHANGES YOUR PC  Turns on System Protection'))
    Write-ChangesBanner 'RESTORE' 'Creates a restore point you can go back to.'
    Write-Para 'Back up your coursework first (OneDrive, Google Drive or a USB drive). The restore point is a safety net, not a guarantee.' 'White'
    Write-Host ''
    Write-Host '  ....     Creating the restore point (this can take a few minutes)' -ForegroundColor DarkGray
    $r = New-AssignmentRestorePoint -RunStartUtc $runStart
    $ack = $null
    if ($r.Ok) {
        Write-Stamp -Kind OK -Text ("{0,-22}{1}" -f 'Restore point created', "$($r.Name)  $($r.CreatedUtc)")
    } else {
        Write-Stamp -Kind STOP -Text 'The restore point could not be created.'
        Write-Para ([string]$r.Error) 'Yellow' 11
        Write-Host ''
        Write-Para 'You have two choices. HELP stops here so you can get help (reply on the Classroom assignment with a photo of this screen). CONTINUE goes on without a restore point. If you continue, your instructor decides the restore-point mark (rubric 1a) personally.' 'White'
        Set-PageScreen 1 'The restore point could not be created' 'change' @([string]$r.Error, 'You can stop and get help on the Classroom assignment, or continue without a restore point. If you continue, your instructor decides this mark personally.')
        $c = Read-TypedAnswer 'Type HELP or CONTINUE' @('HELP', 'CONTINUE')
        if ($c -eq 'HELP') {
            Write-Para 'Stopped. Nothing else was changed. When the problem is fixed, run .\steps\01-restore-point.ps1 again.' 'White'
            (Get-PageTable).Stop = 'Stopped. Nothing else was changed. Reply on the Classroom assignment with a photo of this screen.'
            Write-StepLog $folder ("restore point failed, student chose HELP: " + $r.Error)
            exit 1
        }
        Write-Para 'In your own words (at least 15 words), type: what happened, that you have backed up your files, and that you accept there is no restore point.' 'White'
        while ($true) {
            $ack = Read-TypedAnswer 'Your acknowledgement' -Page @{ Label = 'In your own words, at least 15 words: what happened, that you have backed up your files, and that you accept there is no restore point.'; Long = $true }
            if (Test-AcknowledgementText $ack) { break }
            Write-Host '  Please write at least 15 words.' -ForegroundColor Yellow
        }
        Write-Stamp -Kind NOTE -Text 'Saved to restore-point-exception.txt. Your report will show this for instructor review.'
    }
    Complete-RestorePointStage -Folder $folder -Result $r -Acknowledgement $ack
    Write-StepLog $folder ("restorePoint ok=" + $r.Ok)
    Write-ProgressRow 2
    Write-Para 'The PC now restarts (restart 1 of 3). After you log in, double-click START-HERE.cmd again, or in admin PowerShell run:' 'White'
    Write-Host '    .\steps\02-measure.ps1 -Stage Before' -ForegroundColor Cyan
    Write-Para 'Log in straight away after the restart and do not open other apps: step 3 measures the first 5 minutes after start.' 'Yellow'
    Set-PageScreen 1 'Restart the PC (1 of 3)' 'change' @($(if ($r.Ok) { 'The restore point CSE216-Before-Tweaks is ready.' } else { 'You are continuing without a restore point.' }), 'Next, the assignment measures the first 5 minutes after the PC starts. Other open apps would change the result.') @((New-PageBlock steps -Rows @('Save your work and close all other apps.', 'Click Restart the PC now.', 'Log in straight away. Do not open anything else.', 'Double-click START-HERE and choose Yes.', 'Leave the PC alone for about 20 minutes. The screen may turn off. The black window shows the progress. This page opens again when it needs you.')))
    [void](Read-TypedAnswer 'Save your work, then type RESTART' @('RESTART'))
    Restart-Computer -Force
}
