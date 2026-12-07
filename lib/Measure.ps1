# lib/Measure.ps1 - measurements (spec 4.5) and Geekbench runs. Read-only, except installing
# Geekbench (steps 2 and 6) and writing files in the working folder.
Set-StrictMode -Version 2.0
. "$PSScriptRoot\Page.ps1"

$script:BootWindowSeconds = 300
$script:LateLoginSeconds = 120
$script:NoiseProcesses = @('TiWorker', 'MsMpEng', 'SearchIndexer', 'TrustedInstaller')
$script:GeekbenchMode = 'Cli'      # Cli | GuiPaste (decided by spike 1)
$script:GeekbenchUrlPattern = '^https://browser\.geekbench\.com/v6/cpu/\d+$'

if (-not (Get-Command Get-UptimeSeconds -ErrorAction SilentlyContinue)) {
    function Get-UptimeSeconds { $t = [double][Environment]::TickCount; if ($t -lt 0) { $t += 4294967296 }; return [math]::Round($t / 1000, 1) }
}

# ---------- raw counters ----------
function Get-RawCpu {
    # Cumulative idle seconds per logical processor since boot (PERF_100NSEC_TIMER_INV raw values).
    $rows = @(Get-CimInstance -ClassName Win32_PerfRawData_PerfOS_Processor | Where-Object { $_.Name -ne '_Total' })
    return [pscustomobject]@{
        IdleSeconds = @($rows | ForEach-Object { [double]$_.PercentProcessorTime / 1e7 })
        Stamp100ns  = [double]($rows | Select-Object -First 1).Timestamp_Sys100NS
    }
}

function Get-LoginOffset {
    # Seconds from boot until the signed-in user's explorer.exe started (uses ages, not the wall clock).
    $ex = @(Get-Process -Name explorer -ErrorAction SilentlyContinue | Sort-Object StartTime)
    if ($ex.Count -eq 0) { return $null }
    $age = ((Get-Date) - $ex[0].StartTime).TotalSeconds
    return [math]::Round((Get-UptimeSeconds) - $age, 0)
}

function Get-TopProcessesByTotalCpu {
    param([int]$Top = 10)
    $g = Get-Process | Where-Object { $_.Id -ne 0 } | ForEach-Object {
        $t = $null; try { $t = $_.TotalProcessorTime.TotalSeconds } catch { }
        if ($null -ne $t) { [pscustomobject]@{ name = $_.ProcessName; cpu = $t } }
    } | Group-Object name | ForEach-Object { [pscustomobject]@{ name = $_.Name; cpuSeconds = [math]::Round(($_.Group | Measure-Object cpu -Sum).Sum, 1) } }
    return @($g | Sort-Object cpuSeconds -Descending | Select-Object -First $Top)
}

function Test-FreshBoot { return ((Get-UptimeSeconds) -lt $script:BootWindowSeconds) }

function Get-BootLoad {
    param([int]$WindowSeconds = $script:BootWindowSeconds, [scriptblock]$OnTick)
    while ($true) {
        $up = Get-UptimeSeconds
        if ($up -ge $WindowSeconds) { break }
        if ($OnTick) { & $OnTick $up $WindowSeconds }
        Start-Sleep -Seconds ([math]::Min(5, [math]::Ceiling($WindowSeconds - $up)))
    }
    $raw = Get-RawCpu
    $at = Get-UptimeSeconds
    $busy = 0.0
    foreach ($idle in $raw.IdleSeconds) { $busy += [math]::Max(0, $at - $idle) }
    $login = Get-LoginOffset
    return [pscustomobject]@{
        BusySeconds        = [math]::Round($busy, 1)
        ReadAtUptime       = $at
        LogicalProcessors  = @($raw.IdleSeconds).Count
        LoginOffsetSeconds = $login
        LateLogin          = [bool]($null -ne $login -and $login -gt $script:LateLoginSeconds)
        TopBootProcesses   = @(Get-TopProcessesByTotalCpu -Top 10)
    }
}

