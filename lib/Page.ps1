# lib/Page.ps1 - the assignment page in the student's browser (a front for the same steps; docs: README).
# The page is served by this window, on this PC only (127.0.0.1), with a new random key each time. It can answer the
# question the script is asking now and nothing else: it never sends a command, a file path or a program name.
# The page is closed while the PC is being measured.
Set-StrictMode -Version 2.0

$script:PageFile = Join-Path (Split-Path $PSScriptRoot -Parent) 'page\index.html'
$script:PageLabels = @{
    YES = 'Yes'; NO = 'Not now'; SKIP = 'Skip'; RESTART = 'Restart the PC now'; SAVED = 'I have saved my recovery key'; HELP = 'Stop and get help'
    CONTINUE = 'Continue without it'; RETRY = 'Try again'; CLEANUP = 'Remove them now'; LATER = 'Later'; OK = 'Continue'; CLOSE = 'Stop for now'
}

function Test-PageMode { return ($env:CSE216_PAGE -eq '1' -and -not $env:CSE216_TEST_ANSWERS) }

function Get-PageTable {
    # Global, because every step file loads the libraries again. Shared with the thread that serves the page.
    if (-not (Get-Variable -Name CSE216Page -Scope Global -ErrorAction SilentlyContinue)) {
        $global:CSE216Page = [hashtable]::Synchronized(@{
            Listener = $null; Thread = $null; Key = ''; Port = 0; Url = ''; Opened = $false; LastSeen = [DateTime]::MinValue
            Screen = $null; Question = $null; Message = ''; Mode = 'busy'; State = '{}'; Rev = 0; QuestionId = ''; Answer = $null; Draft = $null; StudentId = ''; Stop = ''; Restarting = $false; Report = ''; Folder = ''; StartOver = $false; CanStartOver = $false; Cleaned = $false
        })
    }
    return $global:CSE216Page
}

function Test-PageRunning { $t = Get-PageTable; return [bool]($t.Listener -and $t.Listener.IsListening) }

$script:PageServer = {
    param($t, $html)
    function Send-Reply {
        param($Response, [int]$Code, [string]$Type, [string]$Text)
        try {
            $b = [Text.Encoding]::UTF8.GetBytes($Text)
            $Response.StatusCode = $Code; $Response.ContentType = "$Type; charset=utf-8"; $Response.ContentLength64 = $b.Length
            $Response.Headers['Cache-Control'] = 'no-store'; $Response.Headers['X-Content-Type-Options'] = 'nosniff'; $Response.Headers['Referrer-Policy'] = 'no-referrer'
            $Response.Headers['Content-Security-Policy'] = "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; img-src data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
            $Response.OutputStream.Write($b, 0, $b.Length)
        } catch { } finally { try { $Response.Close() } catch { } }
    }
    $listener = $t.Listener; $key = $t.Key; $self = "http://127.0.0.1:$($t.Port)"
    while ($listener.IsListening) {
        try { $c = $listener.GetContext() } catch { break }
        $q = $c.Request; $r = $c.Response
        try {
            $path = $q.Url.AbsolutePath; $origin = $q.Headers['Origin']; $site = $q.Headers['Sec-Fetch-Site']
            if ($q.UserHostName -cne "127.0.0.1:$($t.Port)") { Send-Reply $r 403 'text/plain' 'Refused'; continue }
            # The page itself holds nothing private. The key in the first address is read by the page and removed from the address bar.
            if ($q.HttpMethod -eq 'GET' -and ($path -eq '/' -or $path -match '^/start/[0-9a-f]{64}$')) { Send-Reply $r 200 'text/html' $html; continue }
            # The student's report, opened by the page in a new tab of the same browser.
            if ($q.HttpMethod -eq 'GET' -and $path -ceq "/report/$key" -and $t.Report) { Send-Reply $r 200 'text/html' ([IO.File]::ReadAllText($t.Report)); continue }
            if ($path -ne '/api/state' -and $path -ne '/api/answer') { Send-Reply $r 404 'text/plain' 'Not found'; continue }
            if ($q.Headers['X-CSE216-Key'] -cne $key -or ($origin -and $origin -cne $self) -or ($site -and $site -ne 'same-origin')) { Send-Reply $r 403 'text/plain' 'Refused'; continue }
            if ($path -eq '/api/state' -and $q.HttpMethod -eq 'GET') { $t.LastSeen = [DateTime]::UtcNow; Send-Reply $r 200 'application/json' $t.State; continue }
            if ($path -ne '/api/answer' -or $q.HttpMethod -ne 'POST') { Send-Reply $r 404 'text/plain' 'Not found'; continue }
            if ($origin -cne $self) { Send-Reply $r 403 'text/plain' 'Refused'; continue }
            if ([string]$q.ContentType -notlike 'application/json*' -or $q.ContentLength64 -lt 2 -or $q.ContentLength64 -gt 65536) { Send-Reply $r 400 'text/plain' 'Bad request'; continue }
            $sr = New-Object IO.StreamReader($q.InputStream, [Text.Encoding]::UTF8)
            $m = $null; try { $m = $sr.ReadToEnd() | ConvertFrom-Json } catch { }
            if (-not $m -or -not $m.PSObject.Properties['id'] -or -not $m.PSObject.Properties['value'] -or $m.value -isnot [string]) { Send-Reply $r 400 'text/plain' 'Bad request'; continue }
            if (-not $t.QuestionId -or $m.id -cne $t.QuestionId) { Send-Reply $r 409 'text/plain' 'This question was already answered'; continue }
            if ($m.PSObject.Properties['startOver'] -and $m.startOver -eq $true) { if ($t.CanStartOver) { $t.StartOver = $true; Send-Reply $r 200 'application/json' '{"ok":true}' } else { Send-Reply $r 400 'text/plain' 'Bad request' }; continue }
            if ($m.PSObject.Properties['draft'] -and $m.draft) { $t.Draft = $m.value } else { $t.Answer = $m.value }
            Send-Reply $r 200 'application/json' '{"ok":true}'
        } catch { try { Send-Reply $r 500 'text/plain' 'Error' } catch { } }
    }
}

