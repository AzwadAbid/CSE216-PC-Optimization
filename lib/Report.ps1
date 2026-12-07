# lib/Report.ps1 - diff, report.html, privacy-trimmed ZIP and cleanup (step 6).
# Changes: writes report.html, data\diff.json and <id>_CSE216.zip in the working folder.
#          Cleanup uninstalls Geekbench (only if the script installed it), deletes the tools folder
#          and puts the restore-point limit back.
Set-StrictMode -Version 2.0

$script:NoMarksSentence = 'No marks are given or lost for how much your PC improved or got worse. Your marks come from your submission and from following the process properly.'
$script:CountMetrics = @('Processes', 'RunningServices', 'StartupEnabled')
$script:MetricLabels = [ordered]@{
    CommittedGB = 'Idle RAM used (GB)'; AvailableGB = 'Free RAM (GB)'; Processes = 'Running processes'; RunningServices = 'Running services'
    StartupEnabled = 'Startup apps on'; BootBusySeconds = 'Boot load (CPU sec)'; GbSingle = 'Geekbench single-core'; GbMulti = 'Geekbench multi-core'
    IdleCpuPct = 'Idle CPU (%)'; ContextSwitchesPerSec = 'Context switches / s'
}

function Get-Prop {
    param($Obj, [string]$Name)
    if ($null -eq $Obj) { return $null }
    if ($Obj -is [System.Collections.IDictionary]) { if ($Obj.Contains($Name)) { return $Obj[$Name] } else { return $null } }
    $p = $Obj.PSObject.Properties[$Name]
    if ($p) { return $p.Value }
    return $null
}

function New-Diff {
    param([Parameter(Mandatory, Position = 0)]$Before, [Parameter(Mandatory, Position = 1)]$After, $Spread)
    $out = [ordered]@{}
    $names = @(); if ($Before -is [System.Collections.IDictionary]) { $names = @($Before.Keys) } else { $names = @($Before.PSObject.Properties.Name) }
    foreach ($n in $names) {
        $b = Get-Prop $Before $n; $a = Get-Prop $After $n
        if ($null -eq $b -or $null -eq $a) { continue }
        $b = [double]$b; $a = [double]$a
        $chg = [math]::Round($a - $b, 2)
        $pct = $null
        $suppress = ($n -eq 'IdleCpuPct' -and $b -lt 5) -or ($script:CountMetrics -contains $n -and $b -lt 10) -or $b -eq 0
        if (-not $suppress) { $pct = [math]::Round(100 * ($a - $b) / $b, 1) }
        $out[$n] = [pscustomobject]@{ Before = $b; After = $a; Change = $chg; Percent = $pct; Range = (Get-Prop $Spread $n) }
    }
    return [pscustomobject]$out
}

function Read-JsonFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    return ([IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json)
}

function Get-BenchSummary {
    param($Bench, [int]$Needed = 2)
    $runs = @(); if ($Bench) { $runs = @($Bench.runs) }
    $multi = @($runs | Where-Object { $null -ne $_.multi } | ForEach-Object { [double]$_.multi })
    $single = @($runs | Where-Object { $null -ne $_.single } | ForEach-Object { [double]$_.single })
    $mean = { param($v) if ($v.Count) { [math]::Round((($v | Measure-Object -Average).Average), 1) } else { $null } }
    return [pscustomobject]@{
        links = @($runs | ForEach-Object { $_.url }); single = (& $mean $single); multi = (& $mean $multi)
        multiGap = $(if ($multi.Count -ge 2) { [math]::Abs($multi[0] - $multi[1]) } else { $null })
        singleGap = $(if ($single.Count -ge 2) { [math]::Abs($single[0] - $single[1]) } else { $null })
        linkMissing = [bool]($runs.Count -lt $Needed)
    }
}

function ConvertTo-FlatMetrics {
    param($Measure, $BenchSummary)
    return [ordered]@{
        CommittedGB = $Measure.idle.committedGB; AvailableGB = $Measure.idle.availableGB; Processes = $Measure.idle.processes
        RunningServices = $Measure.idle.runningServices; StartupEnabled = $Measure.idle.startupEnabled; BootBusySeconds = $Measure.bootLoad.busySeconds
        GbSingle = $BenchSummary.single; GbMulti = $BenchSummary.multi; IdleCpuPct = $Measure.idle.idleCpuPct; ContextSwitchesPerSec = $Measure.idle.contextSwitchesPerSec
    }
}

