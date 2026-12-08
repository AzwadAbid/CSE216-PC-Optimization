# lib/Startup.ps1 - the items Task Manager's Startup tab shows (spec 4.6). Read-only.
Set-StrictMode -Version 2.0

# Everything can be off except security. Hardware: turn it on again if something stops working. Sync: files sync only while the app is open.
$script:SecurityPattern = '\b(SecurityHealth|Windows Security|Defender|ESET|Kaspersky|Bitdefender|Avast|AVG|Norton|NortonLifeLock|Gen Digital|McAfee|Malwarebytes|Sophos|Trend Micro|Avira|Quick ?Heal|K7|Panda|Webroot|F-Secure|WithSecure|Comodo|360 Total Security|TotalAV|Anti-?Virus|Internet Security)\b'
$script:SyncPattern = '\b(OneDrive|Google ?Drive(FS)?|Dropbox|iCloud\w*)\b'
$script:HardwarePattern = '\b(Intel|AMD|Advanced Micro Devices|NVIDIA|Realtek|Synaptics|ELAN|Elantech|Dolby|Waves|Conexant|Cirrus|HP|HP Inc|Hewlett[- ]Packard|Epson|Seiko Epson|Canon|Brother|Lenovo|Dell|ASUS|ASUSTeK|Acer|MSI|Micro-Star|Samsung|Huawei|Logitech|Logi|Razer|Alps|Nahimic|DTS|Fortemedia|Wacom)\b'
$script:ApprovedBase = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'

function Get-StartupTag {
    param([string]$Name, [string]$Publisher)
    $s = "$Name $Publisher"
    if ($s -match $script:SecurityPattern) { return 'Security' }
    if ($s -match $script:SyncPattern) { return 'Sync' }
    if ($s -match $script:HardwarePattern) { return 'Hardware' }
    return 'None'
}

function Get-StartupAdvice {
    param([string]$Tag)
    switch ($Tag) {
        'Security' { return 'Leave on: security' }
        'Sync' { return 'Turn off; open it to sync your files' }
        'Hardware' { return 'Turn off; on again if something stops' }
        default { return 'Turn off' }
    }
}

function Get-ExePathFromCommand {
    param([string]$Command)
    if (-not $Command) { return $null }
    $c = [Environment]::ExpandEnvironmentVariables($Command.Trim())
    if ($c.StartsWith('"')) {
        $end = $c.IndexOf('"', 1)
        if ($end -gt 1) { return $c.Substring(1, $end - 1) }
    }
    $m = [regex]::Match($c, '^(.+?\.(exe|com|bat|cmd|lnk))(\s|$)', 'IgnoreCase')
    if ($m.Success) { return $m.Groups[1].Value }
    return ($c -split '\s+')[0]
}

function Get-FilePublisher {
    param([string]$Path)
    try {
        if ($Path -and (Test-Path -LiteralPath $Path)) {
            $v = (Get-Item -LiteralPath $Path).VersionInfo
            if ($v.CompanyName) { return [string]$v.CompanyName.Trim() }
        }
    } catch { }
    return ''
}

function Get-ApprovalBytes {
    param([string]$Hive, [string]$Sub, [string]$Name)
    try {
        $k = "{0}:\{1}\{2}" -f $Hive, $script:ApprovedBase, $Sub
        return [byte[]](Get-ItemProperty -LiteralPath $k -Name $Name -ErrorAction Stop).$Name
    } catch { return $null }
}

function Get-RunEntries {
    $out = @()
    $sources = @(
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Hive = 'HKCU'; Sub = 'Run' },
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Hive = 'HKLM'; Sub = 'Run' },
        @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Hive = 'HKLM'; Sub = 'Run32' }
    )
    foreach ($s in $sources) {
        if (-not (Test-Path $s.Path)) { continue }
        $item = Get-Item -LiteralPath $s.Path
        foreach ($n in $item.GetValueNames()) {
            if (-not $n) { continue }
            $cmd = [string]$item.GetValue($n)
            $out += [pscustomobject]@{ Name = $n; Command = $cmd; Approval = (Get-ApprovalBytes $s.Hive $s.Sub $n); Where = "$($s.Hive)\$($s.Sub)" }
        }
    }
    return $out
}

function Get-StartupFolderEntries {
    $out = @()
    $folders = @(
        @{ Path = [Environment]::GetFolderPath('Startup'); Hive = 'HKCU' },
        @{ Path = [Environment]::GetFolderPath('CommonStartup'); Hive = 'HKLM' }
    )
    $shell = $null
    try { $shell = New-Object -ComObject WScript.Shell } catch { }
    foreach ($f in $folders) {
        if (-not $f.Path -or -not (Test-Path -LiteralPath $f.Path)) { continue }
        foreach ($file in @(Get-ChildItem -LiteralPath $f.Path -File -Force | Where-Object { $_.Name -ne 'desktop.ini' })) {
            $target = $file.FullName
            if ($file.Extension -ieq '.lnk' -and $shell) { try { $target = $shell.CreateShortcut($file.FullName).TargetPath } catch { } }
            $out += [pscustomobject]@{ Name = $file.BaseName; Target = $target; Approval = (Get-ApprovalBytes $f.Hive 'StartupFolder' $file.Name); Where = "$($f.Hive)\StartupFolder" }
        }
    }
    return $out
}