function Start-Page {
    $t = Get-PageTable
    if (Test-PageRunning) { return }
    $rng = New-Object Security.Cryptography.RNGCryptoServiceProvider
    $b = New-Object byte[] 32; $rng.GetBytes($b); $rng.Dispose()
    $t.Key = -join ($b | ForEach-Object { $_.ToString('x2') })
    $l = $null
    for ($i = 0; $i -lt 30; $i++) {
        $t.Port = Get-Random -Minimum 49152 -Maximum 65000
        $l = New-Object Net.HttpListener
        $l.Prefixes.Add("http://127.0.0.1:$($t.Port)/")
        try { $l.Start(); break } catch { $l.Close(); $l = $null }
    }
    if (-not $l) { throw 'The assignment page could not start on this PC.' }
    $t.Listener = $l; $t.Url = "http://127.0.0.1:$($t.Port)/start/$($t.Key)"; $t.Opened = $false; $t.LastSeen = [DateTime]::MinValue
    $html = [IO.File]::ReadAllText($script:PageFile, [Text.Encoding]::UTF8)
    # The page shows the same instructions as the phone PDF. Without that file the page still works; it only hides the button.
    $guide = Join-Path (Split-Path (Split-Path $script:PageFile)) 'INSTRUCTIONS.html'
    if (Test-Path -LiteralPath $guide) {
        $part = [regex]::Match([IO.File]::ReadAllText($guide, [Text.Encoding]::UTF8), '(?s)<!--GUIDE-->(.*)<!--/GUIDE-->').Groups[1].Value
        $html = $html.Replace('<!--INSTRUCTIONS-->', $part)
    }
    $rs = [RunspaceFactory]::CreateRunspace(); $rs.Open()
    $ps = [PowerShell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($script:PageServer.ToString()).AddArgument($t).AddArgument($html)
    [void]$ps.BeginInvoke()
    $t.Thread = $ps
}

function Stop-Page {
    $t = Get-PageTable
    if ($t.Listener) { try { $t.Listener.Stop(); $t.Listener.Close() } catch { } }
    if ($t.Thread) { try { $t.Thread.Stop(); $t.Thread.Runspace.Close(); $t.Thread.Dispose() } catch { } }
    $t.Listener = $null; $t.Thread = $null; $t.QuestionId = ''; $t.Answer = $null; $t.Opened = $false
}

function Update-PageState {
    # Mode: ask (a question waits), busy (working), closing (the page is about to close), done (everything finished).
    # -SameRev: the open page must not redraw, but a refreshed page gets the new content.
    param([string]$Mode, [string]$Message = '', [switch]$SameRev)
    $t = Get-PageTable
    $t.Mode = $Mode; $t.Message = $Message; if (-not $SameRev) { $t.Rev++ }
    $t.State = [ordered]@{ rev = $t.Rev; mode = $Mode; message = $Message; studentId = $t.StudentId; startOver = $(if ($t.Question -and $t.CanStartOver) { if ($t.Cleaned) { 'cleaned' } else { 'yes' } } else { '' }); screen = $t.Screen; question = $t.Question } | ConvertTo-Json -Depth 8 -Compress
}

function Set-PageScreen {
    # What the page shows above the next question. Number: 1 Check, 2 Before, 3 Clean up, 4 Choose, 5 Restart, 6 After. Does nothing in text mode.
    param([int]$Number, [string]$Title, [ValidateSet('read', 'change', 'choose')][string]$Kind = 'read', [string[]]$Text = @(), [object[]]$Blocks = @())
    if (-not (Test-PageMode)) { return }
    $t = Get-PageTable
    $t.Screen = [ordered]@{ number = $Number; title = $Title; kind = $Kind; text = @($Text | Where-Object { $_ }); blocks = @($Blocks) }
    $t.Question = $null
    Update-PageState 'busy' 'One moment.'
}

function Set-PageBusy { param([string]$Message) if (Test-PageMode) { $t = Get-PageTable; $t.Question = $null; Update-PageState 'busy' $Message } }

function Close-Page {
    # Tells the page why it closes, gives it time to read that, then stops serving.
    param([string]$Message, [string]$Mode = 'closing')
    if (-not (Test-PageRunning)) { return }
    $t = Get-PageTable; $t.Question = $null
    Update-PageState $Mode $Message
    if ($t.Opened) { Start-Sleep -Seconds 3 }
    Stop-Page
}

function Open-PageInBrowser {
    # Explorer hands the address to the signed-in desktop, so the browser does not run as administrator.
    param([string]$Url)
    try { Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList $Url } catch { }
}

function Test-TextKey {
    # True when the student pressed T in this window.
    try { while ([Console]::KeyAvailable) { if ([Console]::ReadKey($true).Key -eq 'T') { return $true } } } catch { }
    return $false
}

function Show-AppWindow {
    # Brings a window to the front. Windows keeps new windows behind the active one after a long wait; a tap on Alt lifts that.
    param([Parameter(Mandatory)][scriptblock]$Find, [int]$Seconds = 8)
    try {
        $sh = New-Object -ComObject WScript.Shell
        for ($i = 0; $i -lt $Seconds * 2; $i++) {
            Start-Sleep -Milliseconds 500
            $p = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } | Where-Object $Find)
            if ($p.Count) { $sh.SendKeys('%'); [void]$sh.AppActivate($p[0].Id); return $true }
        }
    } catch { }
    return $false
}

