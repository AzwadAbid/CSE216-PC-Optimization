# CSE 216 PC Optimization Assignment - Steps 3 and 8: Measure before / Measure after
# What it does: measures the boot load (first 5 minutes after start), waits for the PC to go quiet,
#               then takes 3 idle readings of 30 seconds. Saves data\before.json or data\after.json.
# What it changes: nothing (read-only), except that "-Stage After" restarts the PC once on the first
#                  boot after step 7, because that boot does one-off cleanup work.
param([Parameter(Mandatory)][ValidateSet('Before', 'After')][string]$Stage, [string]$StudentId)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\lib\Step.ps1"
Invoke-InWindowsPowerShell -ScriptPath $PSCommandPath -Arguments (Get-StepArgs $PSBoundParameters)

Initialize-Console
$StudentId = Resolve-StudentId $StudentId
$folder = Get-WorkingFolder $StudentId
$stepNo = if ($Stage -eq 'Before') { 3 } else { 8 }
$key = 'measure' + $Stage
$script:rows = [ordered]@{ a = 'WAITING'; b = 'WAITING'; c = 'WAITING'; d = 'WAITING' }
$script:barLine = $null; $script:noteLine = $null; $script:bootRow = $null
$script:lastDraw = [DateTime]::MinValue

function Show-MeasureScreen {
    param([switch]$Force)
    $quiet = [bool]$env:CSE216_TEST_ANSWERS
    if (-not $Force -and (([DateTime]::UtcNow - $script:lastDraw).TotalSeconds -lt $(if ($quiet) { 60 } else { 5 }))) { return }
    $script:lastDraw = [DateTime]::UtcNow
    if (-not $quiet) { try { Clear-Host } catch { } }
    $extra = @((Format-CardRow 'STATUS' 'READ-ONLY  Nothing is changed in this step.'))
    if ($script:bootRow) { $extra += (Format-CardRow 'BOOT' $script:bootRow) }
    Write-HeaderCard -Step $stepNo -StudentId $StudentId -ExtraRows $extra
    $labels = [ordered]@{ a = 'a. Boot load, first 5 minutes after start'; b = 'b. Wait for the PC to go quiet'; c = 'c. Idle readings, 3 x 30 seconds'; d = $(if ($Stage -eq 'Before') { 'd. Geekbench, 2 runs with cool-down' } else { 'd. Geekbench, 1 run' }) }
    foreach ($k in $labels.Keys) {
        $st = $script:rows[$k]
        $col = switch ($st) { 'RUNNING' { 'Yellow' } 'DONE' { 'Green' } default { 'DarkGray' } }
        Write-Host ('  ' + $labels[$k].PadRight(63)) -NoNewline -ForegroundColor White
        Write-Host $st -ForegroundColor $col
        if ($st -eq 'RUNNING') {
            if ($script:barLine) { Write-Host ('      ' + $script:barLine) -ForegroundColor Cyan }
            if ($script:noteLine) { Write-Host ('      ' + $script:noteLine) -ForegroundColor Gray }
            Write-Host ''
        }
    }
    Write-ProgressRow $stepNo
    Write-Host '  Ctrl+C stops. Run the same command again to continue where you left off.' -ForegroundColor DarkGray
}

function Format-MinSec([double]$s) { $s = [math]::Max(0, [int]$s); return ('{0}:{1:00}' -f [int][math]::Floor($s / 60), ($s % 60)) }

