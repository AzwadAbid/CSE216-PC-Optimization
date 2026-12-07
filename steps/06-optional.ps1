# CSE 216 PC Optimization Assignment - Step 6: Optional tweaks
# What it does: shows each optional tweak with what it disables, its risk and how to undo it.
#               You type YES for any you intend to apply, then apply them yourself in Windows.
# What it changes: nothing. The assignment never applies these for you. No extra marks.
param([string]$StudentId)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\lib\Step.ps1"
Invoke-InWindowsPowerShell -ScriptPath $PSCommandPath -Arguments (Get-StepArgs $PSBoundParameters)

Initialize-Console
$StudentId = Resolve-StudentId $StudentId
$folder = Get-WorkingFolder $StudentId
Invoke-Step -Folder $folder -Body {
    if (Test-StageDone $folder 'optional') {
        Write-HeaderCard -Step 6 -StudentId $StudentId
        Write-Stamp -Kind OK -Text 'Step 6 is already done.'
        Write-NextCommand '.\steps\07-predict.ps1'
        return
    }
    Assert-Prerequisite $folder 'optional'
    $laptop = (Get-PcProfile).IsLaptop
    $choices = [ordered]@{}
    $chosen = @()
    $list = @(Get-OptionalTweakList -IsLaptop:$laptop)
    if (Test-PageMode) {
        Set-PageScreen 4 'Optional tweaks' 'choose' @('You can skip all of these. They give no extra marks, and Windows works well without them.', 'If you choose one, you make the change yourself. The next screen shows how.')
        $items = @($list | ForEach-Object { [ordered]@{ id = $_.Id; title = $_.Title; what = $_.Disables; risk = $_.Risk; undo = $_.Undo } })
        $ans = Request-PageAnswer ([ordered]@{ kind = 'tweaks'; items = $items })
        if ($null -ne $ans) {
            $m = ConvertFrom-PageMap -Text $ans -Keys @($list | ForEach-Object { $_.Id })
            foreach ($t in $list) { $choices[$t.Id] = if ($m[$t.Id] -ceq 'YES') { $chosen += $t; 'YES' } else { 'SKIP' } }
            $list = @()
        }
    }
    foreach ($t in $list) {
        Initialize-Console
        Write-HeaderCard -Step 6 -StudentId $StudentId
        Write-WarningBox -Title $t.Title -Disables $t.Disables -Risk $t.Risk -Undo $t.Undo -Default $t.Default
        Write-Para 'The assignment never changes this for you. If you choose YES, you apply it yourself.' 'White'
        Write-Host ''
        Write-Host ('  YES    ' + $t.YesText) -ForegroundColor White
        Write-Host ('  SKIP   ' + $t.SkipText) -ForegroundColor White
        Write-ProgressRow 6
        $a = Read-TypedAnswer 'Type YES or SKIP' @('YES', 'SKIP')
        $choices[$t.Id] = $a
        if ($a -eq 'YES') { $chosen += $t }
    }
    if ($chosen.Count -gt 0) {
        Initialize-Console
        Write-HeaderCard -Step 6 -StudentId $StudentId
        Write-Para 'Apply the tweaks you chose now:' 'White'
        foreach ($t in $chosen) { Write-Host ''; Write-Host ('  ' + $t.Title) -ForegroundColor Yellow; Write-Para $t.How 'White' 4 }
        Set-PageScreen 4 'Make the changes you chose' 'choose' @('Follow the path for each one. Come back here when you are finished.') @((New-PageBlock fields -Rows @($chosen | ForEach-Object { , @($_.Title, $_.How) })))
        Wait-Enter 'When you have applied them, press Enter here.' -Button 'I have made these changes'
    }
    $st = Get-OptionalTweakState
    Write-JsonFile -Path (Join-Path $folder 'data\optional.json') -Object ([ordered]@{ schemaVersion = 1; choices = $choices; stateAfterStep = $st })
    Set-StageComplete $folder 'optional' -Data @{ choices = $choices }
    Write-Stamp -Kind OK -Text ("Recorded. Chosen: {0}" -f $(if ($chosen.Count) { ($chosen | ForEach-Object { $_.Id }) -join ', ' } else { 'none' }))
    Write-ProgressRow 6
    Write-NextCommand '.\steps\07-predict.ps1'
}
