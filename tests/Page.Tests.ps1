# The browser page: protection rules, questions and answers (docs: browser page design)
BeforeAll {
    . "$PSScriptRoot\..\lib\Step.ps1"
    $script:saved = $env:CSE216_PAGE, $env:CSE216_TEST_ANSWERS
    $env:CSE216_PAGE = '1'; $env:CSE216_TEST_ANSWERS = $null
    function Invoke-Page {
        param([string]$Path = '/api/state', [string]$Key = $global:CSE216Page.Key, [string]$Method = 'GET', [string]$Body, [string]$Origin, [string]$HostName, [string]$Type = 'application/json', [string]$FetchSite)
        $r = [Net.HttpWebRequest]::Create("http://127.0.0.1:$($global:CSE216Page.Port)$Path")
        $r.Method = $Method; $r.Timeout = 5000; $r.Proxy = $null
        if ($Key) { $r.Headers['X-CSE216-Key'] = $Key }
        if ($Origin) { $r.Headers['Origin'] = $Origin }
        if ($FetchSite) { $r.Headers['Sec-Fetch-Site'] = $FetchSite }
        if ($HostName) { $r.Host = $HostName }
        if ($Method -eq 'POST') { $r.ContentType = $Type; $b = [Text.Encoding]::UTF8.GetBytes($Body); $r.ContentLength = $b.Length; $s = $r.GetRequestStream(); $s.Write($b, 0, $b.Length); $s.Close() }
        try { $p = $r.GetResponse() } catch [Net.WebException] { $p = $_.Exception.Response; if (-not $p) { throw } }
        $sr = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $sr.ReadToEnd(); $sr.Close()
        [pscustomobject]@{ Code = [int]$p.StatusCode; Text = $t; Headers = $p.Headers }
    }
    function Send-Answer { param($Value, [string]$Id = $global:CSE216Page.QuestionId, [switch]$Draft) Invoke-Page -Path '/api/answer' -Method POST -Origin "http://127.0.0.1:$($global:CSE216Page.Port)" -Body (@{ id = $Id; value = $Value; draft = [bool]$Draft } | ConvertTo-Json) }
}
AfterAll { Stop-Page; $env:CSE216_PAGE = $script:saved[0]; $env:CSE216_TEST_ANSWERS = $script:saved[1] }

