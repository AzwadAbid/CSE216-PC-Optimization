# CSE 216 PC Optimization Assignment - Step 9: Report and submit
# What it does: compares BEFORE and AFTER, writes report.html, opens reflection.txt in Notepad,
#               checks it, then packs <ID>_CSE216.zip for Google Classroom.
# What it changes: writes report.html, data\diff.json, reflection.txt and the ZIP in your working folder.
#                  Nothing on your PC is changed.
param([string]$StudentId)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\lib\Step.ps1"
Invoke-InWindowsPowerShell -ScriptPath $PSCommandPath -Arguments (Get-StepArgs $PSBoundParameters)

Initialize-Console
$StudentId = Resolve-StudentId $StudentId
$folder = Get-WorkingFolder $StudentId
Invoke-Step -Folder $folder -Body {
    $zipName = '{0}_CSE216.zip' -f $StudentId
    if (Test-StageDone $folder 'report') {
        Write-HeaderCard -Step 9 -StudentId $StudentId
        Write-Stamp -Kind OK -Text ('Your ZIP is ready: ' + $zipName)
        Write-Para ('Upload %USERPROFILE%\CSE216\{0}_CSE216\{1} to the Classroom assignment.' -f $StudentId, $zipName) 'White'
        if (-not (Test-StageDone $folder 'cleanup')) { Write-NextCommand '.\steps\09-cleanup.ps1' 'To remove Geekbench and the downloaded tools:' }
        return
    }
    Assert-Prerequisite $folder 'report'
    Write-ReadOnlyBanner 'STEP 9'
    $show = {
        param($diff)
        Initialize-Console
        Write-HeaderCard -Step 9 -StudentId $StudentId -ExtraRows (Format-ResultRows -Diff $diff)
        $s = Get-AssignmentState -Folder $folder
        $links = @($diff.geekbench.before.links).Count + @($diff.geekbench.after.links).Count
        $rp = if ($s['stages']['restorePoint']['data']['exception']) { 'Restore point exception' } else { 'Restore point' }
        $d = Get-Dot
        Write-Stamp -Kind COMPLETE -Text ("$rp $d Before $d After $d $links public Geekbench links")
        Write-Host ('  Report saved   %USERPROFILE%\CSE216\{0}_CSE216\report.html' -f $StudentId) -ForegroundColor Gray
        if ($diff.printing.affected) { Write-Stamp -Kind NOTE -Text 'Printing may be affected. Start the Print Spooler service (services.msc), or use System Restore.' }
        Write-Host ''
        Write-Host '  MARKS      ' -NoNewline -ForegroundColor Cyan
        $ml = Split-Words $script:NoMarksSentence 61
        Write-Host $ml[0] -ForegroundColor White
        foreach ($x in ($ml | Select-Object -Skip 1)) { Write-Host ('             ' + $x) -ForegroundColor White }
        Write-ProgressRow 9
        Write-Para 'Open report.html (double-click it in your working folder) to see every measurement and the process table you need for Q1.' 'White'
        while (Test-PageMode) {
            $rr = @(Format-ResultRows -Diff $diff | Where-Object { $_.Length -gt 24 -and $_ -match '^(Idle RAM|Running proc|Startup apps|Boot load|Geekbench multi)' } | ForEach-Object { $x = $_.PadRight(72); , @($x.Substring(0, 24).Trim(), $x.Substring(24, 10).Trim(), $x.Substring(34, 10).Trim(), $x.Substring(44, 11).Trim(), $x.Substring(57).Trim()) })
            $blocks = @((New-PageBlock table -Title 'Your results' -Head @('Measurement', 'Before', 'After', 'Change', 'Normal range') -Rows $rr))
            if ($diff.printing.affected) { $blocks += New-PageBlock note -Text 'Printing may be affected. Start the Print Spooler service (services.msc), or use System Restore.' }
            Set-PageScreen 6 'Your results' 'read' @('A change smaller than the normal range is not a real change.', $script:NoMarksSentence, 'Open your full report. It opens in a new tab. Keep it open, because you need its process table for the questions, and come back to this tab.') $blocks
            $a = Read-PageTyped 'Results' @('OPEN', 'NEXT') -Page @{ OPEN = 'Open my full report'; NEXT = 'Answer the questions' }
            if ($null -eq $a) { break }
            if ($a -eq 'OPEN') { Open-PageInBrowser ('"{0}"' -f (Join-Path $folder 'report.html')); continue }
            $st = Join-Path $folder 'data\startup.json'; $ch = @()
            if (Test-Path $st) { $ch = @((Get-Content -Raw -Encoding UTF8 $st | ConvertFrom-Json).changed | Where-Object { $_ } | ForEach-Object { "$($_.Name): $($_.Change)" }) }
            $blocks = if ($ch.Count) { @((New-PageBlock list -Title 'Startup apps you changed' -Rows $ch)) } else { @() }
            Set-PageScreen 6 'Answer the questions' 'choose' @('Use your own numbers from the report. You can write in English or Bangla. Your text is saved while you type.') $blocks
            return
        }
        Wait-Enter 'Press Enter to open your reflection in Notepad.'
    }
    $res = Invoke-ReportStep -Folder $folder -StudentId $StudentId -BeforeReflection $show
    Write-StepLog $folder 'report complete'
    Write-Host ''
    Write-Stamp -Kind COMPLETE -Text ('ZIP ready: ' + $zipName)
    Write-Para 'Your ZIP contains only: report.html, data\before.json, data\after.json, data\diff.json, data\state.json, prediction.txt, reflection.txt (and restore-point-exception.txt if you used the exception). They include your hardware details, without serial numbers. Your user name, PC name and full process list are removed.' 'Gray'
    Write-Para 'Open the ZIP and check it before you upload. A File Explorer window opens with the ZIP selected.' 'White'
    if (-not $env:CSE216_TEST_ANSWERS) { Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('/select,"{0}"' -f $res.Zip) }
    Set-PageScreen 6 'Upload your ZIP' 'read' @("Your file is ready: $zipName. A folder window opens with the file selected. If you do not see it, click the folder icon on the taskbar.", 'It contains your report, measurements, hardware details and answers. Your user name, PC name and full process list are removed.') @((New-PageBlock steps -Rows @('Open the ZIP and check it.', 'Open the assignment on Google Classroom.', 'Add the ZIP and click Turn in.')))
    Wait-Enter 'Press Enter when you have checked the ZIP.' -Button 'I have uploaded it'
    Set-PageScreen 6 'Remove the tools' 'change' @('Geekbench and the downloaded tools are no longer needed. Your report, your ZIP and the restore point stay.')
    Write-Para 'Upload the ZIP to the Google Classroom assignment and click Turn in.' 'White'
    $a = Read-TypedAnswer 'Remove Geekbench and the downloaded tools now? Type CLEANUP, or LATER' @('CLEANUP', 'LATER')
    if ($a -eq 'CLEANUP') {
        Set-PageBusy 'Removing Geekbench and the downloaded tools.'
        foreach ($x in (Invoke-Cleanup -Folder $folder)) { if ($x -like 'NOTE: *') { Write-Stamp -Kind NOTE -Text $x.Substring(6) } else { Write-Stamp -Kind OK -Text $x } }
        Write-StepLog $folder 'cleanup complete'
        Write-Para 'Keep the restore point. If anything is wrong later, use System Restore and choose CSE216-Before-Tweaks.' 'Gray'
    } else {
        Write-NextCommand '.\steps\09-cleanup.ps1' 'Run cleanup any time after you upload:'
    }
}