Invoke-Step -Folder $folder -Body {
    if (Test-StageDone $folder $key) {
        Write-HeaderCard -Step $stepNo -StudentId $StudentId
        Write-Stamp -Kind OK -Text "Measure $($Stage.ToLowerInvariant()) is already done."
        Write-NextCommand ".\steps\03-benchmark.ps1 -Stage $Stage"
        return
    }
    $state = Get-AssignmentState $folder

    # First boot after step 7: record it, explain, restart once more.
    if ($Stage -eq 'After' -and -not $state['stages'].Contains('afterReboot1')) {
        Assert-Prerequisite $folder 'afterReboot1'
        Write-HeaderCard -Step 8 -StudentId $StudentId -ExtraRows @((Format-CardRow 'STATUS' 'Restart needed before measuring'))
        Write-Para 'This is the first start after your changes. Windows does one-off cleanup work on this boot, so it is not measured. The PC restarts once more (restart 3 of 3).' 'White'
        Write-Para 'After you log in, double-click START-HERE.cmd again, or in admin PowerShell run:' 'White'
        Write-Host '    .\steps\02-measure.ps1 -Stage After' -ForegroundColor Cyan
        Write-Para 'Log in straight away after the restart and do not open other apps.' 'Yellow'
        Set-StageComplete $folder 'afterReboot1'
        Set-PageScreen 5 'Restart once more (3 of 3)' 'read' @('This was the first start after your changes. Windows does one-off work on this start, so it is not measured.') @((New-PageBlock steps -Rows @('Click Restart the PC now.', 'Log in straight away. Do not open anything else.', 'Double-click START-HERE and choose Yes.', 'Leave the PC alone for about 15 minutes. The screen may turn off. This page opens again when it needs you.')))
        [void](Read-TypedAnswer 'Type RESTART to restart now' @('RESTART'))
        Restart-Computer -Force
        return
    }

    Assert-Prerequisite $folder $key
    if ((Get-PowerState) -eq 'Battery') {
        Write-Stamp -Kind STOP -Text 'The laptop is on battery. Plug in the charger, restart the PC, and run the same command again.'
        (Get-PageTable).Stop = 'The laptop is on battery. Plug in the charger, then try again.'
        exit 1
    }
    if (-not (Test-FreshBoot)) {
        Write-HeaderCard -Step $stepNo -StudentId $StudentId
        Write-Stamp -Kind NOTE -Text ('The PC has been on for {0}. Measuring needs a fresh start.' -f (Format-MinSec (Get-UptimeSeconds)))
        Write-Para 'Step 3 and step 8 measure the first 5 minutes after the PC starts, so the PC must restart now. Nothing is measured on this boot. (This also happens if you shut down and started again, because Windows Fast Startup resumes the old session.)' 'White' 11
        Write-Para "After you log in, run the same command again straight away: .\steps\02-measure.ps1 -Stage $Stage" 'White' 11
        Set-PageScreen $(if ($Stage -eq 'Before') { 2 } else { 6 }) 'Restart the PC to measure it' 'read' @('The PC has been on too long to measure its first 5 minutes. Nothing was measured yet. Use Restart, not Shut down.') @((New-PageBlock steps -Rows @('Save your work and close all other apps.', 'Click Restart the PC now.', 'Log in straight away. Do not open anything else.', 'Double-click START-HERE and choose Yes.', 'Leave the PC alone. This page opens again when it needs you.')))
        [void](Read-TypedAnswer 'Type RESTART to restart now' @('RESTART'))
        Restart-Computer -Force
        return
    }

    Close-Page 'Measuring is starting. Leave the PC alone. You can close this page; a new one opens when it needs you.'
    $login = Get-LoginOffset
    $script:bootRow = 'Fresh boot ' + (Get-Dot) + ' logged in ' + $(if ($null -ne $login) { (Format-MinSec $login) + ' after start' } else { 'time unknown' })
    $script:rows['a'] = 'RUNNING'
    $script:noteLine = 'Please leave the PC alone. Using it now would change your results.'
    $boot = Get-BootLoad -OnTick {
        param($up, $win)
        $script:barLine = (Format-Bar ($up / $win)) + '  ' + (Format-MinSec $up) + ' of ' + (Format-MinSec $win)
        Show-MeasureScreen
    }
    $script:rows['a'] = 'DONE'; $script:rows['b'] = 'RUNNING'; $script:barLine = $null
    $settle = Wait-Settle -OnTick {
        param($el, $avg)
        $script:noteLine = ('Average CPU {0:N0}% over the last minute (waiting for under 10%). {1} of 5:00 max.' -f $avg, (Format-MinSec $el))
        Show-MeasureScreen
    }
    $script:rows['b'] = 'DONE'; $script:rows['c'] = 'RUNNING'
    $idle = Get-IdleSamples -Count 3 -Seconds 30 -OnTick {
        param($i, $n)
        $script:noteLine = "Reading $i of $n. Please leave the PC alone."
        Show-MeasureScreen -Force
    }
    $script:rows['c'] = 'DONE'; $script:noteLine = $null
    $sys = Get-SystemInfo
    $rel = Get-ReleaseInfo
    $data = [ordered]@{
        schemaVersion = 1
        stage         = $Stage.ToLowerInvariant()
        studentId     = $StudentId
        utc           = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
        uptimeSeconds = Get-UptimeSeconds
        bootId        = Get-BootId
        os            = @{ caption = $sys.os; build = $sys.build; ubr = $sys.ubr; displayVersion = $sys.displayVersion }
        bootLoad      = @{ busySeconds = $boot.BusySeconds; readAtUptime = $boot.ReadAtUptime; logicalProcessors = $boot.LogicalProcessors; loginOffsetSeconds = $boot.LoginOffsetSeconds; lateLogin = $boot.LateLogin; topBootProcesses = $boot.TopBootProcesses; label = 'single boot, indicative' }
        settle        = @{ met = $settle.Met; seconds = $settle.Seconds; avgCpuPct = $settle.AvgCpuPct }
        idle          = @{ committedGB = $idle.CommittedGB; availableGB = $idle.AvailableGB; processes = $idle.Processes; runningServices = $idle.RunningServices; startupEnabled = $idle.StartupEnabled; idleCpuPct = $idle.IdleCpuPct; contextSwitchesPerSec = $idle.ContextSwitchesPerSec; busyFlag = $idle.BusyFlag; topCpu = $idle.TopCpu; topRam = $idle.TopRam; spread = $idle.Spread }
        processes     = $idle.AllProcesses
        printers      = Get-PrinterSafety
        optional      = Get-OptionalTweakState
        system        = $sys
        fingerprint   = Get-Fingerprint -SemesterTag $rel.Tag
        release       = $rel.Tag
    }
    if ($Stage -eq 'After' -and (Test-Path (Join-Path $folder 'data\before.json'))) {
        $before = Get-Content -Raw -Encoding UTF8 (Join-Path $folder 'data\before.json') | ConvertFrom-Json
        $data['osChanged'] = [bool](($before.os.build -ne $sys.build) -or ($before.os.ubr -ne $sys.ubr))
        $pc = Compare-PrinterSafety -Before $before.printers -After $data.printers
        $data['printing'] = @{ affected = $pc.Affected; spoolerStopped = $pc.SpoolerStopped; missingPrinters = $pc.MissingPrinters }
    }
    Write-JsonFile -Path (Join-Path $folder ("data\{0}.json" -f $Stage.ToLowerInvariant())) -Object $data
    $lo = Join-Path $folder 'local-only'
    New-Item -ItemType Directory -Force $lo | Out-Null
    $full = Get-Process | ForEach-Object { $p = $null; try { $p = $_.Path } catch { }; [pscustomobject]@{ name = $_.ProcessName; id = $_.Id; path = $p; ramMB = [math]::Round($_.WorkingSet64 / 1MB, 1) } }
    Write-JsonFile -Path (Join-Path $lo ("processes-{0}.json" -f $Stage.ToLowerInvariant())) -Object @($full)
    Set-StageComplete $folder $key -Data @{ busySeconds = $boot.BusySeconds; lateLogin = $boot.LateLogin; settleMet = $settle.Met; busyFlag = $idle.BusyFlag }
    Write-StepLog $folder "$key complete"
    Show-MeasureScreen -Force
    Write-Stamp -Kind OK -Text ("Saved data\{0}.json" -f $Stage.ToLowerInvariant())
    if ($boot.LateLogin) { Write-Stamp -Kind NOTE -Text 'You logged in more than 2 minutes after start. This is noted in your report.' }
    if ($idle.BusyFlag) { Write-Stamp -Kind NOTE -Text 'Windows was busy (update, scan or indexing). This is noted in your report.' }
    Write-NextCommand ".\steps\03-benchmark.ps1 -Stage $Stage"
}