function Test-PageLost {
    # The page was open and has asked for nothing for 90 seconds: the student closed it. (A hidden tab still asks once a minute.)
    $t = Get-PageTable
    return ($t.Opened -and $t.LastSeen -ne [DateTime]::MinValue -and ([DateTime]::UtcNow - $t.LastSeen).TotalSeconds -gt 90)
}

function Request-PageAnswer {
    # Shows one question on the page and waits. Returns the answer as text, or $null when the student switched to the text window.
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Question, [scriptblock]$OnDraft)
    $t = Get-PageTable
    try { Start-Page } catch {
        Write-Host "  $($_.Exception.Message) Continue in this window." -ForegroundColor Yellow
        $env:CSE216_PAGE = '0'; return $null
    }
    $id = [guid]::NewGuid().ToString('N')
    $Question['id'] = $id
    $so = if (Get-Command Get-StartOverInfo -ErrorAction SilentlyContinue) { Get-StartOverInfo } else { $null }
    $t.StartOver = $false; $t.CanStartOver = [bool]($so -and $so.Can); $t.Cleaned = [bool]($so -and $so.Cleaned)
    $t.Answer = $null; $t.Draft = $null; $t.Question = $Question
    Update-PageState 'ask'
    $t.QuestionId = $id
    if (-not $t.Opened) {
        $t.Opened = $true
        Write-Host ''
        Write-Host '  The assignment continues in your web browser. Keep this window open.' -ForegroundColor White
        Write-Host '  If Windows asks which app to use, choose your browser.' -ForegroundColor White
        Write-Host '  If the page does not open, copy this address into your browser:' -ForegroundColor Gray
        Write-Host "  $($t.Url)" -ForegroundColor Cyan
        Write-Host '  Or press T to continue in this window instead.' -ForegroundColor Gray
        Open-PageInBrowser $t.Url
        [void](Show-AppWindow { $_.MainWindowTitle -match ' - CSE 216' })
    }
    $a = $null; $reopened = $false
    while ($true) {
        if (-not $reopened -and (Test-PageLost)) {
            $reopened = $true
            Write-Host '  The page was closed, so it opens again. Its address:' -ForegroundColor White
            Write-Host "  $($t.Url)" -ForegroundColor Cyan
            Open-PageInBrowser $t.Url
        }
        if ($OnDraft -and $null -ne $t.Draft) { & $OnDraft }
        if ($t.StartOver) { $t.StartOver = $false; $t.QuestionId = ''; $t.Question = $null; $t.Screen = $null; Update-PageState 'busy' 'Starting over.'; throw (New-StartOverError) }
        if ($null -ne $t.Answer) { $a = [string]$t.Answer; break }
        if (Test-TextKey) {
            $env:CSE216_PAGE = '0'
            Close-Page 'You chose to continue in the black window. You can close this page.'
            if ($t.CanStartOver) { Write-Host '  To start again from step 1, type START OVER where this window asks you to type an answer.' -ForegroundColor Gray }
            return $null
        }
        if (-not (Test-PageRunning)) { $env:CSE216_PAGE = '0'; Stop-Page; Write-Host '  The page stopped. Continue in this window.' -ForegroundColor Yellow; return $null }
        Start-Sleep -Milliseconds 150
    }
    $t.QuestionId = ''; $t.Question = $null
    Update-PageState 'busy' 'Working. Please wait.'
    return $a
}