function Get-CpuPct {
    param([int]$Seconds = 5)
    $a = Get-RawCpu
    Start-Sleep -Seconds $Seconds
    $b = Get-RawCpu
    $dt = ($b.Stamp100ns - $a.Stamp100ns) / 1e7
    if ($dt -le 0) { return 0 }
    $n = @($a.IdleSeconds).Count
    $idle = 0.0
    for ($i = 0; $i -lt $n; $i++) { $idle += ($b.IdleSeconds[$i] - $a.IdleSeconds[$i]) }
    return [math]::Round([math]::Max(0, 100 * (1 - $idle / ($n * $dt))), 1)
}

function Wait-Settle {
    param([double]$ThresholdPercent = 10, [int]$IntervalSeconds = 5, [int]$WindowSeconds = 60, [int]$CapSeconds = 300, [scriptblock]$OnTick)
    $need = [math]::Max(1, [int]($WindowSeconds / $IntervalSeconds))
    $q = New-Object System.Collections.Generic.Queue[double]
    $elapsed = 0
    while ($elapsed -lt $CapSeconds) {
        $q.Enqueue((Get-CpuPct -Seconds $IntervalSeconds))
        $elapsed += $IntervalSeconds
        while ($q.Count -gt $need) { [void]$q.Dequeue() }
        $avg = ($q | Measure-Object -Average).Average
        if ($OnTick) { & $OnTick $elapsed $avg }
        if ($q.Count -ge $need -and $avg -lt $ThresholdPercent) {
            return [pscustomobject]@{ Met = $true; Seconds = $elapsed; AvgCpuPct = [math]::Round($avg, 1) }
        }
    }
    return [pscustomobject]@{ Met = $false; Seconds = $elapsed; AvgCpuPct = [math]::Round($avg, 1) }
}

function Get-MemoryNow {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    return [pscustomobject]@{
        CommittedGB = [math]::Round(($os.TotalVirtualMemorySize - $os.FreeVirtualMemory) / 1MB, 2)
        AvailableGB = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
    }
}
function Get-ProcessCount { return @(Get-Process).Count }
function Get-RunningServiceCount { return @(Get-CimInstance -ClassName Win32_Service -Filter "State='Running'").Count }
function Get-StartupEnabledCount {
    if (Get-Command Get-StartupItems -ErrorAction SilentlyContinue) { return @(Get-StartupItems | Where-Object { $_.Enabled }).Count }
    return $null
}

function Get-ProcSnapshot {
    $h = @{}
    foreach ($p in (Get-Process)) {
        if ($p.Id -eq 0) { continue }
        $t = $null; try { $t = $p.TotalProcessorTime.TotalSeconds } catch { }
        $h[$p.Id] = [pscustomobject]@{ name = $p.ProcessName; cpu = $t; ram = [double]$p.WorkingSet64 }
    }
    return $h
}

function Measure-Interval {
    # One sample: CPU %, context switches/s and per-process CPU share + RAM over $Seconds.
    param([int]$Seconds = 60)
    $sys0 = Get-CimInstance -ClassName Win32_PerfRawData_PerfOS_System
    $c0 = Get-RawCpu; $p0 = Get-ProcSnapshot
    Start-Sleep -Seconds $Seconds
    $sys1 = Get-CimInstance -ClassName Win32_PerfRawData_PerfOS_System
    $c1 = Get-RawCpu; $p1 = Get-ProcSnapshot
    $dt = ($c1.Stamp100ns - $c0.Stamp100ns) / 1e7
    if ($dt -le 0) { $dt = $Seconds }
    $n = @($c0.IdleSeconds).Count
    $idle = 0.0
    for ($i = 0; $i -lt $n; $i++) { $idle += ($c1.IdleSeconds[$i] - $c0.IdleSeconds[$i]) }
    $cpuPct = [math]::Round([math]::Max(0, 100 * (1 - $idle / ($n * $dt))), 2)
    $csDt = ([double]$sys1.Timestamp_Sys100NS - [double]$sys0.Timestamp_Sys100NS) / 1e7
    $cs = if ($csDt -gt 0) { [math]::Round(([double]$sys1.ContextSwitchesPersec - [double]$sys0.ContextSwitchesPersec) / $csDt, 0) } else { $null }
    $rows = foreach ($id in $p1.Keys) {
        $b = $p1[$id]; $a = $null
        if ($p0.ContainsKey($id)) { $a = $p0[$id] }
        $d = 0.0
        if ($a -and $null -ne $a.cpu -and $null -ne $b.cpu) { $d = [math]::Max(0, $b.cpu - $a.cpu) }
        [pscustomobject]@{ name = $b.name; cpu = $d; ram = $b.ram }
    }
    $procs = $rows | Group-Object name | ForEach-Object {
        [pscustomobject]@{
            name   = $_.Name
            count  = $_.Count
            cpuPct = [math]::Round(100 * (($_.Group | Measure-Object cpu -Sum).Sum) / ($n * $dt), 3)
            ramMB  = [math]::Round((($_.Group | Measure-Object ram -Sum).Sum) / 1MB, 1)
        }
    }
    return [pscustomobject]@{ CpuPct = $cpuPct; ContextSwitchesPerSec = $cs; Processes = @($procs) }
}

