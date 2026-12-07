# lib/State.ps1 - assignment state (state.json), step order and prerequisites.
# Read-only on the PC except for files inside the working folder.
Set-StrictMode -Version 2.0

$script:StageOrder = @(
    'check', 'restorePoint', 'measureBefore', 'benchBefore', 'debloat', 'startup',
    'optional', 'predict', 'afterReboot1', 'measureAfter', 'benchAfter', 'report', 'cleanup'
)
$script:StageCommand = @{
    check         = '.\steps\00-check.ps1'
    restorePoint  = '.\steps\01-restore-point.ps1'
    measureBefore = '.\steps\02-measure.ps1 -Stage Before'
    benchBefore   = '.\steps\03-benchmark.ps1 -Stage Before'
    debloat       = '.\steps\04-debloat.ps1'
    startup       = '.\steps\05-startup.ps1'
    optional      = '.\steps\06-optional.ps1'
    predict       = '.\steps\07-predict.ps1'
    afterReboot1  = '.\steps\02-measure.ps1 -Stage After'
    measureAfter  = '.\steps\02-measure.ps1 -Stage After'
    benchAfter    = '.\steps\03-benchmark.ps1 -Stage After'
    report        = '.\steps\08-report.ps1'
    cleanup       = '.\steps\09-cleanup.ps1'
}
# stage -> earlier stage that must be on an OLDER boot (a restart in between)
$script:RestartAfter = @{ measureBefore = 'restorePoint'; afterReboot1 = 'predict'; measureAfter = 'afterReboot1' }

function Test-StudentId {
    param([AllowNull()][AllowEmptyString()][string]$Value)
    if ($null -eq $Value) { return $false }
    return [bool]($Value -cmatch '\A[0-9]{7}\z')
}

function Get-WorkingFolder {
    param([Parameter(Mandatory)][string]$StudentId)
    if (-not (Test-StudentId $StudentId)) { throw "Student ID must be exactly 7 digits." }
    return (Join-Path $env:USERPROFILE ("CSE216\{0}_CSE216" -f $StudentId))
}

function Get-UptimeSeconds {
    # GetTickCount: milliseconds since this boot; does not follow the wall clock.
    $t = [double][Environment]::TickCount
    if ($t -lt 0) { $t += 4294967296 }
    return [math]::Round($t / 1000, 1)
}

function Get-BootInfo {
    $seq = $null
    try {
        $seq = [long](Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters' -Name BootId -ErrorAction Stop).BootId
    } catch { $seq = $null }
    $last = (Get-CimInstance -ClassName Win32_OperatingSystem).LastBootUpTime.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    $id = if ($null -ne $seq) { "seq:$seq" } else { "boot:$last" }
    return [pscustomobject]@{ bootId = $id; bootSeq = $seq; lastBootUtc = $last; uptimeSeconds = (Get-UptimeSeconds) }
}

function Get-BootId { return (Get-BootInfo).bootId }

function ConvertTo-PlainHashtable {
    param($InputObject)
    if ($null -eq $InputObject) { return $null }
    # Text and numbers from a list arrive wrapped and would count as [pscustomobject], which saved {"Length": 7} instead of the text.
    if ($InputObject -is [string] -or $InputObject -is [ValueType]) { return $InputObject.PSObject.BaseObject }
    if ($InputObject -is [System.Collections.IDictionary]) {
        $h = [ordered]@{}
        foreach ($k in $InputObject.Keys) { $h[$k] = ConvertTo-PlainHashtable $InputObject[$k] }
        return $h
    }
    if ($InputObject -is [pscustomobject]) {
        $h = [ordered]@{}
        foreach ($p in $InputObject.PSObject.Properties) { $h[$p.Name] = ConvertTo-PlainHashtable $p.Value }
        return $h
    }
    if ($InputObject -is [array]) { return , @($InputObject | ForEach-Object { ConvertTo-PlainHashtable $_ }) }
    return $InputObject
}

function Get-ReleaseTag {
    $rel = Join-Path (Split-Path $PSScriptRoot -Parent) 'release.json'
    if (Test-Path $rel) {
        try { return [string]((Get-Content -Raw -Encoding UTF8 $rel | ConvertFrom-Json).tag) } catch { }
    }
    return 'dev'
}

function Write-Utf8File {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    [IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding $false))
}

function Save-AssignmentState {
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)]$State)
    if (-not (Test-Path $Folder)) { New-Item -ItemType Directory -Force $Folder | Out-Null }
    $path = Join-Path $Folder 'state.json'
    $tmp = "$path.tmp"
    Write-Utf8File -Path $tmp -Text ($State | ConvertTo-Json -Depth 10)
    Move-Item -LiteralPath $tmp -Destination $path -Force
}

function Get-AssignmentState {
    param([Parameter(Mandatory)][string]$Folder)
    $path = Join-Path $Folder 'state.json'
    if (Test-Path $path) {
        $s = ConvertTo-PlainHashtable (Get-Content -Raw -Encoding UTF8 $path | ConvertFrom-Json)
        if ($null -eq $s['stages']) { $s['stages'] = [ordered]@{} }
        return $s
    }
    $leaf = Split-Path $Folder -Leaf
    $id = if ($leaf -match '^([0-9]{7})_CSE216$') { $Matches[1] } else { $null }
    $s = [ordered]@{ schemaVersion = 1; studentId = $id; release = (Get-ReleaseTag); stages = [ordered]@{} }
    Save-AssignmentState -Folder $Folder -State $s
    return $s
}