function Read-PageTyped {
    # Read-TypedAnswer on the page: buttons for a list of words, a text box otherwise. $null = use the text window.
    param([string]$Prompt, [string[]]$Allowed = @(), [hashtable]$Page = @{})
    while ($true) {
        if ($Allowed.Count -gt 0) {
            $q = [ordered]@{ kind = 'choice'; label = $(if ($Page.ContainsKey('Label')) { $Page.Label } else { '' }); options = @(foreach ($w in $Allowed) {
                @{ value = $w; url = $(if ($Page.ContainsKey($w + 'Url')) { $Page[$w + 'Url'] } else { '' }); label = $(if ($Page.ContainsKey($w)) { $Page[$w] } elseif ($script:PageLabels.ContainsKey($w)) { $script:PageLabels[$w] } else { $w }) } }) }
        } else {
            $q = [ordered]@{ kind = 'text'; label = $(if ($Page.ContainsKey('Label')) { $Page.Label } else { $Prompt -replace '^Type ', 'Enter ' }) }
            foreach ($k in 'Hint', 'Pattern', 'Error', 'Long') { if ($Page.ContainsKey($k)) { $q[$k.ToLowerInvariant()] = $Page[$k] } }
        }
        $a = Request-PageAnswer $q
        if ($null -eq $a) { return $null }
        $a = $a.Trim()
        if ($Allowed.Count -eq 0) { return ($a -replace '[\x00-\x1f]+', ' ') }
        if ($Allowed -ccontains $a) {
            if ($a -eq 'RESTART') { (Get-PageTable).Restarting = $true; Close-Page 'The PC is restarting. Log in straight away, double-click START-HERE and choose Yes. Do not open anything else. This page opens again when it needs you.' }
            return $a
        }
    }
}