function Get-Median {
    param([double[]]$Values)
    $v = @($Values | Where-Object { $null -ne $_ } | Sort-Object)
    if ($v.Count -eq 0) { return $null }
    if ($v.Count % 2) { return $v[[int][math]::Floor($v.Count / 2)] }
    return ($v[$v.Count / 2 - 1] + $v[$v.Count / 2]) / 2
}

function Get-IdleSamples {
    param([int]$Count = 3, [int]$Seconds = 30, [scriptblock]$OnTick)
    $mem = @(); $pc = @(); $svc = @(); $st = @(); $cpu = @(); $cs = @()
    $agg = @{}
    for ($i = 1; $i -le $Count; $i++) {
        if ($OnTick) { & $OnTick $i $Count }
        $m = Measure-Interval -Seconds $Seconds
        $mem += Get-MemoryNow; $pc += Get-ProcessCount; $svc += Get-RunningServiceCount
        $cpu += $m.CpuPct; $cs += $m.ContextSwitchesPerSec
        foreach ($p in $m.Processes) {
            if (-not $agg.ContainsKey($p.name)) { $agg[$p.name] = [pscustomobject]@{ name = $p.name; cpuPct = 0.0; ramMB = 0.0; count = 0 } }
            $agg[$p.name].cpuPct += [double]$p.cpuPct / $Count
            $agg[$p.name].ramMB = [math]::Max($agg[$p.name].ramMB, [double]$p.ramMB)
            if ($p.PSObject.Properties.Name -contains 'count') { $agg[$p.name].count = [math]::Max($agg[$p.name].count, [int]$p.count) }
        }
    }
    $st = Get-StartupEnabledCount
    $all = @($agg.Values | ForEach-Object { [pscustomobject]@{ name = $_.name; count = $_.count; cpuPct = [math]::Round($_.cpuPct, 3); ramMB = [math]::Round($_.ramMB, 1) } })
    $topCpu = @($all | Sort-Object cpuPct -Descending | Select-Object -First 10)
    $topRam = @($all | Sort-Object ramMB -Descending | Select-Object -First 10)
    $busy = @($topCpu | Where-Object { $script:NoiseProcesses -contains $_.name -and $_.cpuPct -gt 0 }).Count -gt 0
    $range = { param($v) $v = @($v | Where-Object { $null -ne $_ } | ForEach-Object { [double]$_ }); if ($v.Count) { $m = $v | Measure-Object -Maximum -Minimum; [math]::Round($m.Maximum - $m.Minimum, 3) } else { $null } }
    $spread = [ordered]@{
        committedGB = (& $range @($mem | ForEach-Object { $_.CommittedGB })); availableGB = (& $range @($mem | ForEach-Object { $_.AvailableGB }))
        processes = (& $range $pc); runningServices = (& $range $svc); idleCpuPct = (& $range $cpu)
    }
    return [pscustomobject]@{
        CommittedGB           = Get-Median ([double[]]@($mem | ForEach-Object { $_.CommittedGB }))
        AvailableGB           = Get-Median ([double[]]@($mem | ForEach-Object { $_.AvailableGB }))
        Processes             = [int](Get-Median ([double[]]$pc))
        RunningServices       = [int](Get-Median ([double[]]$svc))
        StartupEnabled        = $st
        IdleCpuPct            = Get-Median ([double[]]$cpu)
        ContextSwitchesPerSec = Get-Median ([double[]]@($cs | Where-Object { $null -ne $_ }))
        TopCpu                = $topCpu
        TopRam                = $topRam
        BusyFlag              = [bool]$busy
        AllProcesses          = $all
        Spread                = [pscustomobject]$spread
    }
}

