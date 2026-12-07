# CSE 216 PC Optimization Assignment - Step 1 (Check): this PC and the downloads
# What it does: checks that this PC can do the assignment safely, then downloads the two pinned
#               tools (Win11Debloat and Geekbench 6) and checks their SHA-256 hashes.
# What it changes: creates C:\ProgramData\CSE216\tools (downloads) and your working folder
#                  %USERPROFILE%\CSE216\<id>_CSE216. Nothing else on your PC is changed.
param([string]$StudentId)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\lib\Step.ps1"
Invoke-InWindowsPowerShell -ScriptPath $PSCommandPath -Arguments (Get-StepArgs $PSBoundParameters)

Initialize-Console
$StudentId = Resolve-StudentId $StudentId
$folder = Get-WorkingFolder $StudentId
Invoke-Step -Folder $folder -Body {
    Assert-Prerequisite $folder 'check'
    $state = Get-AssignmentState $folder
    $pcProfile = Get-PcProfile
    $rel = Get-ReleaseInfo
    $short = if ($rel.Commit.Length -ge 7) { $rel.Commit.Substring(0, 7) } else { $rel.Commit }
    $d = Get-Dot
    Initialize-Console
    Write-HeaderCard -Step 1 -StudentId $StudentId -ExtraRows @(
        (Format-CardRow 'PC' (Get-PcLabel $pcProfile) 'RESTARTS' ("{0} left" -f (Get-RestartsLeft $state)))
        (Format-CardRow 'RELEASE' "$($rel.Tag) $d $short" 'MARKS' '10')
        (Format-CardRow '' 'The release code must match the one on Classroom.')
    )
    Write-ReadOnlyBanner 'CHECKS'

    Set-PageScreen 1 'Checking your PC' 'read' @('Nothing is changed in this step.')
    $report = @(Get-EligibilityReport)
    $stop = $false
    foreach ($c in $report) {
        $text = if ($c.Detail -and $c.Result -eq 'OK') { "{0,-22}{1}" -f $c.Name, $c.Detail } elseif ($c.Detail) { "$($c.Name): $($c.Detail)" } else { $c.Name }
        Write-Stamp -Kind $c.Result -Text $text
        if ($c.Result -eq 'STOP') { $stop = $true; Write-Para $c.Fix 'Yellow' 11 }
    }
    $checkRows = @($report | ForEach-Object { , @($_.Result, $_.Name, $(if ($_.Result -eq 'STOP') { "$($_.Detail) $($_.Fix)" } else { [string]$_.Detail })) })
    $checkBlocks = @((New-PageBlock fields -Rows @(, @('Release code', "$($rel.Tag) $d $short"))), (New-PageBlock checks -Rows $checkRows))
    Set-PageScreen 1 'Checking your PC' 'read' @('Compare the release code with the one on Classroom. They must match.') $checkBlocks
    if ($stop) {
        (Get-PageTable).Stop = 'This PC is not ready yet. Nothing was changed. Fix the items marked Stop, then try again.'
        Write-Host ''
        Write-Para 'Nothing was changed. Fix the items marked STOP, then double-click START-HERE again.' 'White'
        Write-StepLog $folder 'check stopped'
        exit 1
    }

    $bl = Get-BitLockerState
    switch ($bl) {
        'On' {
            Write-Stamp -Kind NOTE -Text 'BitLocker is on. Save your recovery key before continuing:' -More @('account.microsoft.com/devices/recoverykey')
            [void](Read-TypedAnswer 'Type SAVED when your recovery key is saved' @('SAVED') -Page @{ Label = 'Your drive is encrypted (BitLocker). Before you continue, open account.microsoft.com/devices/recoverykey and save the recovery key for this PC somewhere else, such as your phone.' })
        }
        'WaitingForActivation' {
            Write-Stamp -Kind NOTE -Text 'Device encryption is waiting for activation.' -More @('No recovery key exists yet, so there is nothing to save. Continuing.')
        }
        'Unknown' {
            Write-Stamp -Kind NOTE -Text 'Could not read the encryption state.' -More @('If account.microsoft.com/devices/recoverykey lists this PC, save that key first.')
        }
        default { Write-Stamp -Kind OK -Text 'Drive encryption is off' }
    }

    $prev = Get-PreviousAttempt
    $preinstalled = if ($prev -and $null -ne $prev['geekbenchPreinstalled']) { $prev['geekbenchPreinstalled'] } else { Test-GeekbenchInstalled }
    Write-Host '  ....     Downloading and checking tools (this can take a few minutes)' -ForegroundColor DarkGray
    Set-PageBusy 'Downloading and checking the tools. This can take a few minutes.'
    $null = Save-PinnedTool -Name Win11Debloat
    $null = Save-PinnedTool -Name Geekbench
    Write-Stamp -Kind OK -Text ("{0,-22}Win11Debloat {1} {2} Geekbench {3}" -f 'Downloads verified', $script:Win11DebloatCommit.Substring(0, 7), $d, $script:GeekbenchVersion)

    Set-StageComplete $folder 'check' -Data @{
        profile               = $pcProfile
        eligibility           = @($report | ForEach-Object { @{ name = $_.Name; result = $_.Result; detail = $_.Detail } })
        bitlocker             = $bl
        geekbenchPreinstalled = [bool]$preinstalled
        release               = $rel.Tag
        releaseCommit         = $rel.Commit
        languageMode          = (Get-LanguageMode)
        attempt               = $(if ($prev) { [int]$prev['attempts'] + 1 } else { 1 })
        cleanedBefore         = [bool]($prev -and $prev['cleaned'])
    }
    Write-StepLog $folder 'check complete'
    Set-PageScreen 1 'Your PC is ready' 'change' @('Compare the release code with the one on Classroom. They must match.', 'Next, Windows saves a restore point, so you can undo the changes later. This turns on System Protection. Then the PC restarts.') $checkBlocks
    Write-ProgressRow 1
    Write-Para 'Next, Windows saves a restore point. Then the PC restarts. Save your work and close other apps first.' 'White'
}
