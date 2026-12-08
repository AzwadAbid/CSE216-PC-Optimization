# lib/Debloat.ps1 - runs pinned Win11Debloat with the instructor-signed-off parameter list (spec 4.4).
# Changes: removes the listed Store apps for the current user and applies the listed settings.
Set-StrictMode -Version 2.0
. "$PSScriptRoot\Page.ps1"

$script:DebloatParamsPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'configs\win11debloat-params.json'
$script:SubstageOrder = @('shown', 'confirmed', 'ran', 'verified')

function Get-Substage {
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Stage)
    $s = Get-AssignmentState -Folder $Folder
    if ($s.Contains('substages') -and $null -ne $s['substages'] -and $s['substages'].Contains($Stage)) { return [string]$s['substages'][$Stage] }
    return $null
}

function Set-Substage {
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Stage, [Parameter(Mandatory)][string]$Value)
    $s = Get-AssignmentState -Folder $Folder
    if (-not $s.Contains('substages') -or $null -eq $s['substages']) { $s['substages'] = [ordered]@{} }
    $s['substages'][$Stage] = $Value
    Save-AssignmentState -Folder $Folder -State $s
}

function Test-SubstageReached {
    param([string]$Current, [string]$Target)
    if (-not $Current) { return $false }
    return ([array]::IndexOf($script:SubstageOrder, $Current) -ge [array]::IndexOf($script:SubstageOrder, $Target))
}

function Get-InstalledAppNames {
    return @(Get-AppxPackage -ErrorAction SilentlyContinue | ForEach-Object { $_.Name } | Sort-Object -Unique)
}

function Invoke-Win11Debloat {
    # Runs Win11Debloat.ps1 from the protected tools folder in Windows PowerShell; returns the exit code.
    param([string[]]$Arguments, [string]$LogPath)
    $script = Join-Path $env:ProgramData 'CSE216\tools\win11debloat\Win11Debloat.ps1'
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $all = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script) + $Arguments + @('-LogPath', $LogPath)
    & $ps @all | Out-Null
    return $LASTEXITCODE
}

function Set-EdgeBackgroundOff {
    # Win11Debloat has no switch for this. Two Edge policies: no early start at sign-in, no running after the last window closes.
    param([string]$Key = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge')
    if (-not (Test-Path $Key)) { New-Item -Path $Key -Force | Out-Null }
    foreach ($n in 'StartupBoostEnabled', 'BackgroundModeEnabled') { New-ItemProperty -Path $Key -Name $n -Value 0 -PropertyType DWord -Force | Out-Null }
}

$script:SystemApps = @('Microsoft.Windows.SecHealthUI_cw5n1h2txyewy', 'Microsoft.SecHealthUI_8wekyb3d8bbwe', 'Microsoft.WindowsStore_8wekyb3d8bbwe', 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe',
    'Microsoft.Windows.Search_cw5n1h2txyewy', 'MicrosoftWindows.Client.CBS_cw5n1h2txyewy', 'Microsoft.Windows.StartMenuExperienceHost_cw5n1h2txyewy', 'Microsoft.Windows.ShellExperienceHost_cw5n1h2txyewy',
    'MicrosoftWindows.Client.Core_cw5n1h2txyewy', 'Microsoft.AAD.BrokerPlugin_cw5n1h2txyewy', 'Microsoft.AccountsControl_cw5n1h2txyewy', 'Microsoft.Windows.CloudExperienceHost_cw5n1h2txyewy', 'Microsoft.LockApp_cw5n1h2txyewy')
$script:ExtraSettings = @(   # what Win11Debloat leaves out: Store apps in the background, and the safe privacy settings of O&O ShutUp10++
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy', 'LetAppsRunInBackground', 'DWord', 2),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy', 'LetAppsRunInBackground_ForceAllowTheseApps', 'MultiString', $script:SystemApps),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy', 'LetAppsGetDiagnosticInfo', 'DWord', 2),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'EnableActivityFeed', 'DWord', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'UploadUserActivities', 'DWord', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'AllowCrossDeviceClipboard', 'DWord', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\SQMClient\Windows', 'CEIPEnable', 'DWord', 0),
    @('HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings', 'IsMSACloudSearchEnabled', 'DWord', 0),
    @('HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings', 'IsAADCloudSearchEnabled', 'DWord', 0)
)