# ---------- other snapshots ----------
function Get-PrinterSafety {
    $sp = Get-Service -Name Spooler -ErrorAction SilentlyContinue
    $pr = @(Get-CimInstance -ClassName Win32_Printer -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.Name } | Sort-Object)
    return [pscustomobject]@{ spoolerStatus = $(if ($sp) { [string]$sp.Status } else { 'Missing' }); spoolerStartType = $(if ($sp) { [string]$sp.StartType } else { '' }); printers = $pr }
}

function Compare-PrinterSafety {
    param([Parameter(Mandatory)]$Before, [Parameter(Mandatory)]$After)
    $missing = @($Before.printers | Where-Object { @($After.printers) -notcontains $_ })
    $spool = ($Before.spoolerStatus -eq 'Running' -and $After.spoolerStatus -ne 'Running')
    return [pscustomobject]@{ Affected = [bool]($spool -or $missing.Count -gt 0); SpoolerStopped = [bool]$spool; MissingPrinters = $missing }
}

function Get-ServiceBrief {
    param([string]$Name)
    $s = Get-CimInstance -ClassName Win32_Service -Filter "Name='$Name'" -ErrorAction SilentlyContinue
    if (-not $s) { return 'Missing' }
    return "$($s.StartMode)/$($s.State)"
}

function Get-OptionalTweakState {
    $anim = $true
    try { $anim = ((Get-ItemProperty 'HKCU:\Control Panel\Desktop\WindowMetrics' -Name MinAnimate -ErrorAction Stop).MinAnimate -ne '0') } catch { }
    $transp = $true
    try { $transp = ([int](Get-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name EnableTransparency -ErrorAction Stop).EnableTransparency -ne 0) } catch { }
    $paused = $false
    try {
        $exp = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' -Name PauseUpdatesExpiryTime -ErrorAction Stop).PauseUpdatesExpiryTime
        $paused = ([DateTime]::Parse($exp).ToUniversalTime() -gt [DateTime]::UtcNow)
    } catch { }
    $plan = $null
    try { $plan = [string](Get-CimInstance -Namespace root\cimv2\power -ClassName Win32_PowerPlan -Filter 'IsActive=True' -ErrorAction Stop).InstanceID } catch { }
    return [pscustomobject]@{
        AnimationsOn   = [bool]$anim
        TransparencyOn = [bool]$transp
        SearchIndexing = Get-ServiceBrief 'WSearch'
        SysMain        = Get-ServiceBrief 'SysMain'
        UpdatePaused   = [bool]$paused
        UltimatePlan   = [bool]($plan -match 'e9a42b02-d5df-448d-aa00-03f14749eb61')
        PowerPlanId    = $plan
    }
}

function ConvertTo-HardwareText {
    # Makers often leave placeholder text in these fields. Returns $null for those.
    param([AllowNull()][AllowEmptyString()][string]$Text)
    $t = ([string]$Text -replace '[\x00-\x1f]', ' ' -replace '\s+', ' ').Trim()
    if (-not $t -or $t -match '^(to be filled.*|default string|system (manufacturer|product name|version)|not (applicable|available|specified)|unknown|none|n/a|o\.?e\.?m\.?|undefined|[0x.\- ]+)$') { return $null }
    return $t
}

