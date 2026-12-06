# lib/Restore.ps1 - System Restore point for the assignment (spec 4.4).
# Changes: turns on System Protection for the system drive, may enlarge restore-point storage,
#          temporarily sets the restore-point throttle to 0 (cleanup puts it back), creates one restore point.
Set-StrictMode -Version 2.0

$script:RestorePointName = 'CSE216-Before-Tweaks'
$script:ThrottleKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
$script:ThrottleName = 'SystemRestorePointCreationFrequency'

function Get-ShadowStorageInfo {
    $vol = Get-CimInstance -ClassName Win32_Volume -Filter ("DriveLetter='{0}'" -f $env:SystemDrive)
    $max = 0
    foreach ($s in @(Get-CimInstance -ClassName Win32_ShadowStorage -ErrorAction SilentlyContinue)) {
        if ($s.Volume -and $s.Volume.DeviceID -eq $vol.DeviceID) { $max = [double]$s.MaxSpace }
    }
    return [pscustomobject]@{ MaxSpace = $max; VolumeSize = [double]$vol.Capacity }
}

function Invoke-ShadowResize {
    # Exit code only; the text output is localized and never parsed.
    $d = $env:SystemDrive
    $p = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\vssadmin.exe') -ArgumentList @('resize', 'shadowstorage', "/for=$d", "/on=$d", '/maxsize=5%') -Wait -PassThru -WindowStyle Hidden
    return $p.ExitCode
}

function Get-ThrottleValue {
    try { return (Get-ItemProperty -Path $script:ThrottleKey -Name $script:ThrottleName -ErrorAction Stop).$($script:ThrottleName) } catch { return $null }
}

function Set-ThrottleValue {
    param($Value)
    if (-not (Test-Path $script:ThrottleKey)) { New-Item -Path $script:ThrottleKey -Force | Out-Null }
    if ($null -eq $Value) { Remove-ItemProperty -Path $script:ThrottleKey -Name $script:ThrottleName -ErrorAction SilentlyContinue }
    else { New-ItemProperty -Path $script:ThrottleKey -Name $script:ThrottleName -Value ([int]$Value) -PropertyType DWord -Force | Out-Null }
}

function ConvertTo-UtcTime {
    param($Value)
    if ($Value -is [DateTime]) { return $Value.ToUniversalTime() }
    return ([Management.ManagementDateTimeConverter]::ToDateTime([string]$Value)).ToUniversalTime()
}

function New-AssignmentRestorePoint {
    param([Parameter(Mandatory, Position = 0)][DateTime]$RunStartUtc)
    $res = [ordered]@{ Ok = $false; Name = $script:RestorePointName; CreatedUtc = $null; Error = $null; ThrottleOverridden = $false; ThrottlePrevious = $null; Stage = 'enable' }
    try {
        Enable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction Stop
        $res.Stage = 'storage'
        $info = Get-ShadowStorageInfo
        if ($info.VolumeSize -gt 0 -and $info.MaxSpace -lt (0.05 * $info.VolumeSize)) {
            $code = Invoke-ShadowResize
            if ($code -ne 0) { $res.StorageNote = "vssadmin exit code $code" }
        }
        $res.Stage = 'throttle'
        $res.ThrottlePrevious = Get-ThrottleValue
        Set-ThrottleValue 0
        $res.ThrottleOverridden = $true
        $res.Stage = 'create'
        Checkpoint-Computer -Description $script:RestorePointName -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningAction SilentlyContinue
        $res.Stage = 'verify'
        $runStart = $RunStartUtc.ToUniversalTime()
        $hit = @(Get-ComputerRestorePoint -ErrorAction Stop | Where-Object {
                $_.Description -eq $script:RestorePointName -and (ConvertTo-UtcTime $_.CreationTime) -gt $runStart.AddSeconds(-5)
            } | Sort-Object { ConvertTo-UtcTime $_.CreationTime } -Descending)
        if ($hit.Count -eq 0) { throw 'Windows reported no error, but the new restore point is not in the list.' }
        $res.CreatedUtc = (ConvertTo-UtcTime $hit[0].CreationTime).ToString('yyyy-MM-ddTHH:mm:ssZ')
        $res.Ok = $true
    } catch {
        $res.Error = "[$($res.Stage)] " + $_.Exception.Message
    }
    return [pscustomobject]$res
}

function Test-AcknowledgementText {
    param([AllowEmptyString()][string]$Text)
    $words = @(($Text -split '\s+') | Where-Object { $_ -match '\w' })
    return ($words.Count -ge 15)
}

function Complete-RestorePointStage {
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)]$Result, [string]$Acknowledgement)
    $exception = -not $Result.Ok
    if ($exception) {
        if (-not (Test-AcknowledgementText $Acknowledgement)) { throw 'An acknowledgement of at least 15 words is required.' }
        $txt = @(
            'CSE 216 PC Optimization Assignment - restore point exception'
            ('Time (UTC): ' + [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'))
            ('Error: ' + [string]$Result.Error)
            ''
            'Student acknowledgement (typed by the student):'
            $Acknowledgement
            ''
            'Mark 1a for this submission is decided by the instructor.'
        ) -join [Environment]::NewLine
        Write-Utf8File -Path (Join-Path $Folder 'restore-point-exception.txt') -Text $txt
    }
    Set-StageComplete -Folder $Folder -Stage 'restorePoint' -Data @{
        ok                 = [bool]$Result.Ok
        exception          = [bool]$exception
        name               = $Result.Name
        createdUtc         = $Result.CreatedUtc
        error              = $Result.Error
        throttleOverridden = [bool]$Result.ThrottleOverridden
        throttlePrevious   = $Result.ThrottlePrevious
    }
}