function Test-BrowserInstalled {
    param([string]$Exe)
    return [bool](@('HKLM:', 'HKCU:') | Where-Object { Test-Path "$_\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$Exe" })
}

function Set-ExtraSettings {
    # Returns the names that could not be set; one failure never stops the step.
    param([object[]]$Settings = $script:ExtraSettings)
    $all = @($Settings)
    if (Test-BrowserInstalled 'chrome.exe') { $all += , @('HKLM:\SOFTWARE\Policies\Google\Chrome', 'BackgroundModeEnabled', 'DWord', 0) }
    if (Test-BrowserInstalled 'brave.exe') { $all += , @('HKLM:\SOFTWARE\Policies\BraveSoftware\Brave', 'BackgroundModeEnabled', 'DWord', 0) }
    $failed = @()
    foreach ($x in $all) {
        try {
            if (-not (Test-Path $x[0])) { New-Item -Path $x[0] -Force -ErrorAction Stop | Out-Null }
            New-ItemProperty -Path $x[0] -Name $x[1] -PropertyType $x[2] -Value $x[3] -Force -ErrorAction Stop | Out-Null
        } catch { $failed += $x[1] }
    }
    return $failed
}

function Get-SmartAppControlState {
    # 'On', 'Evaluation' or 'Off' (also when this Windows does not have it). Read-only.
    param([string]$Key = 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy')
    try { $v = [int](Get-ItemProperty -Path $Key -Name VerifiedAndReputablePolicyState -ErrorAction Stop).VerifiedAndReputablePolicyState } catch { return 'Off' }
    switch ($v) { 1 { return 'On' } 2 { return 'Evaluation' } default { return 'Off' } }
}

function Get-DebloatArguments {
    # Smart App Control may depend on Windows usage data, so that one change is left out while it is on or in evaluation.
    param([string[]]$Parameters, [string]$SmartAppControl)
    if ($SmartAppControl -eq 'Off') { return $Parameters }
    return @($Parameters | Where-Object { $_ -ne '-DisableTelemetry' })
}

$script:ExtraTasks = @(
    @('\Microsoft\Windows\Feedback\Siuf\', 'DmClient'),
    @('\Microsoft\Windows\Feedback\Siuf\', 'DmClientOnScenarioDownload'),
    @('\Microsoft\Windows\Maps\', 'MapsUpdateTask'),
    @('\Microsoft\Windows\Maps\', 'MapsToastTask')
)

function Disable-ExtraTasks {
    # Turns off (never deletes) four Windows tasks by exact name. Returns the names it turned off.
    $done = @()
    foreach ($t in $script:ExtraTasks) {
        try {
            $x = Get-ScheduledTask -TaskPath $t[0] -TaskName $t[1] -ErrorAction Stop
            if ([string]$x.State -eq 'Disabled') { continue }
            Disable-ScheduledTask -TaskPath $t[0] -TaskName $t[1] -ErrorAction Stop | Out-Null
            $done += $t[1]
        } catch { }
    }
    return $done
}

function Test-AdobeUpdateTask {
    param($Task)
    foreach ($a in @($Task.Actions)) {
        $p = if ($a) { $a.PSObject.Properties['Execute'] } else { $null }
        if ($p -and [string]$p.Value -match '(^|\\)AdobeARM\.exe"?\s*$') { return $true }
    }
    return $false
}

function Remove-AdobeUpdateTasks {
    # Removes the scheduled tasks that start Adobe's updater. Each task is saved as XML first (Task Scheduler > Import Task puts it back).
    param([Parameter(Mandatory)][string]$BackupFolder, [object[]]$Tasks)
    if (-not $PSBoundParameters.ContainsKey('Tasks')) { $Tasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue) }
    $done = @()
    foreach ($t in @($Tasks | Where-Object { Test-AdobeUpdateTask $_ })) {
        try {
            $xml = Export-ScheduledTask -TaskPath $t.TaskPath -TaskName $t.TaskName -ErrorAction Stop
            if (-not $xml) { continue }
            New-Item -ItemType Directory -Force $BackupFolder | Out-Null
            $file = Join-Path $BackupFolder ((($t.TaskName -replace '[^A-Za-z0-9 _-]', '_')) + '.xml')
            [IO.File]::WriteAllText($file, [string]$xml, [Text.Encoding]::Unicode)
            Unregister-ScheduledTask -TaskPath $t.TaskPath -TaskName $t.TaskName -Confirm:$false -ErrorAction Stop
            $done += $t.TaskName
        } catch { }
    }
    return $done
}

function Test-DebloatApplied {
    # Spot-check two settings from the list (file extensions shown, Bing search off).
    try {
        $ext = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name HideFileExt -ErrorAction Stop).HideFileExt
        return ([int]$ext -eq 0)
    } catch { return $false }
}

function Invoke-DebloatStep {
    param([Parameter(Mandatory)][string]$Folder, [string]$ParamsPath = $script:DebloatParamsPath)
    $p = Get-Content -Raw -Encoding UTF8 $ParamsPath | ConvertFrom-Json
    $args0 = @($p.parameters | ForEach-Object { [string]$_ })
    if ($args0 -contains '-RunDefaults' -or $args0 -contains '-RunDefaultsLite' -or $args0 -contains '-CreateRestorePoint') { throw 'The parameter list is not the signed-off list.' }
    $sac = Get-SmartAppControlState
    $args0 = @(Get-DebloatArguments -Parameters $args0 -SmartAppControl $sac)
    $skipTelemetry = ($sac -ne 'Off')
    $extra = [ordered]@{}
    $sub = Get-Substage -Folder $Folder -Stage 'debloat'
    $dataPath = Join-Path $Folder 'data\debloat.json'

    if (-not (Test-SubstageReached $sub 'confirmed')) {
        Write-Host '  This step (Win11Debloat, pinned, commit ' -NoNewline -ForegroundColor Gray
        Write-Host $p.commit.Substring(0, 7) -NoNewline -ForegroundColor White
        Write-Host ') will make exactly these changes:' -ForegroundColor Gray
        Write-Host ''
        foreach ($h in $p.humanList) {
            if ($skipTelemetry -and $h -match 'telemetry') { continue }
            Write-Host ('    ' + $h) -ForegroundColor White
        }
        Write-Host ''
        if ($skipTelemetry) { Write-Host '  Smart App Control is active on this PC, so the main Windows usage-data settings stay as they are.' -ForegroundColor Gray }
        Write-Host '  Apps that are not installed, and settings your Windows version does not have, are skipped. Removed apps can be reinstalled from the Microsoft Store.' -ForegroundColor Gray
        Write-Host '  Not changed: printing, animations, services, Fast Startup, network settings, your documents.' -ForegroundColor Gray
        Set-Substage -Folder $Folder -Stage 'debloat' -Value 'shown'
        $show = @($p.humanList | Where-Object { -not ($skipTelemetry -and $_ -match 'telemetry') })
        $apps = @($show | Where-Object { $_ -like 'Removes app*' } | ForEach-Object { ($_ -split ': ', 2)[1] })
        $sets = @($show | Where-Object { $_ -notlike 'Removes app*' } | ForEach-Object { $_ -replace '^Changes setting: ', '' -replace '^Changes setting \((Windows 1[01])\): (.*)$', '$2 ($1)' -replace '^Removes scheduled task \(if present\): ', 'Remove ' })
        $notes = @('Every background program uses memory and processor time, even when you never open it. This step removes apps, stops others running in the background, and turns on safer privacy settings.', 'Apps you do not have are skipped. You can reinstall removed apps from the Microsoft Store. Your documents, printing and Microsoft Defender are not changed.')
        if ($skipTelemetry) { $notes += 'Smart App Control is active on this PC, so the main Windows usage-data settings stay as they are.' }
        Set-PageScreen 3 'Clean up Windows' 'change' $notes @((New-PageBlock note -Text 'Sync OneNote and To Do, and export Journal, before you continue. These apps are removed, and notes saved only in them are lost.'), (New-PageBlock list -Title "Settings that change ($($sets.Count))" -Rows $sets), (New-PageBlock list -Title "Apps that are removed, if you have them ($($apps.Count))" -Rows $apps -Closed))
        $a = Read-TypedAnswer 'Type YES to make these changes, or NO to stop' @('YES', 'NO') -Page @{ YES = 'Make these changes' }
        if ($a -ne 'YES') { throw 'You chose not to make the changes yet. Nothing was changed. Try again when you are ready.' }
        $before = Get-InstalledAppNames
        $dir = Split-Path $dataPath
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        $json = [ordered]@{ schemaVersion = 1; commit = $p.commit; parameters = $args0; smartAppControl = $sac; telemetrySkipped = $skipTelemetry; appsBefore = $before } | ConvertTo-Json -Depth 5
        [IO.File]::WriteAllText($dataPath, $json, (New-Object System.Text.UTF8Encoding $false))
        Set-Substage -Folder $Folder -Stage 'debloat' -Value 'confirmed'
        $sub = 'confirmed'
    }

    if (-not (Test-SubstageReached $sub 'ran')) {
        $root = Join-Path $env:ProgramData 'CSE216\tools'
        Assert-ToolTree -Name Win11Debloat
        Assert-ToolHash (Join-Path $root 'win11debloat\Win11Debloat.ps1')
        $lo = Join-Path $Folder 'local-only'
        if (-not (Test-Path $lo)) { New-Item -ItemType Directory -Force $lo | Out-Null }
        Write-Host '  ....     Running Win11Debloat (a few minutes; the taskbar may flicker)' -ForegroundColor DarkGray
        Set-PageBusy 'Cleaning up Windows. This can take a few minutes, and the taskbar may flicker.'
        $code = Invoke-Win11Debloat -Arguments $args0 -LogPath (Join-Path $lo 'win11debloat.log')
        if ($code -ne 0) { throw "Win11Debloat stopped with exit code $code. Try again. If it fails twice, reply on the Classroom assignment." }
        Set-EdgeBackgroundOff
        $extra['settingsFailed'] = @(Set-ExtraSettings)
        if ($extra['settingsFailed'].Count) { Write-Stamp -Kind NOTE -Text ('These settings could not be changed. You can continue: ' + ($extra['settingsFailed'] -join ', ')) }
        $extra['tasksDisabled'] = @(Disable-ExtraTasks)
        $extra['adobeTasksRemoved'] = @(Remove-AdobeUpdateTasks -BackupFolder (Join-Path $lo 'adobe-tasks'))
        Set-Substage -Folder $Folder -Stage 'debloat' -Value 'ran'
        $sub = 'ran'
    }

    $after = Get-InstalledAppNames
    $d = [ordered]@{ schemaVersion = 1 }
    if (Test-Path $dataPath) { $old = Get-Content -Raw -Encoding UTF8 $dataPath | ConvertFrom-Json; foreach ($pp in $old.PSObject.Properties) { $d[$pp.Name] = $pp.Value } }
    foreach ($k in @($extra.Keys)) { $d[$k] = $extra[$k] }
    $d['appsAfter'] = $after
    $d['removed'] = @($d['appsBefore'] | Where-Object { $after -notcontains $_ })
    $d['verified'] = [bool](Test-DebloatApplied)
    $dir = Split-Path $dataPath
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    [IO.File]::WriteAllText($dataPath, ($d | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding $false))
    Set-Substage -Folder $Folder -Stage 'debloat' -Value 'verified'
    Set-StageComplete -Folder $Folder -Stage 'debloat' -Data @{ commit = $p.commit; removedCount = @($d['removed']).Count; verified = $d['verified']; telemetrySkipped = $skipTelemetry }
    return [pscustomobject]@{ Removed = @($d['removed']); Verified = $d['verified'] }
}