function Get-HardwareInfo {
    # The parts that explain performance. Never reads serial numbers, network addresses, disk labels or USB drives.
    # Each part is read on its own: one that a PC does not report stays empty and never stops the step.
    $h = [ordered]@{ formFactor = $null; cpu = $null; memory = $null; graphics = @(); motherboard = $null; firmware = $null; disks = @(); windowsDrive = $null; power = $null; pageFileMB = $null; virtualizationSecurity = $null }
    try { $p = Get-PcProfile; $h.formFactor = $(if ($p.IsVM) { 'Virtual machine' } elseif ($p.IsLaptop) { 'Laptop' } else { 'Desktop' }) } catch { }
    try {
        $c = Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop | Select-Object -First 1
        $h.cpu = [ordered]@{ baseMHz = [int]$c.MaxClockSpeed; l2CacheMB = [math]::Round($c.L2CacheSize / 1024, 1); l3CacheMB = [math]::Round($c.L3CacheSize / 1024, 1) }
    } catch { }
    try {
        $types = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 27 = 'LPDDR'; 28 = 'LPDDR2'; 29 = 'LPDDR3'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
        $m = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)
        $slots = 0; try { $slots = [int](Get-CimInstance -ClassName Win32_PhysicalMemoryArray -ErrorAction Stop | Where-Object { $_.Use -eq 3 } | Measure-Object MemoryDevices -Sum).Sum } catch { }
        $h.memory = [ordered]@{ slots = $slots; modules = @($m | ForEach-Object {
            [ordered]@{ sizeGB = [math]::Round($_.Capacity / 1GB, 1); type = $(if ($types.ContainsKey([int]$_.SMBIOSMemoryType)) { $types[[int]$_.SMBIOSMemoryType] } else { $null }); standardMTs = $(if ($_.Speed) { [int]$_.Speed } else { $null }); runningMTs = $(if ($_.ConfiguredClockSpeed) { [int]$_.ConfiguredClockSpeed } else { $null }) } }) }
    } catch { }
    try {
        # Win32_VideoController cannot report more than 4 GB; the driver's own registry value can.
        $vram = @{}
        Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' } | ForEach-Object {
            $n = $_.GetValue('DriverDesc'); $q = $_.GetValue('HardwareInformation.qwMemorySize'); if ($n -and $q -is [long]) { $vram[[string]$n] = $q } }
        $h.graphics = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop | Where-Object { $_.PNPDeviceID -notlike 'ROOT\*' } | ForEach-Object {   # ROOT = virtual screens made by software
            $b = if ($vram.ContainsKey([string]$_.Name)) { $vram[[string]$_.Name] } else { $_.AdapterRAM }
            [ordered]@{ name = ConvertTo-HardwareText $_.Name; memoryGB = $(if ($b) { [math]::Round($b / 1GB, 1) } else { $null }); driver = [string]$_.DriverVersion
                screen = $(if ($_.CurrentHorizontalResolution) { '{0} x {1}, {2} Hz' -f $_.CurrentHorizontalResolution, $_.CurrentVerticalResolution, $_.CurrentRefreshRate } else { $null }) } })
    } catch { }
    try { $b = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction Stop | Select-Object -First 1; $h.motherboard = ConvertTo-HardwareText ('{0} {1}' -f (ConvertTo-HardwareText $b.Manufacturer), (ConvertTo-HardwareText $b.Product)) } catch { }
    try { $b = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop | Select-Object -First 1; $h.firmware = [ordered]@{ version = ConvertTo-HardwareText $b.SMBIOSBIOSVersion; date = $(if ($b.ReleaseDate) { $b.ReleaseDate.ToString('yyyy-MM-dd') } else { $null }) } } catch { }
    try {
        $ns = 'root\Microsoft\Windows\Storage'
        $win = $null; try { $win = [string](Get-CimInstance -Namespace $ns -ClassName MSFT_Partition -ErrorAction Stop | Where-Object { [string]$_.DriveLetter -eq $env:SystemDrive.Substring(0, 1) } | Select-Object -First 1).DiskNumber } catch { }
        $bus = @{ 3 = 'ATA'; 8 = 'RAID'; 10 = 'SAS'; 11 = 'SATA'; 12 = 'SD'; 13 = 'MMC'; 17 = 'NVMe'; 19 = 'UFS' }
        $h.disks = @(Get-CimInstance -Namespace $ns -ClassName MSFT_PhysicalDisk -ErrorAction Stop | Where-Object { [int]$_.BusType -ne 7 -or [string]$_.DeviceId -eq $win } | ForEach-Object {
            [ordered]@{ model = ConvertTo-HardwareText $_.Model; type = $(switch ([int]$_.MediaType) { 3 { 'HDD' } 4 { 'SSD' } default { 'Unknown' } }); connection = $(if ($bus.ContainsKey([int]$_.BusType)) { $bus[[int]$_.BusType] } else { 'Other' })
                sizeGB = [int]($_.Size / 1e9); health = $(switch ([int]$_.HealthStatus) { 0 { 'Healthy' } 1 { 'Warning' } 2 { 'Unhealthy' } default { 'Unknown' } }); hasWindows = ([string]$_.DeviceId -eq $win) } })
    } catch { }
    try { $d = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'" -ErrorAction Stop; $h.windowsDrive = [ordered]@{ sizeGB = [int]($d.Size / 1e9); freeGB = [int]($d.FreeSpace / 1e9) } } catch { }
    try {
        # Only the plans Windows ships with are named; a plan with the student's own name is 'Custom'.
        $plans = @{ '381b4222-f694-41f0-9685-ff5bb260df2e' = 'Balanced'; '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' = 'High performance'; 'a1841308-3541-4fab-bc81-f71556f20b4a' = 'Power saver' }
        $g = [regex]::Match(((& "$env:SystemRoot\System32\powercfg.exe" /getactivescheme) -join ' '), '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}').Value
        $bat = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue)
        $h.power = [ordered]@{ plan = $(if ($plans.ContainsKey($g)) { $plans[$g] } else { 'Custom' }); onBattery = $(if ($bat.Count) { [int]$bat[0].BatteryStatus -eq 1 } else { $false }) }
    } catch { }
    try { $h.pageFileMB = [int](Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction Stop | Measure-Object AllocatedBaseSize -Sum).Sum } catch { }
    try {
        # Memory integrity (service 2) protects the PC but costs some processor speed.
        $g = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction Stop
        $h.virtualizationSecurity = [ordered]@{ running = ([int]$g.VirtualizationBasedSecurityStatus -eq 2); memoryIntegrity = (@($g.SecurityServicesRunning) -contains 2) }
    } catch { }
    return [pscustomobject]$h
}