function Get-PackagedStartupDefs {
    $out = @()
    foreach ($p in @(Get-AppxPackage -ErrorAction SilentlyContinue)) {
        if (-not $p.InstallLocation) { continue }
        $mf = Join-Path $p.InstallLocation 'AppxManifest.xml'
        if (-not (Test-Path -LiteralPath $mf)) { continue }
        $raw = $null
        try { $raw = [IO.File]::ReadAllText($mf) } catch { continue }
        if ($raw -notmatch 'windows\.startupTask') { continue }
        try { [xml]$x = $raw } catch { continue }
        $pub = ''
        try { $pub = [string]$x.Package.Properties.PublisherDisplayName } catch { }
        $tasks = $x.SelectNodes("//*[local-name()='Extension' and @Category='windows.startupTask']/*[local-name()='StartupTask']")
        foreach ($t in $tasks) {
            $dn = [string]$t.GetAttribute('DisplayName')
            if (-not $dn -or $dn -like 'ms-resource:*') { $dn = $p.Name }
            $out += [pscustomobject]@{
                PackageFamilyName = $p.PackageFamilyName; TaskId = [string]$t.GetAttribute('TaskId'); DisplayName = $dn
                Publisher = $pub; ManifestEnabled = ([string]$t.GetAttribute('Enabled') -eq 'true')
            }
        }
    }
    return $out
}

function Get-PackagedTaskState {
    param([string]$PackageFamilyName, [string]$TaskId)
    $k = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\$PackageFamilyName\$TaskId"
    try { return [int](Get-ItemProperty -LiteralPath $k -Name State -ErrorAction Stop).State } catch { return $null }
}

function Test-ApprovedEnabled {
    param([byte[]]$Approval)
    if ($null -eq $Approval -or $Approval.Length -eq 0) { return $true }
    return (($Approval[0] -band 1) -eq 0)   # 02/06 enabled, 03/07 disabled
}

function Get-TaskManagerStartupItems {
    $items = @()
    foreach ($e in @(Get-RunEntries)) {
        $exe = Get-ExePathFromCommand $e.Command
        $pub = Get-FilePublisher -Path $exe
        $items += [pscustomobject]@{ Key = "Run|$($e.Name)"; Name = $e.Name; Publisher = $pub; Source = 'Run'; Enabled = (Test-ApprovedEnabled $e.Approval); Tag = (Get-StartupTag $e.Name $pub) }
    }
    foreach ($e in @(Get-StartupFolderEntries)) {
        $pub = Get-FilePublisher -Path $e.Target
        $items += [pscustomobject]@{ Key = "Folder|$($e.Name)"; Name = $e.Name; Publisher = $pub; Source = 'Folder'; Enabled = (Test-ApprovedEnabled $e.Approval); Tag = (Get-StartupTag $e.Name $pub) }
    }
    foreach ($d in @(Get-PackagedStartupDefs)) {
        $st = Get-PackagedTaskState -PackageFamilyName $d.PackageFamilyName -TaskId $d.TaskId
        $en = if ($null -eq $st) { [bool]$d.ManifestEnabled } else { ($st -eq 2 -or $st -eq 4) }
        $items += [pscustomobject]@{ Key = "Packaged|$($d.PackageFamilyName)|$($d.TaskId)"; Name = $d.DisplayName; Publisher = $d.Publisher; Source = 'Packaged'; Enabled = [bool]$en; Tag = (Get-StartupTag $d.DisplayName $d.Publisher) }
    }
    return $items
}

function Get-StartupItems { return (Get-TaskManagerStartupItems) }

function Compare-StartupItems {
    param([object[]]$Before, [object[]]$After)
    $out = @()
    $bi = @{}; foreach ($b in $Before) { $bi[$b.Key] = $b }
    foreach ($a in $After) {
        if ($bi.ContainsKey($a.Key)) {
            if ([bool]$bi[$a.Key].Enabled -ne [bool]$a.Enabled) { $out += [pscustomobject]@{ Key = $a.Key; Name = $a.Name; Change = $(if ($a.Enabled) { 'enabled' } else { 'disabled' }) } }
        } else { $out += [pscustomobject]@{ Key = $a.Key; Name = $a.Name; Change = 'added' } }
    }
    $ai = @{}; foreach ($a in $After) { $ai[$a.Key] = $true }
    foreach ($b in $Before) { if (-not $ai.ContainsKey($b.Key)) { $out += [pscustomobject]@{ Key = $b.Key; Name = $b.Name; Change = 'removed' } } }
    return $out
}

function Get-OtherAutostarts {
    # For information only: logon scheduled tasks and automatic services (not shown in Task Manager > Startup).
    $tasks = 0
    try { $tasks = @(Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.State -ne 'Disabled' -and @($_.Triggers | Where-Object { $_.CimClass.CimClassName -eq 'MSFT_TaskLogonTrigger' }).Count -gt 0 }).Count } catch { }
    $svc = @(Get-CimInstance -ClassName Win32_Service -Filter "StartMode='Auto'" -ErrorAction SilentlyContinue).Count
    return [pscustomobject]@{ LogonTasks = $tasks; AutoServices = $svc }
}

function Open-StartupApps {
    # Opens Task Manager on its Startup apps page, in front of the browser.
    try {
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\Taskmgr.exe') -ArgumentList '/0', '/startup'
        [void](Show-AppWindow { $_.ProcessName -eq 'Taskmgr' })
    } catch { }
}