Describe 'Page protection' {
    BeforeAll { Mock Open-PageInBrowser { }; Mock Show-AppWindow { $true }; Start-Page; $global:CSE216Page.QuestionId = 'q1' }
    It 'listens on this PC only' { @($global:CSE216Page.Listener.Prefixes) | Should -Be @("http://127.0.0.1:$($global:CSE216Page.Port)/") }
    It 'uses a long random key, new each time' {
        $k = $global:CSE216Page.Key; $k | Should -Match '^[0-9a-f]{64}$'
        Stop-Page; Start-Page; $global:CSE216Page.Key | Should -Not -Be $k; $global:CSE216Page.QuestionId = 'q1'
    }
    It 'refuses a missing or wrong key' {
        (Invoke-Page -Key '').Code | Should -Be 403
        (Invoke-Page -Key ('0' * 64)).Code | Should -Be 403
        (Invoke-Page).Code | Should -Be 200
    }
    It 'shows the report only at the address with the key, and only when there is one' {
        $t = $global:CSE216Page; $f = Join-Path $TestDrive 'report.html'; [IO.File]::WriteAllText($f, '<p>My report</p>')
        (Invoke-Page -Path "/report/$($t.Key)" -Key '').Code | Should -Be 404
        $t.Report = $f
        $r = Invoke-Page -Path "/report/$($t.Key)" -Key ''
        $r.Code | Should -Be 200; $r.Text | Should -Be '<p>My report</p>'
        (Invoke-Page -Path ('/report/' + '0' * 64)).Code | Should -Be 404
        (Invoke-Page -Path '/report/').Code | Should -Be 404
        $t.Report = ''
    }
    It 'refuses another website, even with the key' {
        (Invoke-Page -Origin 'http://evil.example').Code | Should -Be 403
        (Invoke-Page -FetchSite 'cross-site').Code | Should -Be 403
        (Invoke-Page -Path '/api/answer' -Method POST -Body '{"id":"q1","value":"YES"}').Code | Should -Be 403
        (Invoke-Page -Path '/api/answer' -Method POST -Body '{"id":"q1","value":"YES"}' -Origin 'null').Code | Should -Be 403
        $global:CSE216Page.Answer | Should -BeNullOrEmpty
    }
    It 'refuses another host name (DNS rebinding)' { (Invoke-Page -HostName "evil.example:$($global:CSE216Page.Port)").Code | Should -BeIn 400, 403, 404 }
    It 'refuses a form post, a bad body and an oversized body' {
        $o = "http://127.0.0.1:$($global:CSE216Page.Port)"
        (Invoke-Page -Path '/api/answer' -Method POST -Origin $o -Type 'text/plain' -Body '{"id":"q1","value":"YES"}').Code | Should -Be 400
        (Invoke-Page -Path '/api/answer' -Method POST -Origin $o -Body 'not json').Code | Should -Be 400
        (Invoke-Page -Path '/api/answer' -Method POST -Origin $o -Body ('{"id":"q1","value":"' + ('x' * 70000) + '"}')).Code | Should -Be 400
        (Invoke-Page).Code | Should -Be 200
    }
    It 'refuses an answer to an old question' { (Send-Answer 'YES' -Id 'old').Code | Should -Be 409; $global:CSE216Page.Answer | Should -BeNullOrEmpty }
    It 'serves only the page itself, never files' {
        foreach ($p in '/lib/Step.ps1', '/../README.md', '/page/index.html', '/api/run') { (Invoke-Page -Path $p).Code | Should -Be 404 }
        $h = Invoke-Page -Path '/' -Key ''
        $h.Code | Should -Be 200
        $h.Text | Should -Not -Match $global:CSE216Page.Key
        $h.Headers['Content-Security-Policy'] | Should -Match "default-src 'none'"
        $h.Headers['Content-Security-Policy'] | Should -Match "frame-ancestors 'none'"
        $h.Headers['Referrer-Policy'] | Should -Be 'no-referrer'
    }
    It 'the page loads nothing from the internet' { Get-Content -Raw "$PSScriptRoot\..\page\index.html" | Should -Not -Match '(src|href)\s*=\s*"?(https?:)?//|@import|url\(|innerHTML|eval\(' }
    It 'stops answering when closed' { $port = $global:CSE216Page.Port; Stop-Page; { [Net.Sockets.TcpClient]::new('127.0.0.1', $port) } | Should -Throw; Test-PageRunning | Should -BeFalse }
}