function Get-SystemInfo {
    $cpu = Get-CimInstance -ClassName Win32_Processor | Select-Object -First 1
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $ubr = $null; $disp = $null
    try { $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'; $ubr = [int]$cv.UBR; $disp = [string]$cv.DisplayVersion } catch { }
    return [pscustomobject]@{
        cpu = [string]$cpu.Name.Trim(); cores = [int]$cpu.NumberOfCores; logical = [int]$cpu.NumberOfLogicalProcessors
        ramGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1); model = ("$($cs.Manufacturer) $($cs.Model)").Trim()
        os = [string]$os.Caption; build = [int]$os.BuildNumber; ubr = $ubr; displayVersion = $disp; hardware = Get-HardwareInfo
    }
}

function Get-MachineUuid { return [string](Get-CimInstance -ClassName Win32_ComputerSystemProduct).UUID }

function Get-Fingerprint {
    param([Parameter(Mandatory)][string]$SemesterTag)
    $sha = [Security.Cryptography.SHA256]::Create()
    $bytes = [Text.Encoding]::UTF8.GetBytes($SemesterTag + '|' + (Get-MachineUuid))
    return (($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) -join '')
}

# ---------- Geekbench ----------
function Test-GeekbenchUrl {
    param([AllowEmptyString()][AllowNull()][string]$Url)
    if (-not $Url) { return $false }
    return [bool]($Url -cmatch $script:GeekbenchUrlPattern)
}

function ConvertFrom-GeekbenchOutput {
    param([Parameter(Mandatory, Position = 0)][AllowEmptyString()][string]$Text)
    $url = $null; $claim = $null
    foreach ($m in [regex]::Matches($Text, 'https://browser\.geekbench\.com/v6/cpu/\d+(/claim\?key=\w+)?')) {
        if ($m.Groups[1].Success) { if (-not $claim) { $claim = $m.Value } } elseif (-not $url) { $url = $m.Value }
    }
    $single = $null; $multi = $null
    if ($Text -match 'Single-Core Score\s+(\d+)') { $single = [int]$Matches[1] }
    if ($Text -match 'Multi-Core Score\s+(\d+)') { $multi = [int]$Matches[1] }
    return [pscustomobject]@{ Url = $url; ClaimUrl = $claim; Single = $single; Multi = $multi }
}

