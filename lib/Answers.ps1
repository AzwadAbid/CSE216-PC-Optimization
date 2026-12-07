# lib/Answers.ps1 - prediction/reflection answer files and the optional-tweak list (spec 4.7, 4.8, 6).
# Changes: writes prediction.txt / reflection.txt templates in the working folder; opens Notepad.
Set-StrictMode -Version 2.0
. "$PSScriptRoot\Page.ps1"

$script:PredictionQ = @(
    'Which headline metric will change most? Will Geekbench multi-core change by more than the gap',
    'between your two BEFORE runs? Why? (at least 30 words; aim for 60-100)'
)
$script:ReflectionParts = [ordered]@{
    'STARTUP'   = @('For each startup app you disabled or deliberately kept, one line why (or why you disabled nothing).')
    'OPTIONAL'  = @('Optional tweaks applied: one line why each, or "none".')
    'SHARED-PC' = @('Shared PC? yes/no, and with whom.')
    'Q1'        = @('Q1. Using the process table in your report, which processes that disappeared account for the',
        'biggest RAM/CPU savings, and where did they come from (debloat, your startup choices, optional tweaks)?',
        'Was your Geekbench change bigger than the gap between your two BEFORE runs, and so a real change?',
        'If your data showed little change, explain why. (100-150 words)')
    'Q2'        = @('Q2. Pick a computer different from yours (e.g. 4 GB Windows 10 laptop, gaming desktop).',
        'What would you apply, what would you skip, and why? (60-100 words)')
    'Q3'        = @('Q3. Look at your boot-load numbers and the top processes in the first 5 minutes after boot.',
        'When does background work actually cost you CPU time and memory, and when does it not matter?',
        'Use your own numbers; if your data did not show a cost, explain why. (60-100 words)')
}

function Get-PredictionMinWords { return [ordered]@{ PREDICTION = 30 } }
function Get-ReflectionMinWords { return [ordered]@{ STARTUP = 40; OPTIONAL = 1; 'SHARED-PC' = 1; Q1 = 40; Q2 = 40; Q3 = 40 } }

function New-AnswerTemplate {
    param([Parameter(Mandatory, Position = 0)][ValidateSet('Prediction', 'Reflection')][string]$Kind, [Parameter(Mandatory, Position = 1)][string]$Path)
    $nl = "`r`n"
    $head = @(
        '# CSE 216 PC Optimization Assignment - write your answers in English or Bangla.',
        '# Do not change or delete the lines that start with ###. Lines starting with # are ignored.',
        '# Write under each question, then SAVE this file (Ctrl+S) and go back to PowerShell.', '')
    $lines = @() + $head
    if ($Kind -eq 'Prediction') {
        $lines += '### PREDICTION ###'
        $lines += @($script:PredictionQ | ForEach-Object { "# $_" })
        $lines += ''
    } else {
        foreach ($k in $script:ReflectionParts.Keys) {
            $lines += "### $k ###"
            $lines += @($script:ReflectionParts[$k] | ForEach-Object { "# $_" })
            $lines += ''
            $lines += ''
        }
    }
    [IO.File]::WriteAllText($Path, (($lines -join $nl) + $nl), (New-Object System.Text.UTF8Encoding $false))
}

function Get-WordCount {
    param([string]$Text)
    if (-not $Text) { return 0 }
    return @(($Text -split '\s+') | Where-Object { $_ -match '\w' }).Count
}

function Read-AnswerFile {
    param([Parameter(Mandatory, Position = 0)][string]$Path, [Parameter(Mandatory, Position = 1)][System.Collections.IDictionary]$MinWords)
    $problems = New-Object System.Collections.Generic.List[string]
    $sections = [ordered]@{}
    if (-not (Test-Path -LiteralPath $Path)) {
        $problems.Add("File not found: $Path")
        return [pscustomobject]@{ Ok = $false; Sections = $sections; Problems = $problems.ToArray() }
    }
    $text = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)   # handles UTF-8 with or without BOM
    $cur = $null
    foreach ($raw in ($text -split "`r?`n")) {
        $line = $raw.TrimEnd()
        if ($line -match '^\s*###\s*([A-Za-z0-9-]+)\s*###\s*$') { $cur = $Matches[1].ToUpperInvariant(); if (-not $sections.Contains($cur)) { $sections[$cur] = '' }; continue }
        if ($line.TrimStart().StartsWith('#')) { continue }
        if ($null -ne $cur -and $line.Trim()) { $sections[$cur] = ($sections[$cur] + ' ' + $line.Trim()).Trim() }
    }
    foreach ($k in $MinWords.Keys) {
        if (-not $sections.Contains($k)) { $problems.Add("Section ### $k ### is missing"); continue }
        $n = Get-WordCount $sections[$k]
        if ($n -lt [int]$MinWords[$k]) { $problems.Add(("Section ### {0} ### has {1} words; at least {2} needed" -f $k, $n, $MinWords[$k])) }
    }
    return [pscustomobject]@{ Ok = ($problems.Count -eq 0); Sections = $sections; Problems = $problems.ToArray() }
}

