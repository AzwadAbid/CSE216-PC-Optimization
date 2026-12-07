# lib/StartOver.ps1 - start the assignment again from step 1.
# Changes: moves the working folder to %USERPROFILE%\CSE216\old-attempts (nothing is deleted) and forgets the saved student ID.
#          Windows itself is not changed. The new attempt keeps the first restore point, because only that one is from before the clean-up.
Set-StrictMode -Version 2.0

function Get-PreviousFile { return (Join-Path $env:USERPROFILE 'CSE216\previous.json') }

function Get-PreviousAttempt {
    # What a new attempt must remember from the one before it, or $null.
    $f = Get-PreviousFile
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    try { return (ConvertTo-PlainHashtable (Get-Content -Raw -Encoding UTF8 -LiteralPath $f | ConvertFrom-Json)) } catch { return $null }
}

function Remove-PreviousAttempt { $f = Get-PreviousFile; if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force } }

function Test-CleanedUp {
    param($State)
    $sub = if ($State.Contains('substages') -and $State['substages'] -and $State['substages'].Contains('debloat')) { [string]$State['substages']['debloat'] } else { '' }
    $st = $State['stages']
    $before = $st.Contains('check') -and $st['check']['data'].Contains('cleanedBefore') -and $st['check']['data']['cleanedBefore']
    return [bool]($before -or $st.Contains('debloat') -or $sub -in 'confirmed', 'ran', 'verified')
}

function Get-StartOverInfo {
    # Can: there is progress to start over from. Cleaned: the clean-up has already changed Windows.
    $no = [pscustomobject]@{ Can = $false; Cleaned = $false }
    $f = [string](Get-PageTable)['Folder']
    if (-not $f -or -not (Test-Path -LiteralPath (Join-Path $f 'state.json'))) { return $no }
    try { $s = Get-AssignmentState -Folder $f } catch { return $no }
    if ($s['stages'].Count -eq 0) { return $no }
    return [pscustomobject]@{ Can = $true; Cleaned = (Test-CleanedUp $s) }
}

function New-StartOverError {
    $ex = New-Object System.OperationCanceledException 'Start over'
    return (New-Object System.Management.Automation.ErrorRecord $ex, 'StartOver', 'OperationStopped', $null)
}

function Confirm-StartOver {
    # Black window only; the page asks the same question itself.
    Write-Host ''
    Write-Para 'Start over from step 1? You do all six steps again, with three restarts. Your measurements and answers move to a folder named old-attempts. They are not deleted.' 'Yellow'
    if ((Get-StartOverInfo).Cleaned) { Write-Para 'Unless you undid the changes with System Restore, Windows stays cleaned up and your new measurements will show little change. This does not affect your marks.' 'Yellow' }
    if ((Read-TypedAnswer 'Type START OVER to confirm, or KEEP to go on' @('START OVER', 'KEEP')) -eq 'START OVER') { throw (New-StartOverError) }
}

function Reset-Assignment {
    # Moves this attempt away and returns its new place. What the next attempt needs is kept in previous.json.
    param([Parameter(Mandatory)][string]$Folder)
    $s = Get-AssignmentState -Folder $Folder
    $st = $s['stages']; $old = Get-PreviousAttempt
    $p = [ordered]@{ attempts = 0; cleaned = $false; geekbenchPreinstalled = $null; throttleOverridden = $false; throttlePrevious = $null; restorePoint = $null }
    if ($old) { foreach ($k in @($p.Keys)) { if ($old.Contains($k)) { $p[$k] = $old[$k] } } }
    if ($st.Contains('check')) {
        $c = $st['check']['data']
        $p['attempts'] = if ($c.Contains('attempt')) { [int]$c['attempt'] } else { 1 }
        $p['geekbenchPreinstalled'] = [bool]$c['geekbenchPreinstalled']
    }
    if ($st.Contains('restorePoint')) {
        $r = $st['restorePoint']['data']
        $p['throttleOverridden'] = [bool]$r['throttleOverridden']; $p['throttlePrevious'] = $r['throttlePrevious']
        $p['restorePoint'] = if ($r['ok']) { [string]$r['createdUtc'] } else { $null }
    }
    # The restore-point limit was put back. Geekbench stays "ours" even if it could not be removed, so it never counts as the student's own.
    if ($st.Contains('cleanup')) { $p['throttleOverridden'] = $false; $p['throttlePrevious'] = $null }
    $p['cleaned'] = [bool]($p['cleaned'] -or (Test-CleanedUp $s))
    $to = Join-Path (Split-Path $Folder) ('old-attempts\{0}_{1}' -f (Split-Path $Folder -Leaf), (Get-Date -Format 'yyyy-MM-dd_HHmmss'))
    New-Item -ItemType Directory -Force (Split-Path $to) | Out-Null
    Write-Utf8File -Path (Get-PreviousFile) -Text ($p | ConvertTo-Json -Depth 5)
    try { Move-Item -LiteralPath $Folder -Destination $to -ErrorAction Stop }
    catch { throw 'Your old files could not be moved. Close your report, Notepad and any open assignment folder, then start over again.' }
    $id = Get-CurrentIdFile
    if (Test-Path -LiteralPath $id) { Remove-Item -LiteralPath $id -Force }
    return $to
}

function Get-KeptRestorePoint {
    # The restore point of the earlier attempt, if Windows still has it. $null: make a new one.
    param($Previous)
    if (-not $Previous -or -not $Previous['restorePoint']) { return $null }
    $want = $Previous['restorePoint']
    if ($want -is [DateTime]) { $want = $want.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') }
    try {
        $hit = @(Get-ComputerRestorePoint -ErrorAction Stop | Where-Object { $_.Description -eq $script:RestorePointName -and (ConvertTo-UtcTime $_.CreationTime).ToString('yyyy-MM-ddTHH:mm:ssZ') -eq $want })
    } catch { return $null }
    if ($hit.Count -eq 0) { return $null }
    return [pscustomobject]@{ Ok = $true; Kept = $true; Name = $script:RestorePointName; CreatedUtc = $want; Error = $null; ThrottleOverridden = [bool]$Previous['throttleOverridden']; ThrottlePrevious = $Previous['throttlePrevious'] }
}