function Get-SubmissionDiff {
    param([Parameter(Mandatory)][string]$Folder)
    $d = Join-Path $Folder 'data'
    $b = Read-JsonFile (Join-Path $d 'before.json'); $a = Read-JsonFile (Join-Path $d 'after.json')
    $bb = Get-BenchSummary (Read-JsonFile (Join-Path $d 'bench-before.json')) -Needed 2
    $ba = Get-BenchSummary (Read-JsonFile (Join-Path $d 'bench-after.json')) -Needed 1
    $st = Read-JsonFile (Join-Path $d 'startup.json'); $db = Read-JsonFile (Join-Path $d 'debloat.json'); $op = Read-JsonFile (Join-Path $d 'optional.json')
    $spread = $null
    if ($b -and (Get-Prop $b.idle 'spread')) { $s = $b.idle.spread; $spread = @{ CommittedGB = $s.committedGB; AvailableGB = $s.availableGB; Processes = $s.processes; RunningServices = $s.runningServices; IdleCpuPct = $s.idleCpuPct } }
    if (-not $spread) { $spread = @{} }
    if ($null -ne $bb.multiGap) { $spread['GbMulti'] = $bb.multiGap }
    if ($null -ne $bb.singleGap) { $spread['GbSingle'] = $bb.singleGap }
    $metrics = $null
    if ($b -and $a) { $metrics = New-Diff (ConvertTo-FlatMetrics $b $bb) (ConvertTo-FlatMetrics $a $ba) -Spread $spread }
    $gone = @(); $new = @()
    if ($b -and $a) {
        $an = @($a.processes | ForEach-Object { $_.name }); $bn = @($b.processes | ForEach-Object { $_.name })
        $gone = @($b.processes | Where-Object { $an -notcontains $_.name } | Sort-Object ramMB -Descending | ForEach-Object { [pscustomobject]@{ name = $_.name; ramMB = $_.ramMB; cpuPct = $_.cpuPct; count = $_.count } })
        $new = @($a.processes | Where-Object { $bn -notcontains $_.name } | Sort-Object ramMB -Descending | ForEach-Object { [pscustomobject]@{ name = $_.name; ramMB = $_.ramMB; cpuPct = $_.cpuPct; count = $_.count } })
    }
    $printing = [pscustomobject]@{ affected = $false; spoolerStopped = $false; missingPrinters = @() }
    if ($a -and (Get-Prop $a 'printing')) { $printing = $a.printing }
    $gbMultiGapPct = $null; $gbChangePct = $null; $gbReal = $null
    if ($bb.multi -and $bb.multiGap -ne $null) { $gbMultiGapPct = [math]::Round(100 * $bb.multiGap / $bb.multi, 1) }
    if ($bb.multi -and $ba.multi) { $gbChangePct = [math]::Round(100 * ($ba.multi - $bb.multi) / $bb.multi, 1) }
    if ($null -ne $gbMultiGapPct -and $null -ne $gbChangePct) { $gbReal = [bool]([math]::Abs($gbChangePct) -gt $gbMultiGapPct) }
    return [pscustomobject]@{
        schemaVersion = 1
        metrics       = $metrics
        processTable  = [pscustomobject]@{ gone = $gone; new = $new; note = 'Processes present BEFORE and absent AFTER (and new ones), with RAM and CPU share during the idle readings.' }
        geekbench     = [pscustomobject]@{ before = $bb; after = $ba; multiGapPct = $gbMultiGapPct; multiChangePct = $gbChangePct; changeBiggerThanGap = $gbReal }
        startup       = [pscustomobject]@{ changed = @($(if ($st) { $st.changed } else { @() })); enabledBefore = $(if ($b) { $b.idle.startupEnabled }); enabledAfter = $(if ($a) { $a.idle.startupEnabled }); other = $(if ($st) { $st.other }) }
        appsRemoved   = @($(if ($db) { $db.removed } else { @() }))
        optional      = [pscustomobject]@{ choices = $(if ($op) { $op.choices }); before = $(if ($b) { $b.optional }); after = $(if ($a) { $a.optional }) }
        printing      = $printing
        flags         = [pscustomobject]@{
            osChanged       = [bool]($a -and (Get-Prop $a 'osChanged'))
            lateLoginBefore = [bool]($b -and $b.bootLoad.lateLogin); lateLoginAfter = [bool]($a -and $a.bootLoad.lateLogin)
            busyBefore      = [bool]($b -and $b.idle.busyFlag); busyAfter = [bool]($a -and $a.idle.busyFlag)
            settleNotMetBefore = [bool]($b -and -not $b.settle.met); settleNotMetAfter = [bool]($a -and -not $a.settle.met)
            linkMissingBefore = $bb.linkMissing; linkMissingAfter = $ba.linkMissing
            fingerprintMismatch = [bool]($b -and $a -and $b.fingerprint -ne $a.fingerprint)
        }
        topBootProcesses = [pscustomobject]@{ before = $(if ($b) { $b.bootLoad.topBootProcesses }); after = $(if ($a) { $a.bootLoad.topBootProcesses }) }
        system        = $(if ($b) { $b.system })
    }
}

