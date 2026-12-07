# lib/Ui.ps1 - console screens for the assignment. Read-only: draws text, reads typed answers.
# ASCII-only source: every non-ASCII glyph is built from its code point.
Set-StrictMode -Version 2.0
. "$PSScriptRoot\Page.ps1"

$script:G = @{
    H = [string][char]0x2500; V = [string][char]0x2502
    TL = [string][char]0x250C; TR = [string][char]0x2510; BL = [string][char]0x2514; BR = [string][char]0x2518
    LT = [string][char]0x251C; RT = [string][char]0x2524
    Full = [string][char]0x25A0; Empty = [string][char]0x25A1
    Block = [string][char]0x2588; Shade = [string][char]0x2591
    Dot = [string][char]0x00B7
}
$StepNames = @('Check', 'Before', 'Clean up', 'Choose', 'Restart', 'After')   # the same six steps as the page (page/index.html) and the instructions
$script:CardInner = 72   # text width inside "| " ... " |"; full line = 76

function Initialize-Console {
    try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }
    try { $Host.UI.RawUI.BackgroundColor = 'Black'; $Host.UI.RawUI.ForegroundColor = 'Gray' } catch { }
    try { Clear-Host } catch { }
}

function Get-Dot { return $script:G.Dot }

function Format-Fit {
    param([string]$Text, [int]$Width)
    if ($null -eq $Text) { $Text = '' }
    if ($Text.Length -gt $Width) { return $Text.Substring(0, $Width) }
    return $Text.PadRight($Width)
}

function Split-Words {
    # Wrap text to lines of at most $Width characters.
    param([string]$Text, [int]$Width)
    $lines = New-Object System.Collections.Generic.List[string]
    $cur = ''
    foreach ($w in ($Text -split '\s+')) {
        if ($w -eq '') { continue }
        if ($cur.Length -eq 0) { $cur = $w }
        elseif (($cur.Length + 1 + $w.Length) -le $Width) { $cur = "$cur $w" }
        else { $lines.Add($cur); $cur = $w }
    }
    if ($cur.Length -gt 0 -or $lines.Count -eq 0) { $lines.Add($cur) }
    return , $lines.ToArray()
}

function Format-BoxLine { param([string]$Inner) return ($script:G.V + ' ' + (Format-Fit $Inner $script:CardInner) + ' ' + $script:G.V) }
function Format-BoxRule {
    param([ValidateSet('Top', 'Mid', 'Bottom')][string]$Kind)
    $fill = $script:G.H * ($script:CardInner + 2)
    switch ($Kind) {
        'Top' { return $script:G.TL + $fill + $script:G.TR }
        'Mid' { return $script:G.LT + $fill + $script:G.RT }
        'Bottom' { return $script:G.BL + $fill + $script:G.BR }
    }
}

function Format-CardRow {
    # One labelled row: 12-char label column, then the value. Optional right-hand pair at column 48.
    param([string]$Label, [string]$Value, [string]$Label2, [string]$Value2)
    $left = (Format-Fit $Label 12) + $Value
    if ($Label2) { $left = (Format-Fit $left 48) + (Format-Fit $Label2 13) + $Value2 }
    return $left
}

function Format-HeaderCard {
    param(
        [Parameter(Mandatory, Position = 0)][ValidateRange(1, 6)][int]$Step,
        [Parameter(Mandatory, Position = 1)][string]$StudentId,
        [string[]]$ExtraRows = @()
    )
    $leftT = 'CSE 216   |   PC OPTIMIZATION ASSIGNMENT   |   ID ' + $StudentId
    $rightT = "STEP $Step OF 6"
    $gap = [math]::Max(1, $script:CardInner - $leftT.Length - $rightT.Length)
    $out = @(
        (Format-BoxRule Top),
        (Format-BoxLine ($leftT + (' ' * $gap) + $rightT)),
        (Format-BoxRule Mid),
        (Format-BoxLine (Format-CardRow 'NOW' ("Step {0}: {1}" -f $Step, $StepNames[$Step - 1])))
    )
    foreach ($r in $ExtraRows) {
        if ($r -eq '---') { $out += (Format-BoxRule Mid) } else { $out += (Format-BoxLine $r) }
    }
    $out += (Format-BoxRule Bottom)
    return $out
}

function Format-ProgressRow {
    param([Parameter(Mandatory, Position = 0)][ValidateRange(1, 6)][int]$Step)
    $sq = @()
    for ($i = 1; $i -le 6; $i++) { $sq += $(if ($i -le $Step) { $script:G.Full } else { $script:G.Empty }) }
    $next = if ($Step -lt 6) { $StepNames[$Step] } else { 'upload to Classroom' }
    $d = $script:G.Dot
    return ('  ' + ($sq -join ' ') + "   Step $Step of 6 in progress  $d  Next: $next")
}