function ConvertFrom-PageMap {
    # The page sends several answers as one JSON object. Only the expected names are read.
    param([string]$Text, [string[]]$Keys)
    $o = $null; try { $o = $Text | ConvertFrom-Json } catch { }
    $m = [ordered]@{}
    foreach ($k in $Keys) { $m[$k] = if ($o -and $o.PSObject.Properties[$k]) { [string]$o.PSObject.Properties[$k].Value } else { '' } }
    return $m
}

function Write-PageAnswerFile {
    # Same file format as the Notepad version. A line that starts with # would be ignored by the reader, so the # is dropped.
    param([string]$Path, [string]$Kind, [System.Collections.IDictionary]$Map)
    $qs = if ($Kind -eq 'Prediction') { @{ PREDICTION = $script:PredictionQ } } else { $script:ReflectionParts }
    $out = @('# CSE 216 PC Optimization Assignment - answers written on the assignment page.', '')
    foreach ($k in $Map.Keys) {
        $out += "### $k ###"; $out += @($qs[$k] | ForEach-Object { "# $_" })
        $out += @(([string]$Map[$k]) -split "`r?`n" | ForEach-Object { $_ -replace '^[\s#]+', '' })
        $out += ''
    }
    $tmp = "$Path.tmp"
    [IO.File]::WriteAllText($tmp, (($out -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding $false))
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Save-PageDraft {
    param([string]$Path, [string]$Kind)
    $t = Get-PageTable; $d = $t.Draft; $t.Draft = $null
    if ($null -eq $d) { return }
    $keys = if ($Kind -eq 'Prediction') { @('PREDICTION') } else { @($script:ReflectionParts.Keys) }
    $map = ConvertFrom-PageMap -Text $d -Keys $keys
    Write-PageAnswerFile -Path $Path -Kind $Kind -Map $map
    if ($t.Question -and $t.Question['parts']) {   # a refreshed page shows the saved text again
        foreach ($p in $t.Question['parts']) { $p['value'] = $map[$p['key']] }
        Update-PageState 'ask' -SameRev
    }
}

function Read-PageAnswerFile {
    # Wait-AnswerFile on the page: one box per question, saved while typing. $null = use Notepad.
    param([string]$Path, [System.Collections.IDictionary]$MinWords, [string]$Kind)
    $keys = @($MinWords.Keys); $err = ''
    $qs = if ($Kind -eq 'Prediction') { @{ PREDICTION = $script:PredictionQ } } else { $script:ReflectionParts }
    $old = (Read-AnswerFile -Path $Path -MinWords $MinWords).Sections
    $map = [ordered]@{}; foreach ($k in $keys) { $map[$k] = if ($old.Contains($k)) { [string]$old[$k] } else { '' } }
    while ($true) {
        $parts = @(foreach ($k in $keys) { [ordered]@{ key = $k; label = ($qs[$k] -join ' '); min = [int]$MinWords[$k]; value = $map[$k] } })
        $a = Request-PageAnswer ([ordered]@{ kind = 'answers'; parts = $parts; error = $err; button = 'Save my answers' }) -OnDraft { Save-PageDraft -Path $Path -Kind $Kind }
        if ($null -eq $a) { return $null }
        $map = ConvertFrom-PageMap -Text $a -Keys $keys
        Write-PageAnswerFile -Path $Path -Kind $Kind -Map $map
        $r = Read-AnswerFile -Path $Path -MinWords $MinWords
        if ($r.Ok) { return $r }
        $err = 'Some answers are too short. The smallest number of words is shown under each box (for example ' + (@($MinWords.Values) | Measure-Object -Maximum).Maximum + ').'
    }
}

function New-PageBlock {
    # Type: checks (result, name, detail), list, table (head, rows), fields (name, value), steps (numbered), note.
    param([string]$Type, [string]$Title = '', [object[]]$Head = @(), [object[]]$Rows = @(), [string]$Text = '', [string]$Url = '', [switch]$Closed)
    return [ordered]@{ type = $Type; title = $Title; head = @($Head); rows = @($Rows); text = $Text; url = $Url; closed = [bool]$Closed }
}