function ConvertTo-HtmlText { param($v) if ($null -eq $v) { return '' } return [System.Net.WebUtility]::HtmlEncode([string]$v) }

function Format-Num {
    param($v, [int]$Digits = 1)
    if ($null -eq $v) { return '' }
    $d = [double]$v
    if ([math]::Abs($d - [math]::Round($d)) -lt 1e-9) { return ('{0:N0}' -f $d) }
    return ("{0:N$Digits}" -f $d)
}

function ConvertTo-ReportHtml {
    param([Parameter(Mandatory)]$Diff, [Parameter(Mandatory)]$State)
    $sb = New-Object System.Text.StringBuilder
    $id = ConvertTo-HtmlText $State['studentId']
    $rp = $null; if ($State['stages'].Contains('restorePoint')) { $rp = $State['stages']['restorePoint']['data'] }
    [void]$sb.Append('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>CSE 216 report ' + $id + '</title><style>')
    [void]$sb.Append('body{font-family:Segoe UI,Arial,sans-serif;max-width:960px;margin:24px auto;color:#1a1a1a;line-height:1.45}h1{font-size:22px}h2{font-size:17px;margin-top:28px;border-bottom:1px solid #ccc}')
    [void]$sb.Append('table{border-collapse:collapse;width:100%;margin:8px 0}th,td{border:1px solid #ccc;padding:4px 8px;text-align:left;font-size:14px}th{background:#f2f2f2}td.n{text-align:right}')
    [void]$sb.Append('.banner{padding:10px 14px;border:2px solid #b00020;background:#fdecee;color:#7a0016;font-weight:600;margin:12px 0}.note{padding:8px 12px;background:#fff7e0;border:1px solid #e0b000;margin:8px 0}.marks{padding:10px 14px;background:#eef6ff;border:1px solid #6aa0d8}</style></head><body>')
    [void]$sb.Append('<p class="marks">' + (ConvertTo-HtmlText $script:NoMarksSentence) + '</p>')
    [void]$sb.Append('<h1>CSE 216 PC Optimization Assignment - report for ID ' + $id + '</h1>')
    [void]$sb.Append('<p>Release ' + (ConvertTo-HtmlText $State['release']) + '. Boot-load numbers are from a single boot each and are indicative only.</p>')
    $chk = if ($State['stages'].Contains('check')) { $State['stages']['check']['data'] } else { $null }
    if ($chk -and $chk.Contains('attempt') -and [int]$chk['attempt'] -gt 1) {
        [void]$sb.Append('<p>Attempt ' + [int]$chk['attempt'] + '.' + $(if ($chk['cleanedBefore']) { ' The clean-up already ran on this PC in an earlier attempt. Unless System Restore was used after it, small changes are expected.' }) + '</p>')
    }
    if ($rp -and $rp['exception']) { [void]$sb.Append('<div class="banner">Restore point exception: instructor review. No restore point was created; see restore-point-exception.txt.</div>') }
    if ($Diff.printing -and $Diff.printing.affected) { [void]$sb.Append('<div class="banner">Printing may be affected: the Print Spooler stopped or a printer disappeared. Fix: start the Print Spooler service (services.msc), or use System Restore.</div>') }
    $f = $Diff.flags
    $notes = @()
    if ($f.osChanged) { $notes += 'Windows was updated between BEFORE and AFTER, which also affects the results.' }
    if ($f.lateLoginBefore -or $f.lateLoginAfter) { $notes += 'Logged in late (more than 2 minutes after start) on a measured boot.' }
    if ($f.busyBefore -or $f.busyAfter) { $notes += 'Windows was busy (update, scan or indexing) during the idle readings.' }
    if ($f.settleNotMetBefore -or $f.settleNotMetAfter) { $notes += 'The PC did not go quiet within 5 minutes before the idle readings.' }
    if ($f.linkMissingBefore -or $f.linkMissingAfter) { $notes += 'A Geekbench result link is missing.' }
    if ($f.fingerprintMismatch) { $notes += 'BEFORE and AFTER were measured on different machines.' }
    foreach ($n in $notes) { [void]$sb.Append('<div class="note">' + (ConvertTo-HtmlText $n) + '</div>') }

    [void]$sb.Append('<h2>System</h2><table>')
    if ($Diff.system) { foreach ($r in (Get-SystemRows $Diff.system)) { [void]$sb.Append('<tr><th>' + (ConvertTo-HtmlText $r[0]) + '</th><td>' + (ConvertTo-HtmlText $r[1]) + '</td></tr>') } }
    [void]$sb.Append('</table>')
    [void]$sb.Append('<h2>Restore point</h2><table><tr><th>Name</th><th>Created (UTC)</th><th>Status</th></tr><tr><td>')
    if ($rp) { [void]$sb.Append((ConvertTo-HtmlText $rp['name']) + '</td><td>' + (ConvertTo-HtmlText $rp['createdUtc']) + '</td><td>' + $(if ($rp['ok']) { 'Created and verified' } else { 'Exception (instructor review)' })) }
    [void]$sb.Append('</td></tr></table>')

    [void]$sb.Append('<h2>Measurements</h2><table><tr><th>Measurement</th><th>Before</th><th>After</th><th>Change</th><th>Change %</th><th>Normal range (BEFORE spread)</th></tr>')
    if ($Diff.metrics) {
        foreach ($k in $script:MetricLabels.Keys) {
            $m = Get-Prop $Diff.metrics $k
            if (-not $m) { continue }
            $range = if ($null -ne $m.Range) { '&plusmn;' + (Format-Num $m.Range 2) } elseif ($k -eq 'BootBusySeconds') { 'one boot' } else { '' }
            [void]$sb.Append('<tr><td>' + $script:MetricLabels[$k] + '</td><td class="n">' + (Format-Num $m.Before 2) + '</td><td class="n">' + (Format-Num $m.After 2) + '</td><td class="n">' + (Format-Num $m.Change 2) + '</td><td class="n">' + $(if ($null -ne $m.Percent) { (Format-Num $m.Percent 1) + '%' } else { '' }) + '</td><td class="n">' + $range + '</td></tr>')
        }
    }
    [void]$sb.Append('</table>')
    $g = $Diff.geekbench
    [void]$sb.Append('<h2>Geekbench 6 (public links)</h2><table><tr><th>Stage</th><th>Run</th><th>Link</th></tr>')
    foreach ($pair in @(@('Before', $g.before), @('After', $g.after))) {
        $i = 0
        foreach ($l in @($pair[1].links)) { $i++; [void]$sb.Append('<tr><td>' + $pair[0] + '</td><td>' + $i + '</td><td>' + (ConvertTo-HtmlText $l) + '</td></tr>') }
    }
    [void]$sb.Append('</table>')
    if ($null -ne $g.multiGapPct -and $null -ne $g.multiChangePct) {
        $verdict = if ($g.changeBiggerThanGap) { 'bigger than the gap between your two BEFORE runs, so it may be a real change' } else { 'smaller than the gap between your two BEFORE runs, so it is not a real change. This is the expected result for debloating' }
        [void]$sb.Append('<p>Geekbench multi-core changed by ' + (Format-Num $g.multiChangePct 1) + '%; your two BEFORE runs differed by ' + (Format-Num $g.multiGapPct 1) + '%. The change is ' + $verdict + '.</p>')
    }
    [void]$sb.Append('<h2>Process table (for Q1)</h2><p>' + (ConvertTo-HtmlText $Diff.processTable.note) + '</p><table><tr><th>Gone after</th><th>RAM MB</th><th>CPU %</th></tr>')
    foreach ($p in @($Diff.processTable.gone)) { [void]$sb.Append('<tr><td>' + (ConvertTo-HtmlText $p.name) + '</td><td class="n">' + (Format-Num $p.ramMB 1) + '</td><td class="n">' + (Format-Num $p.cpuPct 3) + '</td></tr>') }
    [void]$sb.Append('</table><table><tr><th>New after</th><th>RAM MB</th><th>CPU %</th></tr>')
    foreach ($p in @($Diff.processTable.new)) { [void]$sb.Append('<tr><td>' + (ConvertTo-HtmlText $p.name) + '</td><td class="n">' + (Format-Num $p.ramMB 1) + '</td><td class="n">' + (Format-Num $p.cpuPct 3) + '</td></tr>') }
    [void]$sb.Append('</table>')
    [void]$sb.Append('<h2>Top processes in the first 5 minutes (cumulative CPU seconds at the read point)</h2><table><tr><th>Before</th><th>CPU s</th><th>After</th><th>CPU s</th></tr>')
    $tb = @($Diff.topBootProcesses.before); $ta = @($Diff.topBootProcesses.after)
    for ($i = 0; $i -lt [math]::Max($tb.Count, $ta.Count); $i++) {
        $x = if ($i -lt $tb.Count) { $tb[$i] } else { $null }; $y = if ($i -lt $ta.Count) { $ta[$i] } else { $null }
        [void]$sb.Append('<tr><td>' + (ConvertTo-HtmlText $(if ($x) { $x.name })) + '</td><td class="n">' + $(if ($x) { Format-Num $x.cpuSeconds 1 }) + '</td><td>' + (ConvertTo-HtmlText $(if ($y) { $y.name })) + '</td><td class="n">' + $(if ($y) { Format-Num $y.cpuSeconds 1 }) + '</td></tr>')
    }
    [void]$sb.Append('</table>')
    [void]$sb.Append('<h2>What changed</h2><table><tr><th>Item</th><th>Change</th></tr>')
    foreach ($c in @($Diff.startup.changed)) { [void]$sb.Append('<tr><td>Startup app: ' + (ConvertTo-HtmlText $c.Name) + '</td><td>' + (ConvertTo-HtmlText $c.Change) + '</td></tr>') }
    foreach ($r in @($Diff.appsRemoved)) { [void]$sb.Append('<tr><td>App: ' + (ConvertTo-HtmlText $r) + '</td><td>removed by the clean-up</td></tr>') }
    [void]$sb.Append('</table><p>Startup apps enabled: ' + (ConvertTo-HtmlText $Diff.startup.enabledBefore) + ' before, ' + (ConvertTo-HtmlText $Diff.startup.enabledAfter) + ' after. App packages removed by the clean-up: ' + @($Diff.appsRemoved).Count + '.</p>')
    [void]$sb.Append('<h2>Optional tweaks (detected state)</h2><table><tr><th>Setting</th><th>Before</th><th>After</th></tr>')
    foreach ($k in 'AnimationsOn', 'TransparencyOn', 'SearchIndexing', 'SysMain', 'UpdatePaused', 'UltimatePlan') {
        [void]$sb.Append('<tr><td>' + $k + '</td><td>' + (ConvertTo-HtmlText (Get-Prop $Diff.optional.before $k)) + '</td><td>' + (ConvertTo-HtmlText (Get-Prop $Diff.optional.after $k)) + '</td></tr>')
    }
    [void]$sb.Append('</table><h2>Printing</h2><p>Print Spooler and printers: ' + $(if ($Diff.printing.affected) { 'CHANGED - see the warning at the top.' } else { 'unchanged.' }) + '</p>')
    [void]$sb.Append('</body></html>')
    return $sb.ToString()
}

