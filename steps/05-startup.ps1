# CSE 216 PC Optimization Assignment - Step 5: Startup apps
# What it does: lists the apps that Task Manager > Startup shows, opens Task Manager so YOU can
#               disable the ones you do not need, then records what you changed.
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
        $adv = switch ($i.Tag) { 'Keep' { 'keep: hardware/security/your files' } 'KeepIfPrinter' { 'keep if you use a printer' } 'Suggest' { 'can be off; still opens when you click' } default { 'your choice' } }
        $col = switch ($i.Tag) { 'Keep' { 'Green' } 'KeepIfPrinter' { 'Yellow' } 'Suggest' { 'Cyan' } default { 'White' } }
        Write-Host ('  {0,-34} ' -f $n) -NoNewline -ForegroundColor White
        Write-Host ('{0,-9} ' -f $st) -NoNewline -ForegroundColor $(if ($i.Enabled) { 'Cyan' } else { 'DarkGray' })
        Write-Host $adv -ForegroundColor $col
    }
}

Invoke-Step -Folder $folder -Body {
    if (Test-StageDone $folder 'startup') {
        Write-HeaderCard -Step 5 -StudentId $StudentId
        Write-Stamp -Kind OK -Text 'Step 5 is already done.'
        Write-NextCommand '.\steps\06-optional.ps1'
        return
    }
    Assert-Prerequisite $folder 'startup'
    $before = @(Get-TaskManagerStartupItems)
    Write-HeaderCard -Step 5 -StudentId $StudentId -ExtraRows @((Format-CardRow 'STATUS' 'You decide. The script changes nothing here.'))
    Write-Para ("Task Manager lists {0} startup apps on this PC ({1} enabled). Apps marked 'keep' run your touchpad, audio, hotkeys, security or file sync: disabling them can break those things. Disabling nothing is a valid choice." -f $before.Count, @($before | Where-Object Enabled).Count) 'White'
    Write-Host ''
    Write-StartupTable $before
    $other = Get-OtherAutostarts
    Write-Host ''
    Write-Para ("For your information (not changed here): {0} scheduled tasks start at sign-in and {1} services start automatically." -f $other.LogonTasks, $other.AutoServices) 'DarkGray'
    Write-Host ''
    Write-Para 'Task Manager opens on the Startup apps page. Right-click an app you do not need at startup (for example Steam, Discord, Spotify or an OEM updater) and choose Disable. Then come back to this window.' 'White'
    $pageDone = $false
    while (Test-PageMode) {
        $now = @(Get-TaskManagerStartupItems)
        $rows = @($now | Sort-Object @{ e = { -not $_.Enabled } }, Name | ForEach-Object { , @($_.Name, $(if ($_.Enabled) { 'On' } else { 'Off' }), $(switch ($_.Tag) { 'Keep' { 'Keep: hardware, security or your files' } 'KeepIfPrinter' { 'Keep if you use a printer' } 'Suggest' { 'Can be off; still opens when you click it' } default { 'Your choice' } })) })
        $diffNow = @(Compare-StartupItems -Before $before -After $now | ForEach-Object { "$($_.Name): $($_.Change)" })
        $blocks = @((New-PageBlock steps -Rows @('Click Open Task Manager.', 'Right-click an app you do not need at startup, and choose Disable.', 'Come back here and click Show my changes to check them, or I am finished.')), (New-PageBlock table -Title "Startup apps on this PC ($($now.Count))" -Head @('App', 'Now', 'Advice') -Rows $rows))
        if ($diffNow.Count) { $blocks += New-PageBlock list -Title 'Your changes' -Rows $diffNow }
        Set-PageScreen 4 'Choose your startup apps' 'choose' @('These apps start every time you log in and stay in memory. You decide which ones should. This page changes nothing here.', 'Remember why you turned each app off or kept it. You explain this in your report (1.5 marks). Turning nothing off is also a valid choice.') $blocks
        $a = Read-PageTyped 'Startup apps' @('OPEN', 'CHECK', 'FINISHED') -Page @{ OPEN = 'Open Task Manager'; CHECK = 'Show my changes'; FINISHED = 'I am finished' }
        if ($null -eq $a) { break }   # switched to the black window: the text version below follows
        if ($a -eq 'FINISHED') { $pageDone = $true; break }
        if ($a -eq 'OPEN') { try { Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\Taskmgr.exe') -ArgumentList '/0', '/startup' } catch { } }
    }
    if (-not $pageDone) {
        if (-not $env:CSE216_TEST_ANSWERS) { try { Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\Taskmgr.exe') -ArgumentList '/0', '/startup' } catch { } }
        Wait-Enter 'When you are finished in Task Manager, press Enter here.'
    }
    $after = @(Get-TaskManagerStartupItems)
    $changed = @(Compare-StartupItems -Before $before -After $after)
    Write-Host ''
    if ($changed.Count -eq 0) { Write-Stamp -Kind OK -Text 'No startup changes recorded. That is fine; explain your choice in the reflection.' }
    foreach ($c in $changed) { Write-Stamp -Kind OK -Text ("{0}: {1}" -f $c.Name, $c.Change) }
    $data = [ordered]@{ schemaVersion = 1; before = $before; after = $after; changed = $changed; other = $other }
    Write-JsonFile -Path (Join-Path $folder 'data\startup.json') -Object $data
    Set-StageComplete $folder 'startup' -Data @{ changedCount = $changed.Count; enabledBefore = @($before | Where-Object Enabled).Count; enabledAfter = @($after | Where-Object Enabled).Count }
    Write-StepLog $folder "startup complete, changed=$($changed.Count)"
    Write-ProgressRow 5
    Write-NextCommand '.\steps\06-optional.ps1'
}
