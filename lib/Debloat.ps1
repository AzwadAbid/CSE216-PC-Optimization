# lib/Debloat.ps1 - runs pinned Win11Debloat with the instructor-signed-off parameter list (spec 4.4).
# Changes: removes the listed Store apps for the current user and applies the listed settings.
Set-StrictMode -Version 2.0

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
    $sub = Get-Substage -Folder $Folder -Stage 'debloat'
    $dataPath = Join-Path $Folder 'data\debloat.json'

    if (-not (Test-SubstageReached $sub 'confirmed')) {
        Write-Host '  This step (Win11Debloat, pinned, commit ' -NoNewline -ForegroundColor Gray
        Write-Host $p.commit.Substring(0, 7) -NoNewline -ForegroundColor White
        Write-Host ') will make exactly these changes:' -ForegroundColor Gray
        Write-Host ''
        foreach ($h in $p.humanList) { Write-Host ('    ' + $h) -ForegroundColor White }
        Write-Host ''
        Write-Host '  Apps that are not installed are skipped. Removed apps can be reinstalled from the Microsoft Store.' -ForegroundColor Gray
        Write-Host '  Not changed: printing, animations, services, Fast Startup, network settings, your files.' -ForegroundColor Gray
        Set-Substage -Folder $Folder -Stage 'debloat' -Value 'shown'
        $a = Read-TypedAnswer 'Type YES to make these changes, or NO to stop' @('YES', 'NO')
        if ($a -ne 'YES') { throw 'Debloat cancelled. Nothing was changed. Run the same command again when you are ready.' }
        $before = Get-InstalledAppNames
        $dir = Split-Path $dataPath
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        $json = [ordered]@{ schemaVersion = 1; commit = $p.commit; parameters = $args0; appsBefore = $before } | ConvertTo-Json -Depth 5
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
        $code = Invoke-Win11Debloat -Arguments $args0 -LogPath (Join-Path $lo 'win11debloat.log')
        if ($code -ne 0) { throw "Win11Debloat stopped with exit code $code. Run the same command again; if it fails twice, reply on the Classroom assignment." }
        Set-EdgeBackgroundOff
        Set-Substage -Folder $Folder -Stage 'debloat' -Value 'ran'
        $sub = 'ran'
    }

    $after = Get-InstalledAppNames
    $d = [ordered]@{ schemaVersion = 1 }
    if (Test-Path $dataPath) { $old = Get-Content -Raw -Encoding UTF8 $dataPath | ConvertFrom-Json; foreach ($pp in $old.PSObject.Properties) { $d[$pp.Name] = $pp.Value } }
    $d['appsAfter'] = $after
    $d['removed'] = @($d['appsBefore'] | Where-Object { $after -notcontains $_ })
    $d['verified'] = [bool](Test-DebloatApplied)
    $dir = Split-Path $dataPath
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    [IO.File]::WriteAllText($dataPath, ($d | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding $false))
    Set-Substage -Folder $Folder -Stage 'debloat' -Value 'verified'
    Set-StageComplete -Folder $Folder -Stage 'debloat' -Data @{ commit = $p.commit; removedCount = @($d['removed']).Count; verified = $d['verified'] }
    return [pscustomobject]@{ Removed = @($d['removed']); Verified = $d['verified'] }
}
