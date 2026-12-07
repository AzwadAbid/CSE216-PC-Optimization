# CSE 216 PC Optimization Assignment - Step 5 (Restart): prediction, then two restarts
# What it does: asks for your prediction, checks it, then restarts the PC.
# What it changes: writes prediction.txt in your working folder and restarts the PC (restart 2 of 3).
param([string]$StudentId)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\lib\Step.ps1"
Invoke-InWindowsPowerShell -ScriptPath $PSCommandPath -Arguments (Get-StepArgs $PSBoundParameters)

Initialize-Console
$StudentId = Resolve-StudentId $StudentId
$folder = Get-WorkingFolder $StudentId
Invoke-Step -Folder $folder -Body {
    if (Test-StageDone $folder 'predict') {
        Write-HeaderCard -Step 5 -StudentId $StudentId
        Write-Stamp -Kind OK -Text 'Your prediction is already saved.'
        return
    }
    Assert-Prerequisite $folder 'predict'
    Write-HeaderCard -Step 5 -StudentId $StudentId -ExtraRows @((Format-CardRow 'FILE' 'prediction.txt in your working folder'))
    Write-Para 'Before measuring AFTER, predict what will change. Which headline metric will change most? Will Geekbench multi-core change by more than the gap between your two BEFORE runs? Why? Write at least 30 words. You are marked on your reasoning, not on being right.' 'White'
    $p = Join-Path $folder 'prediction.txt'
    if (-not (Test-Path $p)) { New-AnswerTemplate -Kind Prediction -Path $p }
    Set-PageScreen 5 'Write your prediction' 'choose' @('Before you measure again, predict what will change. You are marked on your reasoning, not on being right.', 'Your text is saved while you type.')
    $r = Wait-AnswerFile -Path $p -MinWords (Get-PredictionMinWords) -Kind 'Prediction'
    Set-StageComplete $folder 'predict' -Data @{ words = (Get-WordCount $r.Sections['PREDICTION']); savedUtc = (Get-Item $p).LastWriteTimeUtc.ToString('yyyy-MM-ddTHH:mm:ssZ') }
    Write-StepLog $folder 'predict complete'
    Write-ProgressRow 5
    Write-Para 'The PC now restarts (restart 2 of 3). After you log in, double-click START-HERE and choose Yes. The assignment then asks for restart 3 of 3.' 'White'
    Set-PageScreen 5 'Restart the PC (2 of 3)' 'read' @('Your prediction is saved. The PC now restarts twice: once to finish the changes, and once to measure.') @((New-PageBlock steps -Rows @('Save your work and close all other apps.', 'Click Restart the PC now.', 'Log in, double-click START-HERE and choose Yes. This page opens again and asks for the last restart.')))
    [void](Read-TypedAnswer 'Save your work, then type RESTART' @('RESTART'))
    Restart-Computer -Force
}