function Wait-AnswerFile {
    # Opens the file in Notepad, waits for Enter, checks it, shows what was read, asks to confirm.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][System.Collections.IDictionary]$MinWords, [Parameter(Mandatory)][string]$Kind)
    if (Test-PageMode) { $pr = Read-PageAnswerFile -Path $Path -MinWords $MinWords -Kind $Kind; if ($null -ne $pr) { return $pr } }
    if ($env:CSE216_TEST_ANSWERS) {
        $content = Get-TestAnswer -Prompt "FILE:$Kind"
        [IO.File]::WriteAllText($Path, $content, (New-Object System.Text.UTF8Encoding $false))
    } else {
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\notepad.exe') -ArgumentList ('"{0}"' -f $Path)
    }
    while ($true) {
        Wait-Enter 'Save the file in Notepad, then press Enter here.'
        $r = Read-AnswerFile -Path $Path -MinWords $MinWords
        Write-Host ''
        foreach ($k in $MinWords.Keys) {
            $txt = if ($r.Sections.Contains($k)) { [string]$r.Sections[$k] } else { '' }
            $prev = if ($txt.Length -gt 60) { $txt.Substring(0, 60) + '...' } else { $txt }
            Write-Host ('  {0,-10} {1,4} words  {2}' -f $k, (Get-WordCount $txt), $prev) -ForegroundColor Gray
        }
        if ($r.Ok) {
            $a = Read-TypedAnswer 'Is this what you wrote? Type YES, or EDIT to change it' @('YES', 'EDIT')
            if ($a -eq 'YES') { return $r }
        } else {
            foreach ($p in $r.Problems) { Write-Stamp -Kind NOTE -Text $p }
            if ($env:CSE216_TEST_ANSWERS) { throw ('Test answer file failed the check: ' + ($r.Problems -join '; ')) }
            Write-Para 'Fix this in Notepad and save again.' 'Yellow'
        }
    }
}

function Get-OptionalTweakList {
    param([switch]$IsLaptop)
    $list = @(
        [pscustomobject]@{ Id = 'animations'; Title = 'TURN OFF ANIMATIONS'
            Disables = 'Window and menu animations.'
            Risk = 'No security risk. Windows looks less smooth.'
            Undo = 'Settings > Accessibility > Visual effects > Animation effects: On (Windows 10: Settings > Ease of Access > Display > Show animations).'
            Default = 'Animations stay ON unless you choose this.'
            How = 'Settings > Accessibility > Visual effects > Animation effects: Off (Windows 10: Settings > Ease of Access > Display > Show animations: Off).'
            YesText = 'I will turn animations off myself'; SkipText = 'Keep animations on (recommended for most people)' },
        [pscustomobject]@{ Id = 'transparency'; Title = 'TURN OFF TRANSPARENCY EFFECTS'
            Disables = 'The see-through look of the taskbar, Start and some windows.'
            Risk = 'No security risk. Only the look changes.'
            Undo = 'Settings > Personalization > Colors > Transparency effects: On.'
            Default = 'Transparency stays as it is unless you choose this.'
            How = 'Settings > Personalization > Colors > Transparency effects: Off.'
            YesText = 'I will turn transparency off myself'; SkipText = 'Keep transparency as it is' },
        [pscustomobject]@{ Id = 'searchIndexing'; Title = 'DISABLE WINDOWS SEARCH INDEXING'
            Disables = 'The Windows Search service that indexes your files and mail.'
            Risk = 'No security risk. Searching files, Start and Outlook becomes slow and may miss file contents.'
            Undo = 'services.msc > Windows Search > Startup type: Automatic (Delayed Start) > Start.'
            Default = 'Search indexing stays ON unless you choose this.'
            How = 'Win+R, services.msc > Windows Search > Startup type: Disabled > Stop.'
            YesText = 'I will disable it myself'; SkipText = 'Keep search indexing on' },
        [pscustomobject]@{ Id = 'sysMain'; Title = 'DISABLE SYSMAIN'
            Disables = 'SysMain (Superfetch), which preloads apps you use often.'
            Risk = 'No security risk. Apps may open more slowly, especially on a hard disk.'
            Undo = 'services.msc > SysMain > Startup type: Automatic > Start.'
            Default = 'SysMain stays ON unless you choose this.'
            How = 'Win+R, services.msc > SysMain > Startup type: Disabled > Stop.'
            YesText = 'I will disable it myself'; SkipText = 'Keep SysMain on' },
        [pscustomobject]@{ Id = 'pauseUpdates'; Title = 'PAUSE WINDOWS UPDATE FOR 7 DAYS'
            Disables = 'Windows Update downloads, for 7 days only.'
            Risk = 'Security fixes arrive a week later. Never pause for longer than 7 days.'
            Undo = 'Settings > Windows Update > Resume updates.'
            Default = 'Updates keep running unless you choose this.'
            How = 'Settings > Windows Update > Pause updates > Pause for 1 week.'
            YesText = 'I will pause updates for 7 days myself'; SkipText = 'Keep updates running' }
    )
    if (-not $IsLaptop) {
        $list += [pscustomobject]@{ Id = 'ultimatePlan'; Title = 'ULTIMATE PERFORMANCE POWER PLAN (DESKTOPS ONLY)'
            Disables = 'Power saving: the CPU and disks never slow down when idle.'
            Risk = 'No security risk. More electricity and heat. May not exist on some PCs.'
            Undo = 'Control Panel > Power Options > choose Balanced.'
            Default = 'Your current power plan stays unless you choose this.'
            How = 'In admin PowerShell: powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61, then Control Panel > Power Options > Ultimate Performance.'
            YesText = 'I will switch the plan myself'; SkipText = 'Keep my current power plan' }
    }
    return $list
}