function Format-ResultRows {
    # Rows for the step 6 results card (inside the 72-char card). '---' = rule between sections.
    param([Parameter(Mandatory)]$Diff)
    $pm = [string][char]0x00B1
    $rows = @('---', ('{0,-24}{1,10}{2,10}{3,11}  {4,-13}' -f 'MEASUREMENT', 'BEFORE', 'AFTER', 'CHANGE', 'NORMAL RANGE'))
    $spec = @(
        @('CommittedGB', 'Idle RAM used', ' GB', 1), @('Processes', 'Running processes', '', 0),
        @('StartupEnabled', 'Startup apps on', '', 0), @('BootBusySeconds', 'Boot load (CPU sec)', '', 0), @('GbMulti', 'Geekbench multi-core', '', 0))
    foreach ($x in $spec) {
        $m = $null; if ($Diff.metrics) { $m = Get-Prop $Diff.metrics $x[0] }
        if (-not $m) { $rows += ('{0,-24}{1,10}' -f $x[1], 'n/a'); continue }
        $fmt = { param($v) if ($x[3] -gt 0) { ('{0:N1}' -f [double]$v) + $x[2] } else { '{0:N0}' -f [double]$v } }
        $chg = if ($x[0] -in 'BootBusySeconds', 'GbMulti' -and $null -ne $m.Percent) { ('{0:+0.0;-0.0;0.0}%' -f $m.Percent) } else { $s = & $fmt $m.Change; if ($m.Change -gt 0) { "+$s" } else { $s } }
        $rng = switch ($x[0]) {
            'StartupEnabled' { 'exact' }
            'BootBusySeconds' { 'one boot' }
            'GbMulti' { if ($null -ne $Diff.geekbench.multiGapPct) { $pm + ('{0:N1}%' -f $Diff.geekbench.multiGapPct) } else { '' } }
            default { if ($null -ne $m.Range) { $pm + (& $fmt $m.Range) } else { '' } }
        }
        $rows += ('{0,-24}{1,10}{2,10}{3,11}  {4,-13}' -f $x[1], (& $fmt $m.Before), (& $fmt $m.After), $chg, $rng)
    }
    $g = $Diff.geekbench
    if ($null -ne $g.changeBiggerThanGap) {
        $rows += '---'
        $t = if ($g.changeBiggerThanGap) { 'Geekbench changed by more than its normal range, so that change may be real. Say in Q1 what could explain it.' } else { 'Geekbench changed less than its normal range, so that change is not real. This is the expected result for debloating.' }
        $rows += @(Split-Words $t 72)
    }
    return $rows
}

