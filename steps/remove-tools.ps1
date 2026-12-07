# CSE 216 PC Optimization Assignment - Step 6 (After): remove the tools
# What it does: removes what the assignment added for measuring.
# What it changes: uninstalls Geekbench 6 (only if this assignment installed it), deletes the downloaded
#                  tools folder (%ProgramData%\CSE216) and puts the restore-point limit back as it was.
#                  Your working folder, report and ZIP are kept. The restore point is kept.
param([string]$StudentId)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\lib\Step.ps1"
Invoke-InWindowsPowerShell -ScriptPath $PSCommandPath -Arguments (Get-StepArgs $PSBoundParameters)

Initialize-Console
$StudentId = Resolve-StudentId $StudentId
$folder = Get-WorkingFolder $StudentId
Invoke-Step -Folder $folder -Body {
    Write-HeaderCard -Step 6 -StudentId $StudentId -ExtraRows @((Format-CardRow 'STATUS' 'Removes Geekbench and the downloaded tools'))
    if (Test-StageDone $folder 'cleanup') {
        Write-Stamp -Kind OK -Text 'The tools are already removed.'
        return
    }
    Assert-Prerequisite $folder 'cleanup'
    Write-ChangesBanner 'TOOLS' 'Uninstalls Geekbench (if added by this assignment), deletes downloaded tools.'
    foreach ($x in (Invoke-Cleanup -Folder $folder)) { if ($x -like 'NOTE: *') { Write-Stamp -Kind NOTE -Text $x.Substring(6) } else { Write-Stamp -Kind OK -Text $x } }
    Write-StepLog $folder 'cleanup complete'
    Write-Para 'Kept: your working folder, report.html, the ZIP and the restore point CSE216-Before-Tweaks. The clean-up and your startup choices stay as they are.' 'Gray'
    Write-Stamp -Kind COMPLETE -Text 'All steps are done. Upload your ZIP to Classroom if you have not yet.'
}
