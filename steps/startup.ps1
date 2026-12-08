# CSE 216 PC Optimization Assignment - Step 4 (Choose): startup apps
# What it does: lists the apps that Task Manager > Startup shows, opens Task Manager so YOU can
#               disable as many as you can, then records what you changed.
# What it changes: nothing by itself. You make the changes in Task Manager; they are easy to undo there.
param([string]$StudentId)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\lib\Step.ps1"
Invoke-InWindowsPowerShell -ScriptPath $PSCommandPath -Arguments (Get-StepArgs $PSBoundParameters)

Initialize-Console
$StudentId = Resolve-StudentId $StudentId
$folder = Get-WorkingFolder $StudentId

function Write-StartupTable {
    param([object[]]$Items)
    Write-Host ('  {0,-34} {1,-9} {2}' -f 'APP', 'STATUS', 'ADVICE') -ForegroundColor DarkGray
    foreach ($i in ($Items | Sort-Object @{ e = { -not $_.Enabled } }, Name)) {
        $n = if ($i.Name.Length -gt 33) { $i.Name.Substring(0, 33) } else { $i.Name }
        $st = if ($i.Enabled) { 'Enabled' } else { 'Disabled' }
        $adv = Get-StartupAdvice $i.Tag
        $col = switch ($i.Tag) { 'Security' { 'Green' } 'Sync' { 'Yellow' } 'Hardware' { 'Yellow' } default { 'White' } }
        Write-Host ('  {0,-34} ' -f $n) -NoNewline -ForegroundColor White
        Write-Host ('{0,-9} ' -f $st) -NoNewline -ForegroundColor $(if ($i.Enabled) { 'Cyan' } else { 'DarkGray' })
        Write-Host $adv -ForegroundColor $col
    }
}

Invoke-Step -Folder $folder -Body {
    if (Test-StageDone $folder 'startup') {
        Write-HeaderCard -Step 4 -StudentId $StudentId
        Write-Stamp -Kind OK -Text 'The startup apps part is already done.'
        return
    }
    Assert-Prerequisite $folder 'startup'
    $before = @(Get-TaskManagerStartupItems)
    Write-HeaderCard -Step 4 -StudentId $StudentId -ExtraRows @((Format-CardRow 'STATUS' 'You turn the apps off. The script changes nothing here.'))
    $why = 'This step usually improves your PC the most. Turn off as many apps as you can. If possible, turn off all of them except your security apps.'
    $safe = 'Nothing is uninstalled. Your programs stay on the PC and open when you click them. They only stop starting by themselves and slowing the PC down in the background. Chat apps notify you, and OneDrive or Google Drive sync your files, only after you open them.'
    $back = 'If your touchpad, sound, hotkeys or printer stops working, turn its app on again the same way: right-click it and choose Enable.'
    Write-Para ("Task Manager lists {0} startup apps on this PC ({1} enabled). {2}" -f $before.Count, @($before | Where-Object Enabled).Count, $why) 'White'
    Write-Para $safe 'White'
    Write-Para $back 'White'
    Write-Host ''
    Write-StartupTable $before
    $other = Get-OtherAutostarts
    Write-Host ''
    Write-Para ("For your information (not changed here): {0} scheduled tasks start at sign-in and {1} services start automatically." -f $other.LogonTasks, $other.AutoServices) 'DarkGray'
    Write-Host ''
    Write-Para 'Task Manager opens on the Startup apps page. Right-click an app that is Enabled and choose Disable. Do this for as many apps as you can. Then come back to this window.' 'White'
    $pageDone = $false; $asked = $false
    while (Test-PageMode) {
        $now = @(Get-TaskManagerStartupItems)
        $rows = @($now | Sort-Object @{ e = { -not $_.Enabled } }, Name | ForEach-Object { , @($_.Name, $(if ($_.Enabled) { 'On' } else { 'Off' }), $(Get-StartupAdvice $_.Tag)) })
        $diffNow = @(Compare-StartupItems -Before $before -After $now | ForEach-Object { "$($_.Name): $($_.Change)" })
        $blocks = @((New-PageBlock steps -Rows @('Click Open Task Manager. If you do not see it, click its icon on the taskbar.', 'Right-click an app that is Enabled and choose Disable. Do this for as many apps as you can.', 'Come back here and click Show my changes to check them, or I am finished.')), (New-PageBlock table -Title "Startup apps on this PC ($($now.Count))" -Head @('App', 'Now', 'Advice') -Rows $rows))
        if ($asked) { $blocks = @((New-PageBlock note -Text 'You have not turned off any app yet. Please try it: your programs stay on the PC. To go on without changes, click I am finished again.')) + $blocks }
        if ($diffNow.Count) { $blocks += New-PageBlock list -Title 'Your changes' -Rows $diffNow }
        Set-PageScreen 4 'Turn off your startup apps' 'choose' @($why, $safe, $back, 'Remember why you turned each app off or kept it. You explain this in your report (1.5 marks).') $blocks
        $a = Read-PageTyped 'Startup apps' @('OPEN', 'CHECK', 'FINISHED') -Page @{ OPEN = 'Open Task Manager'; CHECK = 'Show my changes'; FINISHED = 'I am finished' }
        if ($null -eq $a) { break }   # switched to the black window: the text version below follows
        if ($a -eq 'FINISHED') {
            $now = @(Get-TaskManagerStartupItems)
            $left = @($now | Where-Object { $_.Enabled -and $_.Tag -ne 'Security' }).Count
            if (-not $asked -and $left -and -not @(Compare-StartupItems -Before $before -After $now).Count) { $asked = $true; continue }
            $pageDone = $true; break
        }
        if ($a -eq 'OPEN') { Open-StartupApps }
    }
    if (-not $pageDone) {
        if (-not $env:CSE216_TEST_ANSWERS) { Open-StartupApps }
        Wait-Enter 'When you are finished in Task Manager, press Enter here.'
    }
    $after = @(Get-TaskManagerStartupItems)
    $changed = @(Compare-StartupItems -Before $before -After $after)
    Write-Host ''
    if ($changed.Count -eq 0) { Write-Stamp -Kind OK -Text 'No startup changes recorded. Explain why in your answers.' }
    foreach ($c in $changed) { Write-Stamp -Kind OK -Text ("{0}: {1}" -f $c.Name, $c.Change) }
    $data = [ordered]@{ schemaVersion = 1; before = $before; after = $after; changed = $changed; other = $other }
    Write-JsonFile -Path (Join-Path $folder 'data\startup.json') -Object $data
    Set-StageComplete $folder 'startup' -Data @{ changedCount = $changed.Count; enabledBefore = @($before | Where-Object Enabled).Count; enabledAfter = @($after | Where-Object Enabled).Count }
    Write-StepLog $folder "startup complete, changed=$($changed.Count)"
    Write-ProgressRow 4
}