function Format-Rule { return ('  ' + ($script:G.H * 72)) }

function Format-Stamp {
    param([Parameter(Mandatory)][ValidateSet('OK', 'NOTE', 'STOP', 'COMPLETE')][string]$Kind, [Parameter(Mandatory)][string]$Text)
    switch ($Kind) {
        'OK' { return "  [ OK ]   $Text" }
        'NOTE' { return "  [NOTE]   $Text" }
        'STOP' { return "  [STOP]   $Text" }
        'COMPLETE' { return "  COMPLETE   $Text" }
    }
}

function Format-WarningBox {
    param([string]$Title, [string]$Disables, [string]$Risk, [string]$Undo, [string]$Default)
    $d = $script:G.Dot
    $out = @((Format-BoxRule Top), (Format-BoxLine "OPTIONAL  $d  Not required  $d  No extra marks"), (Format-BoxRule Mid), (Format-BoxLine $Title), (Format-BoxLine ''))
    foreach ($pair in @(@('WHAT IT DISABLES', $Disables), @('RISK', $Risk), @('HOW TO UNDO', $Undo), @('DEFAULT', $Default))) {
        $first = $true
        foreach ($ln in (Split-Words $pair[1] 52)) {
            $lab = if ($first) { $pair[0] } else { '' }
            $out += (Format-BoxLine ((Format-Fit $lab 20) + $ln))
            $first = $false
        }
    }
    $out += (Format-BoxRule Bottom)
    return $out
}

function Format-Bar {
    param([double]$Fraction, [int]$Width = 50)
    $f = [math]::Max([double]0, [math]::Min([double]1, $Fraction))
    $n = [int][math]::Round($f * $Width)
    return ($script:G.Block * $n) + ($script:G.Shade * ($Width - $n))
}

# ---------- writers (colour) ----------
function Write-BoxLines {
    param([string[]]$Lines)
    foreach ($l in $Lines) {
        $c0 = [string]$l[0]
        if ($c0 -ne $script:G.V) { Write-Host $l -ForegroundColor DarkCyan; continue }
        $inner = $l.Substring(2, $l.Length - 4)
        Write-Host ($script:G.V + ' ') -NoNewline -ForegroundColor DarkCyan
        if ($inner.StartsWith('CSE 216')) {
            Write-Host 'CSE 216' -NoNewline -ForegroundColor Cyan
            Write-Host $inner.Substring(7) -NoNewline -ForegroundColor White
        } elseif ($inner -match '^([A-Z][A-Z ]*[A-Z])(\s{2,})(.*)$' -and $Matches[1].Length -le 20) {
            $lab = $Matches[1] + $Matches[2]
            $rest = $inner.Substring($lab.Length)
            Write-Host $lab -NoNewline -ForegroundColor DarkGray
            if ($rest -match '^(.*?\S)(\s{2,})([A-Z]{3,}\s{2,}.*)$') {
                Write-Host ($Matches[1] + $Matches[2]) -NoNewline -ForegroundColor White
                $r2 = $Matches[3]
                $r2l = ($r2 -replace '^([A-Z]+\s+).*$', '$1')
                Write-Host $r2l -NoNewline -ForegroundColor DarkGray
                Write-Host $r2.Substring($r2l.Length) -NoNewline -ForegroundColor White
            } else {
                Write-Host $rest -NoNewline -ForegroundColor White
            }
        } else {
            Write-Host $inner -NoNewline -ForegroundColor White
        }
        Write-Host (' ' + $script:G.V) -ForegroundColor DarkCyan
    }
}

function Write-HeaderCard {
    param([Parameter(Mandatory)][int]$Step, [Parameter(Mandatory)][string]$StudentId, [string[]]$ExtraRows = @())
    Write-BoxLines (Format-HeaderCard -Step $Step -StudentId $StudentId -ExtraRows $ExtraRows)
    Write-Host ''
}

function Write-Stamp {
    param([Parameter(Mandatory)][ValidateSet('OK', 'NOTE', 'STOP', 'COMPLETE')][string]$Kind, [Parameter(Mandatory)][string]$Text, [string[]]$More = @())
    $color = @{ OK = 'Green'; NOTE = 'Yellow'; STOP = 'Red'; COMPLETE = 'Green' }[$Kind]
    $s = Format-Stamp -Kind $Kind -Text $Text
    $tagLen = if ($Kind -eq 'COMPLETE') { 13 } else { 11 }
    Write-Host $s.Substring(0, $tagLen) -NoNewline -ForegroundColor $color
    Write-Host $s.Substring($tagLen) -ForegroundColor White
    foreach ($m in $More) { Write-Host ((' ' * $tagLen) + $m) -ForegroundColor Gray }
}

