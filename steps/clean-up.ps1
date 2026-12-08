# CSE 216 PC Optimization Assignment - Step 3 (Clean up)
# What it does: shows the exact list of changes, asks you to type YES, then runs the pinned
#               Win11Debloat with that list (never its default mode).
# What it changes: removes the listed Store apps (for your account only) and applies the listed
#                  settings. It does not touch printing, animations, services, Fast Startup,
#                  network settings or your documents.
param([string]$StudentId)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\lib\Step.ps1"
Invoke-InWindowsPowerShell -ScriptPath $PSCommandPath -Arguments (Get-StepArgs $PSBoundParameters)

Initialize-Console
$StudentId = Resolve-StudentId $StudentId
$folder = Get-WorkingFolder $StudentId
Invoke-Step -Folder $folder -Body {
    if (Test-StageDone $folder 'debloat') {
        Write-HeaderCard -Step 3 -StudentId $StudentId
        Write-Stamp -Kind OK -Text 'Step 3 is already done.'
        return
    }
    Assert-Prerequisite $folder 'debloat'
    Write-HeaderCard -Step 3 -StudentId $StudentId -ExtraRows @((Format-CardRow 'STATUS' 'CHANGES YOUR PC  Removes apps, changes settings'))
    Write-ChangesBanner 'CLEAN UP' 'Your restore point CSE216-Before-Tweaks can undo the settings.'
    $r = Invoke-DebloatStep -Folder $folder
    Write-Host ''
    Write-Stamp -Kind OK -Text ("The clean-up is finished. {0} app packages removed." -f @($r.Removed).Count)
    if (-not $r.Verified) { Write-Stamp -Kind NOTE -Text 'One spot-check setting did not read back as expected. This is noted in your report.' }
    Write-StepLog $folder "debloat complete removed=$(@($r.Removed).Count)"
    Write-ProgressRow 3
    if (Test-PageMode) {
        $gone = @($r.Removed)
        Set-PageScreen 3 'The clean-up is finished' 'change' @("$($gone.Count) app packages were removed. The restore point CSE216-Before-Tweaks can undo the settings.", 'Next, you turn off the apps that start with Windows. This usually improves your PC the most.') $(if ($gone.Count) { @((New-PageBlock list -Title 'Removed packages (Windows names)' -Rows $gone -Closed)) } else { @() })
        Wait-Enter
    }
}
