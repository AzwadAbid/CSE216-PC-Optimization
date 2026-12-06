# lib/Orchestrator.ps1 - runs the next unfinished step (Path A: one command for the whole assignment).
# Changes nothing by itself; each step it starts says what it changes.
Set-StrictMode -Version 2.0

function Get-NextStageName {
    param([Parameter(Mandatory)][string]$Folder)
    foreach ($k in $script:StageOrder) { if (-not (Test-StageDone $Folder $k)) { return $k } }
    return $null
}

function Get-NextStageCommand {
    # -> @{ Stage; Script = 'steps\NN-name.ps1'; Arguments = @{ Name = value } } or $null when everything is done.
    # Arguments is a hashtable: only hashtable splatting passes named parameters to a script.
    param([Parameter(Mandatory)][string]$Folder)
    $k = Get-NextStageName -Folder $Folder
    if (-not $k) { return $null }
    $parts = @($script:StageCommand[$k] -split '\s+' | Where-Object { $_ })
    $named = @{}
    for ($i = 1; $i -lt $parts.Count; $i += 2) { $named[$parts[$i].TrimStart('-')] = $parts[$i + 1] }
    return [pscustomobject]@{ Stage = $k; Script = ($parts[0] -replace '^\.\\', ''); Arguments = $named }
}

function Invoke-Assignment {
    # Runs steps in order until one stops, needs a restart, or the report is done. Returns the exit code.
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$StudentId, [Parameter(Mandatory)][scriptblock]$Runner)
    while ($true) {
        $c = Get-NextStageCommand -Folder $Folder
        if (-not $c) { return 0 }
        $pre = Get-PrereqError -Folder $Folder -Stage $c.Stage
        if ($pre -and $pre.Reason -eq 'RestartNeeded') { return 0 }
        $named = $c.Arguments.Clone(); $named['StudentId'] = $StudentId
        $code = & $Runner $c.Script $named
        if ($code -ne 0) { return $code }
        if (-not (Test-StageDone $Folder $c.Stage)) { return 0 }
        if ($c.Stage -eq 'report' -or $c.Stage -eq 'cleanup') { return 0 }
    }
}