function Write-WarningBox {
    param([string]$Title, [string]$Disables, [string]$Risk, [string]$Undo, [string]$Default)
    $l = Format-WarningBox -Title $Title -Disables $Disables -Risk $Risk -Undo $Undo -Default $Default
    foreach ($x in $l) { Write-Host $x -ForegroundColor $(if ($x -match 'OPTIONAL|RISK') { 'Yellow' } else { 'DarkCyan' }) }
    Write-Host ''
}

function Write-ProgressRow {
    param([Parameter(Mandatory)][int]$Step)
    Write-Host ''
    Write-Host (Format-Rule) -ForegroundColor DarkCyan
    Write-Host (Format-ProgressRow $Step) -ForegroundColor White
    Write-Host ''
}

function Write-ReadOnlyBanner {
    param([string]$Title, [string]$Text = 'Nothing on your PC is changed in this step.')
    Write-Host ('  ' + (Format-Fit $Title 9)) -NoNewline -ForegroundColor White
    Write-Host 'READ-ONLY  ' -NoNewline -ForegroundColor Green
    Write-Host $Text -ForegroundColor Gray
    Write-Host ''
}

function Write-ChangesBanner {
    param([string]$Title, [string]$Text)
    Write-Host ('  ' + (Format-Fit $Title 9)) -NoNewline -ForegroundColor White
    Write-Host 'CHANGES YOUR PC  ' -NoNewline -ForegroundColor Yellow
    Write-Host $Text -ForegroundColor Gray
    Write-Host ''
}

function Write-Para {
    # Indented, wrapped paragraph.
    param([string]$Text, [string]$Color = 'Gray', [int]$Indent = 2)
    foreach ($ln in (Split-Words $Text (74 - $Indent))) { Write-Host ((' ' * $Indent) + $ln) -ForegroundColor $Color }
}

# ---------- input ----------
function Get-TestAnswer {
    param([string]$Prompt)
    $p = $env:CSE216_TEST_ANSWERS
    $j = Get-Content -Raw -Encoding UTF8 $p | ConvertFrom-Json
    foreach ($r in @($j.rules)) {
        if ($Prompt -match $r.match) { return [string]$r.answer }
    }
    throw "Test answer file has no rule for prompt: $Prompt"
}

function Read-TypedAnswer {
    param([Parameter(Mandatory, Position = 0)][string]$Prompt, [Parameter(Position = 1)][string[]]$Allowed = @(), [hashtable]$Page = @{})
    if (Test-PageMode) { $w = Read-PageTyped -Prompt $Prompt -Allowed $Allowed -Page $Page; if ($null -ne $w) { return $w } }
    while ($true) {
        Write-Host ''
        Write-Host ("  $Prompt > ") -NoNewline -ForegroundColor White
        if ($env:CSE216_TEST_ANSWERS) {
            $raw = Get-TestAnswer -Prompt $Prompt
            Write-Host $raw -ForegroundColor Cyan
        } else {
            $raw = Read-Host
        }
        $a = ([string]$raw).Trim()
        if ($a -ieq 'START OVER' -and $Allowed -notcontains 'START OVER' -and (Get-StartOverInfo).Can) { Confirm-StartOver; continue }
        if ($Allowed.Count -eq 0) { return $a }
        foreach ($x in $Allowed) { if ($a -ieq $x) { if ($x -eq 'RESTART') { (Get-PageTable).Restarting = $true }; return $x } }
        if ($env:CSE216_TEST_ANSWERS) { throw "Test answer '$a' is not one of: $($Allowed -join ', ')" }
        Write-Host ("  Please type " + ($Allowed -join ' or ') + '.') -ForegroundColor Yellow
    }
}

function Wait-Enter {
    param([string]$Prompt = 'Press Enter to continue.', [string]$Button = 'Continue')
    if (Test-PageMode) { if ($null -ne (Read-PageTyped -Prompt $Prompt -Allowed @('OK') -Page @{ OK = $Button })) { return } }
    Write-Host ''
    Write-Host "  $Prompt" -NoNewline -ForegroundColor White
    if ($env:CSE216_TEST_ANSWERS) {
        Write-Host ''
        if ($env:CSE216_TEST_PAUSE_SECONDS) { Start-Sleep -Seconds ([int]$env:CSE216_TEST_PAUSE_SECONDS) }   # tester acts like a student meanwhile
        return
    }
    [void](Read-Host)
}