Describe 'Questions on the page' {
    BeforeAll {
        function Start-Answering {
            # Answers like a browser would, from another thread: waits for each question in turn.
            param([object[]]$Values)
            $script:helper = [PowerShell]::Create().AddScript({
                param($v)
                foreach ($x in $v) {
                    $n = 0
                    while ($n -lt 200) { $s = $global:S; if ($s.Table -and $s.Table.QuestionId -and $s.Table.QuestionId -ne $s.Last) { break }; Start-Sleep -Milliseconds 50; $n++ }
                    $s.Last = $s.Table.QuestionId; $s.Seen.Add($s.Table.State) | Out-Null
                    $s.Table.Answer = $x
                }
            }).AddArgument($Values)
            $rs = [RunspaceFactory]::CreateRunspace(); $rs.Open()
            $script:sh = [hashtable]::Synchronized(@{ Table = $null; Last = ''; Seen = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)) })
            $rs.SessionStateProxy.SetVariable('S', $script:sh); $script:helper.Runspace = $rs
            Start-Page; $script:sh.Table = $global:CSE216Page
            [void]$script:helper.BeginInvoke()
        }
    }
    BeforeEach { Mock Open-PageInBrowser { }; Mock Show-AppWindow { $true }; Mock Test-TextKey { $false } }
    AfterEach { Stop-Page; $env:CSE216_PAGE = '1'; if ($script:helper) { $script:helper.Stop(); $script:helper.Dispose(); $script:helper = $null } }
    It 'asks with buttons and returns the chosen word' {
        Start-Answering 'YES'
        Read-TypedAnswer 'Type YES or SKIP' @('YES', 'SKIP') | Should -Be 'YES'
        $q = ($script:sh.Seen[0] | ConvertFrom-Json).question
        $q.kind | Should -Be 'choice'; @($q.options).Count | Should -Be 2
    }
    It 'ignores a value that is not one of the buttons' { Start-Answering 'format c:', 'SKIP'; Read-TypedAnswer 'Type YES or SKIP' @('YES', 'SKIP') | Should -Be 'SKIP' }
    It 'asks for text' { Start-Answering '2210345'; Read-TypedAnswer 'Type your 7-digit student ID' | Should -Be '2210345' }
    It 'Wait-Enter becomes one button' { Start-Answering 'OK'; Wait-Enter 'press Enter here.'; @(($script:sh.Seen[0] | ConvertFrom-Json).question.options).Count | Should -Be 1 }
    It 'T switches to the text window' {
        Mock Test-TextKey { $true }; Mock Read-Host { 'SKIP' }
        Read-TypedAnswer 'Type YES or SKIP' @('YES', 'SKIP') | Should -Be 'SKIP'
        Test-PageMode | Should -BeFalse
    }
    It 'saves written answers in the same file format, and asks again when too short' {
        $p = Join-Path $TestDrive 'prediction.txt'; New-AnswerTemplate -Kind Prediction -Path $p
        $long = "### Q1 ###`n# memory falls because " + ((1..30 | ForEach-Object { "word$_" }) -join ' ')
        Start-Answering (@{ PREDICTION = 'too short' } | ConvertTo-Json), (@{ PREDICTION = $long } | ConvertTo-Json)
        $r = Wait-AnswerFile -Path $p -MinWords (Get-PredictionMinWords) -Kind 'Prediction'
        $r.Ok | Should -BeTrue
        $r.Sections['PREDICTION'] | Should -Match 'memory falls because word1 '
        @($r.Sections.Keys) | Should -Be @('PREDICTION')
        (Read-AnswerFile -Path $p -MinWords (Get-PredictionMinWords)).Ok | Should -BeTrue
        ($script:sh.Seen[1] | ConvertFrom-Json).question.error | Should -Match '30'
        ($script:sh.Seen[1] | ConvertFrom-Json).question.parts[0].value | Should -Be 'too short'
    }
    It 'shows the saved draft again when the page is refreshed, without redrawing the open page' {
        $p = Join-Path $TestDrive 'draft2.txt'; New-AnswerTemplate -Kind Prediction -Path $p
        Start-Page; $t = $global:CSE216Page
        $t.Question = [ordered]@{ kind = 'answers'; parts = @([ordered]@{ key = 'PREDICTION'; label = 'x'; min = 30; value = '' }) }
        Update-PageState 'ask'; $rev = $t.Rev
        $t.Draft = (@{ PREDICTION = 'half an answer' } | ConvertTo-Json)
        Save-PageDraft -Path $p -Kind Prediction
        $s = $t.State | ConvertFrom-Json
        $s.rev | Should -Be $rev
        @($s.question.parts)[0].value | Should -Be 'half an answer'
    }
    It 'notices a closed page after 90 seconds, but not a hidden tab or a page that never opened' {
        Start-Page; $t = $global:CSE216Page; $t.Opened = $true
        $t.LastSeen = [DateTime]::UtcNow.AddSeconds(-70); Test-PageLost | Should -BeFalse
        $t.LastSeen = [DateTime]::UtcNow.AddSeconds(-95); Test-PageLost | Should -BeTrue
        $t.LastSeen = [DateTime]::MinValue; Test-PageLost | Should -BeFalse
    }
    It 'opens a closed page again, once for each question' {
        Mock Open-PageInBrowser { }; Mock Show-AppWindow { $true }
        $script:ticks = 0
        Mock Test-TextKey { $script:ticks++; if ($script:ticks -ge 4) { $global:CSE216Page.Answer = 'OK' }; return $false }
        Start-Page; $t = $global:CSE216Page; $t.Opened = $true; $t.LastSeen = [DateTime]::UtcNow.AddSeconds(-95)
        Request-PageAnswer ([ordered]@{ kind = 'choice'; label = ''; options = @() }) | Should -Be 'OK'
        Should -Invoke Open-PageInBrowser -Times 1 -Exactly
    }
    It 'saves a draft while the student types' {
        $p = Join-Path $TestDrive 'draft.txt'; New-AnswerTemplate -Kind Prediction -Path $p
        Start-Page; $global:CSE216Page.Draft = (@{ PREDICTION = 'half an answer' } | ConvertTo-Json)
        Save-PageDraft -Path $p -Kind Prediction
        (Read-AnswerFile -Path $p -MinWords (Get-PredictionMinWords)).Sections['PREDICTION'] | Should -Be 'half an answer'
    }
    It 'closes the page before a benchmark' {
        Start-Page; Mock Start-Sleep { }
        Mock Invoke-Geekbench { $script:open = Test-PageRunning; "https://browser.geekbench.com/v6/cpu/201`n Single-Core Score 1000`n Multi-Core Score 4000" }
        $f = Join-Path $TestDrive 'bench'; New-Item -ItemType Directory -Force "$f\data" | Out-Null
        Mock Set-StageComplete { }
        $null = Invoke-BenchStage -Stage After -Folder $f
        $script:open | Should -BeFalse
    }
    It 'asks for all scores after the last run, on one screen' {
        Mock Invoke-GeekbenchRun { $script:runs++; [pscustomobject]@{ Index = $Index; Url = "https://browser.geekbench.com/v6/cpu/5$Index"; ClaimUrl = $null; Single = $null; Multi = $null; Utc = 'x' } }
        Mock Read-GeekbenchScores { $script:runsWhenAsked = $script:runs; foreach ($x in $Runs) { $x.Single = 1000; $x.Multi = 4000 } }
        Mock Start-Sleep { }; Mock Set-StageComplete { }; $script:runs = 0
        $f = Join-Path $TestDrive 'bench2'; New-Item -ItemType Directory -Force "$f\data" | Out-Null
        $r = Invoke-BenchStage -Stage Before -Folder $f
        $script:runsWhenAsked | Should -Be 2; $r.Links.Count | Should -Be 2
        Should -Invoke Read-GeekbenchScores -Times 1 -Exactly
    }
    It 'stores the scores typed on the page, and asks again after a wrong one (<Stage>)' -TestCases @(@{ Stage = 'Before'; N = 2 }, @{ Stage = 'After'; N = 1 }) {
        Mock Invoke-GeekbenchRun { [pscustomobject]@{ Index = $Index; Url = "https://browser.geekbench.com/v6/cpu/5$Index"; ClaimUrl = $null; Single = $null; Multi = $null; Utc = 'x' } }
        Mock Start-Sleep { }; Mock Set-StageComplete { }; $script:asked = @()
        Mock Request-PageAnswer {
            $script:asked += , $Question
            if ($script:asked.Count -eq 1) { return '{"s1":"abc","m1":"7250","s2":"2610","m2":"7300"}' }
            return '{"s1":"2600","m1":" 7250 ","s2":"2610","m2":"7300"}'
        }
        $f = Join-Path $TestDrive "bench3$Stage"; New-Item -ItemType Directory -Force "$f\data" | Out-Null
        $r = Invoke-BenchStage -Stage $Stage -Folder $f
        $script:asked.Count | Should -Be 2; @($script:asked[0]['items']).Count | Should -Be $N; $script:asked[1]['error'] | Should -Match 'numbers only'
        $r.LinkMissing | Should -BeFalse
        $j = Get-Content -Raw "$f\data\bench-$($Stage.ToLowerInvariant()).json" | ConvertFrom-Json
        @($j.runs).Count | Should -Be $N; $j.runs[0].single | Should -Be 2600; $j.runs[0].multi | Should -Be 7250; $j.runs[0].scoresTyped | Should -BeTrue
        if ($N -eq 2) { $j.runs[1].single | Should -Be 2610; $j.runs[1].multi | Should -Be 7300 }
    }
    It 'is off for automatic tests and for single steps' {
        $env:CSE216_TEST_ANSWERS = 'x'; Test-PageMode | Should -BeFalse; $env:CSE216_TEST_ANSWERS = $null
        $env:CSE216_PAGE = $null; Test-PageMode | Should -BeFalse
    }
}

Describe 'Bringing a window forward' {
    It 'gives up quietly when the window to bring forward does not exist' { Show-AppWindow { $_.ProcessName -eq 'no-such-app' } -Seconds 1 | Should -BeFalse }
}