function Get-GeekbenchExe {
    foreach ($p in @((Join-Path $env:ProgramFiles 'Geekbench 6\geekbench6.exe'), (Join-Path ${env:ProgramFiles(x86)} 'Geekbench 6\geekbench6.exe'))) {
        if ($p -and (Test-Path $p)) { return $p }
    }
    return $null
}

function Install-Geekbench {
    $exe = Get-GeekbenchExe
    if ($exe) { return $exe }
    $setup = Join-Path $env:ProgramData ('CSE216\tools\geekbench\' + 'Geekbench-6.7.1-WindowsSetup.exe')
    if (Get-Command Assert-ToolHash -ErrorAction SilentlyContinue) { Assert-ToolHash $setup }
    $p = Start-Process -FilePath $setup -ArgumentList '/S' -Wait -PassThru
    if ($p.ExitCode -ne 0) { throw "Geekbench installer exit code $($p.ExitCode)" }
    $exe = Get-GeekbenchExe
    if (-not $exe) { throw 'Geekbench was installed but geekbench6.exe was not found.' }
    return $exe
}

function Invoke-Geekbench {
    # Runs one Geekbench 6 CPU benchmark and returns its console text.
    $exe = Install-Geekbench
    $sig = Get-AuthenticodeSignature -FilePath $exe
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'Primate Labs') { throw 'geekbench6.exe is not signed by Primate Labs.' }
    $out = Join-Path $env:TEMP ("cse216-gb-{0}.txt" -f [guid]::NewGuid().ToString('N'))
    try {
        $p = Start-Process -FilePath $exe -ArgumentList '--cpu' -Wait -PassThru -NoNewWindow -RedirectStandardOutput $out
        $text = if (Test-Path $out) { Get-Content -Raw -Encoding UTF8 $out } else { '' }
        if ($p.ExitCode -ne 0 -and $text -notmatch 'browser\.geekbench\.com') { throw "Geekbench exit code $($p.ExitCode)" }
        return $text
    } finally { Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue }
}

function Invoke-GeekbenchRun {
    param([int]$Index, [int]$CoolDownSeconds = 60)
    try { $text = Invoke-Geekbench } catch {
        # A Windows crash code (0xC0000005 = -1073741819, seen once in testing): cool down and run it once more. Offline gives -1: no repeat.
        if ($_.Exception.Message -notmatch '^Geekbench exit code -107\d{7}$') { throw }
        Write-Host "  ....     Geekbench crashed. Trying again after a $CoolDownSeconds-second cool-down" -ForegroundColor DarkGray
        Start-Sleep -Seconds $CoolDownSeconds
        $text = Invoke-Geekbench
    }
    $r =ConvertFrom-GeekbenchOutput ([string]$text)
    if (-not (Test-GeekbenchUrl $r.Url)) { throw 'Geekbench finished but no public result link was found (upload failed?).' }
    return [pscustomobject]@{ Index = $Index; Url = $r.Url; ClaimUrl = $r.ClaimUrl; Single = $r.Single; Multi = $r.Multi; Utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ') }
}

function Write-JsonFile {
    param([string]$Path, $Object)
    $dir = Split-Path $Path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    $json = $Object | ConvertTo-Json -Depth 10
    [IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding $false))
}

function Read-GeekbenchScore {
    param([Parameter(Mandatory, Position = 0)][string]$Label)
    while ($true) {
        $a = [string](Read-TypedAnswer ("Type the $Label Score from the result page"))
        if ($a -match '^\s*(\d{2,6})\s*$') { return [int]$Matches[1] }
        Write-Host '  Type the number only, for example 1234.' -ForegroundColor Yellow
    }
}

