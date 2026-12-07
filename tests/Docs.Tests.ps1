BeforeAll {
    $script:root = Resolve-Path "$PSScriptRoot\.."
    function Get-ReadmePdfPages {
        # Markdown -> HTML (PowerShell 7 ConvertFrom-Markdown) -> PDF (headless Edge), A4, 11 pt, 2 cm margins.
        $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
        $pwsh = Get-Command pwsh -ErrorAction SilentlyContinue
        if (-not $edge -or -not $pwsh) { return $null }
        $dir = Join-Path $env:TEMP ('cse216-docs-' + [guid]::NewGuid().ToString('N')); New-Item -ItemType Directory $dir | Out-Null
        $body = & $pwsh.Source -NoProfile -Command "(ConvertFrom-Markdown -Path '$script:root\README.md').Html"
        $css = '@page{size:A4;margin:2cm}body{font-family:"Times New Roman",serif;font-size:11pt;line-height:1.25}pre{font-size:9pt;white-space:pre-wrap}img{max-width:100%}h1{font-size:17pt}h2{font-size:13pt}'
        $html = "<!DOCTYPE html><html><head><meta charset='utf-8'><base href='file:///$(([string]$script:root).Replace([char]92, [char]47))/'><style>$css</style></head><body>$($body -join "`n")</body></html>"
        [IO.File]::WriteAllText("$dir\r.html", $html, (New-Object Text.UTF8Encoding $false))
        & $edge --headless=new --disable-gpu --no-pdf-header-footer "--print-to-pdf=$dir\r.pdf" "file:///$($dir.Replace([char]92, [char]47))/r.html" 2>$null | Out-Null
        for ($i = 0; $i -lt 30 -and -not (Test-Path "$dir\r.pdf"); $i++) { Start-Sleep -Milliseconds 500 }
        $raw = [IO.File]::ReadAllText("$dir\r.pdf", [Text.Encoding]::GetEncoding(28591))
        return ([regex]::Matches($raw, '/Type\s*/Page(?!s)')).Count
    }
}

Describe 'README' {
    It 'core path is at most 2 A4 pages' {
        $n = Get-ReadmePdfPages
        if ($null -eq $n) { Set-ItResult -Skipped -Because 'needs Edge and PowerShell 7'; return }
        $n | Should -BeGreaterThan 0
        $n | Should -BeLessOrEqual 2
    }
    It 'lists every system change the script makes' {
        $r = Get-Content (Join-Path $script:root 'README.md') -Raw
        'System Protection', 'restore-point storage', 'throttle', 'Restarts the PC', 'Geekbench' | ForEach-Object { $r | Should -Match $_ }
    }
    It 'has Path A and every Path B line from the spec' {
        $r = Get-Content (Join-Path $script:root 'README.md') -Raw
        $r | Should -Match ([regex]::Escape('powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Run-Assignment.ps1'))
        foreach ($l in '.\steps\00-check.ps1', '.\steps\01-restore-point.ps1', '.\steps\02-measure.ps1 -Stage Before', '.\steps\03-benchmark.ps1 -Stage Before', '.\steps\04-debloat.ps1', '.\steps\05-startup.ps1', '.\steps\06-optional.ps1', '.\steps\07-predict.ps1', '.\steps\02-measure.ps1 -Stage After', '.\steps\03-benchmark.ps1 -Stage After', '.\steps\08-report.ps1') {
            $r | Should -Match ([regex]::Escape($l))
        }
    }
    It 'the diagram image exists' { Test-Path (Join-Path $script:root 'docs\README-diagram.png') | Should -BeTrue }
}

Describe 'RUBRIC' {
    It 'totals 10 and shows only /10' {
        $t = Get-Content (Join-Path $script:root 'RUBRIC.md') -Raw
        $rows = [regex]::Matches($t, '(?m)^\| (1a|1b|1c|1d|[2-6]) \|[^|]*\| ([0-9.]+) \|')
        ($rows | ForEach-Object { [double]$_.Groups[2].Value } | Measure-Object -Sum).Sum | Should -Be 10
        $t | Should -Not -Match '/100|/ 100|out of 100|/5\b|out of 5'
    }
}

Describe 'Timings' {
    It 'scripts and documents all state the same timings as the code' {
        . (Join-Path $script:root 'lib\Measure.ps1')
        $script:BootWindowSeconds | Should -Be 300
        $hits = Get-ChildItem (Join-Path $script:root 'steps'), (Join-Path $script:root 'lib'), $script:root -File | Where-Object Extension -in '.ps1', '.md' |
            Select-String -Pattern '8 minutes|eight minutes|10 minutes|10:00 max|3 x 60|of 60 seconds|2-minute cool|gap between your two runs'
        $hits | Should -BeNullOrEmpty
        Get-Content (Join-Path $script:root 'RUBRIC.md') -Raw | Should -Match '1 valid link'
    }
}

Describe 'All documents' {
    It 'no doc suggests disabling Defender or Smart App Control' {
        $hits = Get-ChildItem $script:root -Filter *.md -Recurse | Select-String -Pattern '(disable|turn off|turning off).{0,30}(Defender|Smart App Control)' |
            Where-Object { $_.Line -notmatch '\b(not|never|Not|Never|Do not)\b' }
        $hits | Should -BeNullOrEmpty
    }
    It 'Linux setup says it was not tested, and the README names it' {
        Get-Content (Join-Path $script:root 'LINUX-SETUP.md') -Raw | Should -Match 'not been tested on a real Linux PC'
        Get-Content (Join-Path $script:root 'README.md') -Raw | Should -Match 'LINUX-SETUP\.md'
    }
    It 'Mac setup says it was not tested on a real Mac' { Get-Content (Join-Path $script:root 'MAC-SETUP.md') -Raw | Should -Match 'not been tested on a real Mac' }
}