function Set-StageComplete {
    param(
        [Parameter(Mandatory, Position = 0)][string]$Folder,
        [Parameter(Mandatory, Position = 1)][string]$Stage,
        [Parameter(Position = 2)][hashtable]$Data
    )
    if ($script:StageOrder -notcontains $Stage) { throw "Unknown stage '$Stage'." }
    $s = Get-AssignmentState -Folder $Folder
    $b = Get-BootInfo
    $s['stages'][$Stage] = [ordered]@{
        utc           = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
        uptimeSeconds = $b.uptimeSeconds
        bootId        = $b.bootId
        bootSeq       = $b.bootSeq
        lastBootUtc   = $b.lastBootUtc
        data          = $(if ($Data) { $Data } else { @{} })
    }
    Save-AssignmentState -Folder $Folder -State $s
}

function Test-StageDone {
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Stage)
    $s = Get-AssignmentState -Folder $Folder
    return [bool]($s['stages'].Contains($Stage))
}

function Test-BootNewer {
    # True when the current boot is a later boot than the one recorded in $Rec.
    param([Parameter(Mandatory)]$Rec, [Parameter(Mandatory)]$Now)
    if ($null -ne $Rec['bootSeq'] -and $null -ne $Now.bootSeq) { return ([long]$Now.bootSeq -gt [long]$Rec['bootSeq']) }
    if ($Rec['bootId'] -eq $Now.bootId) { return $false }
    return ([DateTime]$Now.lastBootUtc -gt [DateTime]$Rec['lastBootUtc'])
}

function Get-PrereqError {
    param([Parameter(Mandatory, Position = 0)][string]$Folder, [Parameter(Mandatory, Position = 1)][string]$Stage)
    $idx = [array]::IndexOf($script:StageOrder, $Stage)
    if ($idx -lt 0) { throw "Unknown stage '$Stage'." }
    $s = Get-AssignmentState -Folder $Folder
    for ($i = 0; $i -lt $idx; $i++) {
        $k = $script:StageOrder[$i]
        if (-not $s['stages'].Contains($k)) {
            return [pscustomobject]@{ Stage = $Stage; Missing = $k; Reason = 'StepNotDone'; NextCommand = $script:StageCommand[$k] }
        }
    }
    if ($script:RestartAfter.ContainsKey($Stage)) {
        $prev = $s['stages'][$script:RestartAfter[$Stage]]
        if (-not (Test-BootNewer -Rec $prev -Now (Get-BootInfo))) {
            return [pscustomobject]@{ Stage = $Stage; Missing = 'restart'; Reason = 'RestartNeeded'; NextCommand = $script:StageCommand[$Stage] }
        }
    }
    return $null
}

function Assert-Prerequisite {
    param([Parameter(Mandatory, Position = 0)][string]$Folder, [Parameter(Mandatory, Position = 1)][string]$Stage)
    $e = Get-PrereqError -Folder $Folder -Stage $Stage
    if ($null -eq $e) { return }
    $msg = if ($e.Reason -eq 'RestartNeeded') {
        "Restart the PC first. After logging in, double-click START-HERE.cmd again, or in admin PowerShell run: $($e.NextCommand)"
    } else {
        "An earlier step is not finished. Run this next: $($e.NextCommand)"
    }
    $ex = New-Object System.InvalidOperationException $msg
    $ex | Add-Member -NotePropertyName NextCommand -NotePropertyValue $e.NextCommand
    $ex | Add-Member -NotePropertyName Reason -NotePropertyValue $e.Reason
    $rec = New-Object System.Management.Automation.ErrorRecord $ex, 'PrereqMissing', 'InvalidOperation', $Stage
    throw $rec
}

function Test-StageOrder {
    # Completed stages must be in order: later boot, or same boot with larger uptime.
    param([Parameter(Mandatory)][string]$Folder)
    $s = Get-AssignmentState -Folder $Folder
    $prev = $null
    foreach ($k in $script:StageOrder) {
        if (-not $s['stages'].Contains($k)) { continue }
        $cur = $s['stages'][$k]
        if ($null -ne $prev) {
            $sameBoot = ($cur['bootId'] -eq $prev['bootId'])
            if ($sameBoot -and ([double]$cur['uptimeSeconds'] -lt [double]$prev['uptimeSeconds'])) { return $false }
            if (-not $sameBoot -and $null -ne $cur['bootSeq'] -and $null -ne $prev['bootSeq'] -and [long]$cur['bootSeq'] -lt [long]$prev['bootSeq']) { return $false }
        }
        $prev = $cur
    }
    return $true
}

function Invoke-InWindowsPowerShell {
    # If running in PowerShell 7 (Core), re-run this script in Windows PowerShell 5.1 and exit.
    param([Parameter(Mandatory)][string]$ScriptPath, [string[]]$Arguments = @())
    if ($PSVersionTable.PSEdition -ne 'Core') { return }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    & $ps -NoProfile -ExecutionPolicy Bypass -File $ScriptPath @Arguments
    exit $LASTEXITCODE
}