function Protect-PersonalText {
    param([AllowEmptyString()][string]$Text)
    if (-not $Text) { return $Text }
    $t = $Text
    if ($env:USERPROFILE) {
        $t = $t.Replace($env:USERPROFILE, '%USERPROFILE%').Replace($env:USERPROFILE.Replace('\', '\\'), '%USERPROFILE%')
    }
    $t = [regex]::Replace($t, '(?i)\b[A-Z]:(\\\\|\\|/)Users(\\\\|\\|/)[^\\/"\s<>]+', '%USERPROFILE%')
    if ($env:COMPUTERNAME) { $t = [regex]::Replace($t, '(?i)\b' + [regex]::Escape($env:COMPUTERNAME) + '\b', '[computer]') }
    $stop = @('user', 'users', 'admin', 'administrator', 'student', 'owner', 'guest', 'pc', 'hp', 'dell', 'lenovo', 'asus', 'acer', 'msi', 'home', 'windows')
    if ($env:USERNAME -and $env:USERNAME.Length -ge 3 -and $stop -notcontains $env:USERNAME.ToLowerInvariant()) {
        $t = [regex]::Replace($t, '(?i)\b' + [regex]::Escape($env:USERNAME) + '\b', '[user]')
    }
    return $t
}

function Get-SystemRows {
    # The System table of the report: name and value, only for what this PC reported.
    param($System)
    $rows = New-Object System.Collections.Generic.List[object]
    $add = { param($n, $v) $t = ([string]$v).Trim(' ', ','); if ($t) { $rows.Add(@($n, $t)) } }
    $hw = Get-Prop $System 'hardware'
    & $add 'PC' ((@((Get-Prop $System 'model'), (Get-Prop $hw 'formFactor')) | Where-Object { $_ }) -join ', ')
    $c = Get-Prop $hw 'cpu'
    & $add 'Processor' ('{0}, {1} cores, {2} threads' -f (Get-Prop $System 'cpu'), (Get-Prop $System 'cores'), (Get-Prop $System 'logical'))
    if ($c) { & $add 'Processor details' ('{0} MHz base, {1} MB L2 cache, {2} MB L3 cache' -f (Get-Prop $c 'baseMHz'), (Get-Prop $c 'l2CacheMB'), (Get-Prop $c 'l3CacheMB')) }
    & $add 'Memory (RAM)' ('{0} GB' -f (Get-Prop $System 'ramGB'))
    $m = Get-Prop $hw 'memory'
    if ($m) {
        $n = 0
        foreach ($x in @(Get-Prop $m 'modules')) {
            if (-not $x) { continue }
            $n++; $sp = Get-Prop $x 'runningMTs'; if (-not $sp) { $sp = Get-Prop $x 'standardMTs' }
            & $add "RAM module $n" ((@("$(Get-Prop $x 'sizeGB') GB", (Get-Prop $x 'type'), $(if ($sp) { "$sp MT/s" }), $(if ((Get-Prop $x 'standardMTs') -and (Get-Prop $x 'standardMTs') -ne $sp) { "standard $(Get-Prop $x 'standardMTs') MT/s" })) | Where-Object { $_ }) -join ', ')
        }
        if (Get-Prop $m 'slots') { & $add 'RAM slots' ('{0} used of {1}' -f $n, (Get-Prop $m 'slots')) }
    }
    foreach ($x in @(Get-Prop $hw 'graphics')) { if ($x) { & $add 'Graphics' ((@((Get-Prop $x 'name'), $(if (Get-Prop $x 'memoryGB') { "$(Get-Prop $x 'memoryGB') GB" }), (Get-Prop $x 'screen')) | Where-Object { $_ }) -join ', ') } }
    & $add 'Motherboard' (Get-Prop $hw 'motherboard')
    $f = Get-Prop $hw 'firmware'
    if ($f) { & $add 'BIOS' ((@((Get-Prop $f 'version'), (Get-Prop $f 'date')) | Where-Object { $_ }) -join ', ') }
    foreach ($x in @(Get-Prop $hw 'disks')) { if ($x) { & $add $(if (Get-Prop $x 'hasWindows') { 'Disk with Windows' } else { 'Other disk' }) ((@((Get-Prop $x 'model'), (Get-Prop $x 'type'), (Get-Prop $x 'connection'), "$(Get-Prop $x 'sizeGB') GB", (Get-Prop $x 'health')) | Where-Object { $_ }) -join ', ') } }
    $d = Get-Prop $hw 'windowsDrive'
    if ($d) { & $add 'Windows drive space' ('{0} GB free of {1} GB' -f (Get-Prop $d 'freeGB'), (Get-Prop $d 'sizeGB')) }
    $p = Get-Prop $hw 'power'
    if ($p) { & $add 'Power plan' ('{0}, {1}' -f (Get-Prop $p 'plan'), $(if (Get-Prop $p 'onBattery') { 'on battery' } else { 'plugged in' })) }
    if (Get-Prop $hw 'pageFileMB') { & $add 'Page file' ("$(Get-Prop $hw 'pageFileMB') MB") }
    $v = Get-Prop $hw 'virtualizationSecurity'
    if ($v) { & $add 'Memory integrity' $(if (Get-Prop $v 'memoryIntegrity') { 'On' } else { 'Off' }) }
    & $add 'Windows' ('{0} {1}, build {2}.{3}' -f (Get-Prop $System 'os'), (Get-Prop $System 'displayVersion'), (Get-Prop $System 'build'), (Get-Prop $System 'ubr'))
    return , $rows.ToArray()
}

function Copy-ProtectedText {
    param([string]$Source, [string]$Dest, [string]$Text)
    if (-not $PSBoundParameters.ContainsKey('Text')) { $Text = [IO.File]::ReadAllText($Source, [Text.Encoding]::UTF8) }   # [string] defaults to '', never $null
    $dir = Split-Path $Dest
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    [IO.File]::WriteAllText($Dest, (Protect-PersonalText $Text), (New-Object System.Text.UTF8Encoding $false))
}

function Get-TrimmedMeasure {
    # BEFORE/AFTER for the ZIP: no full process list; printers as a count; Geekbench links merged in.
    param($Measure, $Bench)
    $h = ConvertTo-PlainHashtable $Measure
    if ($h.Contains('processes')) { $h.Remove('processes') }
    if ($h.Contains('printers') -and $h['printers']) { $h['printers'] = [ordered]@{ spoolerStatus = $h['printers']['spoolerStatus']; printerCount = @($h['printers']['printers']).Count } }
    if ($Bench) { $h['geekbench'] = ConvertTo-PlainHashtable $Bench }
    return $h
}

function New-SubmissionZip {
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$StudentId)
    $stage = Join-Path $env:TEMP ("cse216-zip-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force (Join-Path $stage 'data') | Out-Null
    try {
        $d = Join-Path $Folder 'data'
        foreach ($s in 'before', 'after') {
            $m = Read-JsonFile (Join-Path $d "$s.json")
            if ($m) { Copy-ProtectedText -Dest (Join-Path $stage "data\$s.json") -Text ((Get-TrimmedMeasure $m (Read-JsonFile (Join-Path $d "bench-$s.json"))) | ConvertTo-Json -Depth 10) }
        }
        $diff = Get-SubmissionDiff -Folder $Folder
        Copy-ProtectedText -Dest (Join-Path $stage 'data\diff.json') -Text ($diff | ConvertTo-Json -Depth 10)
        Copy-ProtectedText -Source (Join-Path $Folder 'state.json') -Dest (Join-Path $stage 'data\state.json')
        Copy-ProtectedText -Dest (Join-Path $stage 'report.html') -Text (ConvertTo-ReportHtml -Diff $diff -State (Get-AssignmentState -Folder $Folder))
        foreach ($n in 'prediction.txt', 'reflection.txt', 'restore-point-exception.txt') {
            $p = Join-Path $Folder $n
            if (Test-Path -LiteralPath $p) { Copy-ProtectedText -Source $p -Dest (Join-Path $stage $n) }
        }
        $zip = Join-Path $Folder ("{0}_CSE216.zip" -f $StudentId)
        if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
        Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -CompressionLevel Optimal
        return $zip
    } finally { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
}

function Invoke-ReportStep {
    # Builds the report, then the reflection; the ZIP is packed only after the reflection passes.
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$StudentId, [scriptblock]$BeforeReflection)
    $diff = Get-SubmissionDiff -Folder $Folder
    $state = Get-AssignmentState -Folder $Folder
    $html = ConvertTo-ReportHtml -Diff $diff -State $state
    [IO.File]::WriteAllText((Join-Path $Folder 'report.html'), (Protect-PersonalText $html), (New-Object System.Text.UTF8Encoding $false))
    $diffJson = $diff | ConvertTo-Json -Depth 10
    [IO.File]::WriteAllText((Join-Path $Folder 'data\diff.json'), $diffJson, (New-Object System.Text.UTF8Encoding $false))
    if ($BeforeReflection) { & $BeforeReflection $diff }
    $r = Join-Path $Folder 'reflection.txt'
    if (-not (Test-Path $r)) { New-AnswerTemplate -Kind Reflection -Path $r }
    $null = Wait-AnswerFile -Path $r -MinWords (Get-ReflectionMinWords) -Kind 'Reflection'
    $zip = New-SubmissionZip -Folder $Folder -StudentId $StudentId
    Set-StageComplete -Folder $Folder -Stage 'report' -Data @{ zip = (Split-Path $zip -Leaf) }
    return [pscustomobject]@{ Zip = $zip; Diff = $diff }
}

# ---------- cleanup ----------
function Get-UninstallerPath {
    # UninstallString may be quoted, unquoted with spaces (Geekbench 6 writes it unquoted), or followed by arguments.
    param([Parameter(Mandatory)][string]$UninstallString)
    $u = $UninstallString.Trim()
    if ($u.StartsWith('"')) { return $u.Substring(1, $u.IndexOf('"', 1) - 1) }
    if (Test-Path -LiteralPath $u -PathType Leaf) { return $u }
    $m = [regex]::Match($u, '^(.+?\.exe)(\s|$)', 'IgnoreCase')
    if ($m.Success) { return $m.Groups[1].Value }
    return $u
}

function Uninstall-Geekbench {
    # Returns $true when Geekbench is gone. The NSIS uninstaller relaunches itself from TEMP, so -Wait alone
    # returns early; wait up to 2 minutes for geekbench6.exe to disappear.
    foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*') {
        foreach ($e in @(Get-ItemProperty -Path $k -ErrorAction SilentlyContinue | Where-Object { $_ -and $_.PSObject.Properties.Name -contains 'DisplayName' -and $_.DisplayName -like 'Geekbench 6*' })) {
            $exe = Get-UninstallerPath ([string]$e.UninstallString)
            if (Test-Path -LiteralPath $exe) { Start-Process -FilePath $exe -ArgumentList '/S' -Wait | Out-Null }
        }
    }
    for ($i = 0; $i -lt 60; $i++) {
        if (-not (Get-GeekbenchExe)) { return $true }
        Start-Sleep -Seconds 2
    }
    return $false
}

function Remove-ToolsFolder {
    $p = Join-Path $env:ProgramData 'CSE216'
    if (Test-Path $p) { Remove-Item -LiteralPath $p -Recurse -Force }
}

function Invoke-Cleanup {
    param([Parameter(Mandatory)][string]$Folder)
    $s = Get-AssignmentState -Folder $Folder
    $pre = $false
    if ($s['stages'].Contains('check')) { $pre = [bool]$s['stages']['check']['data']['geekbenchPreinstalled'] }
    $done = @()
    if ($pre) { $done += 'Geekbench kept (you had it before)' }
    elseif (Uninstall-Geekbench) { $done += 'Geekbench uninstalled' }
    else { $done += 'NOTE: Geekbench could not be removed automatically. Remove it in Settings > Apps > Installed apps.' }
    Remove-ToolsFolder; $done += 'Downloaded tools deleted'
    if ($s['stages'].Contains('restorePoint') -and $s['stages']['restorePoint']['data']['throttleOverridden']) {
        Set-ThrottleValue -Value $s['stages']['restorePoint']['data']['throttlePrevious']
        $done += 'Restore-point limit put back'
    }
    Set-StageComplete -Folder $Folder -Stage 'cleanup' -Data @{ done = $done }
    return $done
}
