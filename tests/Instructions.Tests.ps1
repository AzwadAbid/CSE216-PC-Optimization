# The instructions on the phone (PDF), on the PC (HTML) and in the page must match what the scripts really show.
BeforeAll {
    . "$PSScriptRoot\..\lib\Step.ps1"
    $script:root = Split-Path $PSScriptRoot -Parent
    $script:guide = Get-Content -Raw -Encoding UTF8 "$script:root\INSTRUCTIONS.html"
}

Describe 'Instructions' {
    It 'names only buttons that exist' {
        $code = (Get-ChildItem "$script:root\steps", "$script:root\lib", "$script:root\page" -File | ForEach-Object { Get-Content -Raw -Encoding UTF8 $_.FullName }) -join "`n"
        $b = @([regex]::Matches($script:guide, '<span class="b">([^<]+)</span>') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
        $b.Count | Should -BeGreaterThan 6
        foreach ($x in $b) { $code.Contains("'$x'") | Should -BeTrue -Because "'$x' is in the instructions" }
    }
    It 'has the same deadline as the README and loads nothing from the internet' {
        $script:guide | Should -Match '10 December 2026, 23:59'
        Get-Content -Raw "$script:root\README.md" | Should -Match '10 December 2026, 23:59'
        $script:guide | Should -Not -Match '(src|href)\s*=|@import|url\(|<script'
    }
    It 'is a small PDF with phone-sized pages' {
        $f = Get-Item "$script:root\INSTRUCTIONS.pdf"
        $f.Length | Should -BeLessThan 300KB
        $t = [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($f.FullName))
        $w = @([regex]::Matches($t, '/MediaBox\s*\[\s*0\s+0\s+([0-9.]+)') | ForEach-Object { [double]$_.Groups[1].Value })
        $w.Count | Should -BeGreaterThan 0
        $w.Count | Should -BeLessOrEqual 8
        ($w | Measure-Object -Maximum).Maximum | Should -BeLessThan 330
    }
    It 'is shown inside the page' {
        Start-Page
        try {
            $c = New-Object Net.WebClient; $c.Encoding = [Text.Encoding]::UTF8
            $h = $c.DownloadString("http://127.0.0.1:$($global:CSE216Page.Port)/")
            $h | Should -Match 'id="g6"'
            $h | Should -Not -Match '<!--INSTRUCTIONS-->'
        } finally { Stop-Page }
    }
}
