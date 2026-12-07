# lib/Checks.ps1 - eligibility and safety checks. Read-only.
Set-StrictMode -Version 2.0

function Get-LanguageMode { return $ExecutionContext.SessionState.LanguageMode.ToString() }

function Test-IsAdmin {
    $p = New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-UserMatch {
    # Elevated user (this process) vs the user who owns the desktop (explorer.exe).
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $sid = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $ex = @(Get-CimInstance -ClassName Win32_Process -Filter "Name='explorer.exe'" -ErrorAction SilentlyContinue)
    $pick = @($ex | Where-Object { $_.SessionId -eq $sid })
    if ($pick.Count -eq 0) { $pick = $ex }
    $owner = $null
    foreach ($p in $pick) {
        $o = Invoke-CimMethod -InputObject $p -MethodName GetOwner -ErrorAction SilentlyContinue
        if ($o -and $o.User) { $owner = "$($o.Domain)\$($o.User)"; break }
    }
    return [pscustomobject]@{ Elevated = $me; LoggedOn = $owner }
}

function Test-SMode {
    try {
        $v = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' -Name SkuPolicyRequired -ErrorAction Stop).SkuPolicyRequired
        return ([int]$v -eq 1)
    } catch { return $false }
}

function Get-ManagementState {
    # Domain | EntraJoined | Mdm | Workplace | None
    try { if ((Get-CimInstance -ClassName Win32_ComputerSystem).PartOfDomain) { return 'Domain' } } catch { }
    if (Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo\*') { return 'EntraJoined' }
    foreach ($k in @(Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction SilentlyContinue)) {
        $p = Get-ItemProperty -Path $k.PSPath -ErrorAction SilentlyContinue
        if ($p -and ($p.PSObject.Properties.Name -contains 'ProviderID') -and $p.ProviderID -eq 'MS DM Server' -and
            ($p.PSObject.Properties.Name -contains 'EnrollmentState') -and [int]$p.EnrollmentState -eq 1) { return 'Mdm' }
    }
    if (Test-Path 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\WorkplaceJoin\JoinInfo\*') { return 'Workplace' }
    return 'None'
}

function Get-PowerState {
    # AC | Battery | NoBattery
    $bat = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue)
    if ($bat.Count -eq 0) { return 'NoBattery' }
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        $line = [System.Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus.ToString()
        if ($line -eq 'Online') { return 'AC' }
        if ($line -eq 'Offline') { return 'Battery' }
    } catch { }
    if (@($bat | Where-Object { $_.BatteryStatus -in 2, 3, 6, 7, 8, 9 }).Count -gt 0) { return 'AC' }
    return 'Battery'
}

function Get-BatteryPercent {
    $b = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue)
    if ($b.Count -eq 0) { return $null }
    return [int]$b[0].EstimatedChargeRemaining
}

function Test-PendingReboot {
    # Only these two keys; PendingFileRenameOperations gives false positives.
    if (Test-Path -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { return $true }
    if (Test-Path -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { return $true }
    return $false
}

function Get-FreeSpaceGB {
    $d = Get-CimInstance -ClassName Win32_LogicalDisk -Filter ("DeviceID='{0}'" -f $env:SystemDrive)
    return [math]::Round($d.FreeSpace / 1GB, 1)
}

function New-CheckItem { param($Name, $Result, $Detail, $Fix) [pscustomobject]@{ Name = $Name; Result = $Result; Detail = $Detail; Fix = $Fix } }

function Get-EligibilityReport {
    $r = @()
    $lm = Get-LanguageMode
    $r += if ($lm -eq 'FullLanguage') { New-CheckItem 'PowerShell mode' 'OK' 'Full language mode' '' }
    else { New-CheckItem 'PowerShell mode' 'STOP' "PowerShell is in $lm (often Smart App Control or a company policy)." 'This PC cannot run the assignment scripts. Use a different personal Windows PC.' }

    $r += if (Test-IsAdmin) { New-CheckItem 'Running as administrator' 'OK' '' '' }
    else { New-CheckItem 'Running as administrator' 'STOP' 'This window is not running as administrator.' 'Close this window, double-click START-HERE and choose Yes.' }

    $u = Get-UserMatch
    $r += if ($u.LoggedOn -and $u.Elevated -ieq $u.LoggedOn) { New-CheckItem 'Same user' 'OK' $u.LoggedOn '' }
    elseif (-not $u.LoggedOn) { New-CheckItem 'Same user' 'NOTE' 'Could not find the signed-in desktop user.' '' }
    else { New-CheckItem 'Same user' 'STOP' "Admin window user ($($u.Elevated)) is not the signed-in user ($($u.LoggedOn))." 'Sign in to Windows with your own account and make that account an administrator, then double-click START-HERE again.' }

    $r += if (Test-SMode) { New-CheckItem 'Not in S mode' 'STOP' 'Windows is in S mode.' 'Switch out of S mode (Settings > System > Activation), or use another PC.' }
    else { New-CheckItem 'Not in S mode' 'OK' '' '' }

    $m = Get-ManagementState
    $r += switch ($m) {
        'None' { New-CheckItem 'Personal PC' 'OK' 'Not managed by an organization' '' }
        'Workplace' { New-CheckItem 'Personal PC' 'NOTE' 'A work or school account is added to this PC. That is fine.' '' }
        default { New-CheckItem 'Personal PC' 'STOP' "This PC is managed by an organization ($m)." 'Use your own personal PC, not a work, lab or school-managed one.' }
    }

    $pw = Get-PowerState
    $r += switch ($pw) {
        'Battery' { New-CheckItem 'Plugged in' 'STOP' 'The laptop is on battery.' 'Plug in the charger, then double-click START-HERE again.' }
        'NoBattery' { New-CheckItem 'Plugged in' 'OK' 'Desktop PC (no battery)' '' }
        default { $pc = Get-BatteryPercent; New-CheckItem 'Plugged in' 'OK' $(if ($null -ne $pc) { "battery $pc%" } else { '' }) '' }
    }

    $r += if (Test-PendingReboot) { New-CheckItem 'No restart waiting' 'STOP' 'Windows is waiting to restart after an update.' 'Restart the PC, log in, then double-click START-HERE again.' }
    else { New-CheckItem 'No restart waiting' 'OK' '' '' }

    $gb = Get-FreeSpaceGB
    $r += if ($gb -lt 5) { New-CheckItem 'Free disk space' 'STOP' "Only $gb GB free on $($env:SystemDrive)" "Free at least 5 GB on $($env:SystemDrive), then double-click START-HERE again." }
    else { New-CheckItem 'Free disk space' 'OK' "$gb GB free" '' }
    return $r
}

function Get-BitLockerState {
    # Off | On | WaitingForActivation | Unknown
    try {
        $v = @(Get-CimInstance -Namespace 'root\CIMV2\Security\MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -ErrorAction Stop |
                Where-Object { $_.DriveLetter -eq $env:SystemDrive })
    } catch { return 'Unknown' }
    if ($v.Count -eq 0) { return 'Off' }
    $x = $v[0]
    if ([int]$x.ProtectionStatus -eq 1) { return 'On' }
    if ([int]$x.ConversionStatus -eq 0) { return 'Off' }
    return 'WaitingForActivation'
}

function Get-PcProfile {
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $model = "$($cs.Manufacturer) $($cs.Model)"
    $isVm = [bool]($model -match 'Virtual|VMware|VirtualBox|QEMU|KVM|Parallels|Xen|UTM')
    $chassis = @()
    try { $chassis = @((Get-CimInstance -ClassName Win32_SystemEnclosure).ChassisTypes) } catch { }
    $hasBat = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue).Count -gt 0
    $isLaptop = $hasBat -or (@($chassis | Where-Object { $_ -in 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 }).Count -gt 0)
    $ubr = $null
    try { $ubr = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name UBR -ErrorAction Stop).UBR } catch { }
    $arch = switch ([int](Get-CimInstance -ClassName Win32_Processor | Select-Object -First 1).Architecture) { 9 { 'x64' } 12 { 'ARM64' } 0 { 'x86' } default { 'other' } }
    return [pscustomobject]@{
        IsVM = $isVm; IsLaptop = [bool]$isLaptop; RamGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1); Arch = $arch
        OsName = [string]$os.Caption; OsBuild = [int]$os.BuildNumber; OsUbr = $ubr; Model = $model.Trim()
    }
}

function Get-PcLabel {
    param($PcProfile)
    $kind = if ($PcProfile.IsVM) { 'Virtual machine' } elseif ($PcProfile.IsLaptop) { 'Laptop' } else { 'Desktop' }
    $win = if ($PcProfile.OsBuild -ge 22000) { 'Windows 11' } else { 'Windows 10' }
    return "$kind $([char]0x00B7) $win"
}