function Read-GeekbenchScores {
    # The free Geekbench prints only the result link; the student reads the two scores off that page. Asked after the last run, so typing never disturbs a run.
    param([object[]]$Runs)
    if (Test-PageMode) {
        $keys = @(foreach ($x in $Runs) { "s$($x.Index)"; "m$($x.Index)" }); $err = ''
        while ($true) {
            $items = @(foreach ($x in $Runs) { [ordered]@{ index = $x.Index; url = $x.Url } })
            $a = Request-PageAnswer ([ordered]@{ kind = 'scores'; items = $items; error = $err })
            if ($null -eq $a) { break }
            $m = ConvertFrom-PageMap -Text $a -Keys $keys
            if (@($m.Values | Where-Object { $_ -notmatch '^\s*[0-9]{2,6}\s*$' }).Count -eq 0) { foreach ($x in $Runs) { $x.Single = [int]$m["s$($x.Index)"]; $x.Multi = [int]$m["m$($x.Index)"] }; return }
            $err = 'Enter numbers only, for example 1234.'
        }
    }
    foreach ($x in $Runs) {
        if (-not $env:CSE216_TEST_ANSWERS) { try { Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList $x.Url } catch { } }
        Write-Host ''
        Write-Host ("  Run {0}: your result page opens in the browser: {1}" -f $x.Index, $x.Url) -ForegroundColor White
        Write-Host '  Type the two scores shown at the top of that page.' -ForegroundColor White
        $x.Single = Read-GeekbenchScore 'Single-Core'
        $x.Multi = Read-GeekbenchScore 'Multi-Core'
    }
}

function Get-BenchRunCount {
    # BEFORE runs twice: the gap between the two runs is the normal range. AFTER needs one run to compare with it.
    param([Parameter(Mandatory)][ValidateSet('Before', 'After')][string]$Stage)
    if ($Stage -eq 'Before') { return 2 }
    return 1
}

function Invoke-BenchStage {
    param([Parameter(Mandatory)][ValidateSet('Before', 'After')][string]$Stage, [Parameter(Mandatory)][string]$Folder, [int]$Runs = (Get-BenchRunCount $Stage), [int]$CoolDownSeconds = 60, [scriptblock]$OnTick)
    $links = @(); $errors = @(); $claims = @(); $done = @()
    Close-Page 'Geekbench is starting. Leave the PC alone. You can close this page; a new one opens when it needs you.'
    for ($i = 1; $i -le $Runs; $i++) {
        if ($i -gt 1) {
            if ($OnTick) { & $OnTick 'cooldown' $i }
            Start-Sleep -Seconds $CoolDownSeconds
        }
        if ($OnTick) { & $OnTick 'run' $i }
        try {
            $r = Invoke-GeekbenchRun -Index $i -CoolDownSeconds $CoolDownSeconds
            $done += $r
            if ($r.ClaimUrl) { $claims += $r.ClaimUrl }
        } catch {
            $errors += ("run {0}: {1}" -f $i, $_.Exception.Message)
        }
    }
    $ask = @($done | Where-Object { $null -eq $_.Single -or $null -eq $_.Multi })
    if ($ask.Count -gt 0) {
        Set-PageScreen $(if ($Stage -eq 'Before') { 2 } else { 6 }) 'Copy your Geekbench scores' 'read' @('Measuring is finished. You can use the PC again.', 'Open each result and copy the two large numbers at the top of that page.')
        Read-GeekbenchScores -Runs $ask
    }
    $typed = @($ask | ForEach-Object { $_.Index })
    foreach ($r in $done) { $links += [pscustomobject]@{ index = $r.Index; url = $r.Url; single = $r.Single; multi = $r.Multi; scoresTyped = ($typed -contains $r.Index); utc = $r.Utc } }
    $key = 'bench' + $Stage
    $data = [ordered]@{ schemaVersion = 1; stage = $Stage.ToLowerInvariant(); mode = $script:GeekbenchMode; runs = $links; errors = $errors; linkMissing = [bool]($links.Count -lt $Runs) }
    Write-JsonFile -Path (Join-Path $Folder ("data\bench-{0}.json" -f $Stage.ToLowerInvariant())) -Object $data
    if ($claims.Count -gt 0) {
        $lo = Join-Path $Folder 'local-only'
        New-Item -ItemType Directory -Force $lo | Out-Null
        [IO.File]::AppendAllText((Join-Path $lo 'geekbench-claim-links.txt'), (($claims -join [Environment]::NewLine) + [Environment]::NewLine), (New-Object System.Text.UTF8Encoding $false))
    }
    Set-StageComplete -Folder $Folder -Stage $key -Data @{ links = @($links | ForEach-Object { $_.url }); linkMissing = $data.linkMissing; errors = $errors }
    return [pscustomobject]@{ Links = @($links); Errors = $errors; LinkMissing = $data.linkMissing }
}
