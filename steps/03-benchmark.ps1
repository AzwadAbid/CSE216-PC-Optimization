# CSE 216 PC Optimization Assignment - Steps 3 and 8 (part d): Geekbench
# What it does: runs the Geekbench 6 CPU benchmark (BEFORE: twice, 1 minute apart; AFTER: once) and saves the
#               public result links (browser.geekbench.com) to data\bench-before.json / bench-after.json.
# What it changes: installs Geekbench 6 the first time (step 9 uninstalls it unless you already had it).
#                  Each run uploads its result to the public Geekbench Browser (no name attached).
param([Parameter(Mandatory)][ValidateSet('Before', 'After')][string]$Stage, [string]$StudentId)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\lib\Step.ps1"
Invoke-InWindowsPowerShell -ScriptPath $PSCommandPath -Arguments (Get-StepArgs $PSBoundParameters)

Initialize-Console
$StudentId = Resolve-StudentId $StudentId
$folder = Get-WorkingFolder $StudentId
$stepNo = if ($Stage -eq 'Before') { 3 } else { 8 }
$key = 'bench' + $Stage
$runs = Get-BenchRunCount $Stage
$next = if ($Stage -eq 'Before') { '.\steps\04-debloat.ps1' } else { '.\steps\08-report.ps1' }

Invoke-Step -Folder $folder -Body {
    $state = Get-AssignmentState $folder
    if ($state['stages'].Contains($key) -and -not $state['stages'][$key]['data']['linkMissing']) {
        Write-HeaderCard -Step $stepNo -StudentId $StudentId
        Write-Stamp -Kind OK -Text 'Geekbench for this stage is already done.'
        Write-NextCommand $next
        return
    }
    Assert-Prerequisite $folder $key
    Write-HeaderCard -Step $stepNo -StudentId $StudentId -ExtraRows @((Format-CardRow 'STATUS' 'Installs Geekbench 6 (removed again in step 9)'))
    $what = if ($runs -gt 1) { 'd. Geekbench, 2 runs with a 1-minute cool-down. Each run' } else { 'd. Geekbench, 1 run. It' }
    Write-Para "$what takes a few minutes and needs the internet. Please leave the PC alone." 'White'
    Write-Host ''
    while ($true) {
        $r = Invoke-BenchStage -Stage $Stage -Folder $folder -OnTick {
            param($what, $i)
            if ($what -eq 'cooldown') { Write-Host "  ....     Cool-down, 1 minute before run $i" -ForegroundColor DarkGray }
            else { Write-Host "  ....     Geekbench run $i of $runs" -ForegroundColor DarkGray }
        }
        foreach ($l in $r.Links) { Write-Stamp -Kind OK -Text ("Run {0}: {1}   single {2}  multi {3}" -f $l.index, $l.url, $l.single, $l.multi) }
        foreach ($e in $r.Errors) { Write-Stamp -Kind NOTE -Text $e }
        if (-not $r.LinkMissing) { break }
        Write-Para 'A Geekbench result link is missing. Close other apps and check the internet connection. RETRY runs the benchmark again. CONTINUE goes on without it (your report will show the link as missing and you lose the marks for it).' 'Yellow'
        Set-PageScreen $(if ($Stage -eq 'Before') { 2 } else { 6 }) 'A Geekbench result is missing' 'read' @('Close other apps and check the internet connection, then try again. This repeats the benchmark.', 'If you continue without it, your report shows the result as missing and you lose the marks for it.')
        $c = Read-TypedAnswer 'Type RETRY or CONTINUE' @('RETRY', 'CONTINUE')
        if ($c -eq 'CONTINUE') { break }
    }
    Write-ProgressRow $stepNo
    if ($Stage -eq 'Before') {
        Write-NextCommand $next 'Measure before is complete.'
    } else {
        Write-NextCommand $next 'Measure after is complete.'
    }
}
