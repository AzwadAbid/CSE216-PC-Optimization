# CSE 216 PC Optimization Assignment - run the whole assignment with one command
# What it does: runs the next unfinished step (00 to 09) and keeps going until a step needs a restart.
#               After each restart, run this same command again; it continues where you left off.
# What it changes: only what each step says it changes. The steps are the same as running them one by one.
param([string]$StudentId)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lib\Step.ps1"
. "$PSScriptRoot\lib\Orchestrator.ps1"
Invoke-InWindowsPowerShell -ScriptPath $PSCommandPath -Arguments (Get-StepArgs $PSBoundParameters)

Initialize-Console
$StudentId = Resolve-StudentId $StudentId
$folder = Get-WorkingFolder $StudentId
if (-not (Test-Path $folder)) { New-Item -ItemType Directory -Force $folder | Out-Null }
$root = $PSScriptRoot
$runner = {
    param($script, $arguments)
    $global:LASTEXITCODE = 0
    & (Join-Path $root $script) @arguments
    return [int]$global:LASTEXITCODE
}
$code = Invoke-Assignment -Folder $folder -StudentId $StudentId -Runner $runner
if ($code -eq 0 -and -not (Get-NextStageName -Folder $folder)) { Write-Stamp -Kind COMPLETE -Text 'Every step is done.' }
exit $code
