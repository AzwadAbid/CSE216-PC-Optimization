BeforeAll {
    . "$PSScriptRoot\..\lib\Ui.ps1"
    . "$PSScriptRoot\..\lib\Answers.ps1"
    function Get-Words([int]$n) { return ((1..$n | ForEach-Object { "word$_" }) -join ' ') }
}

Describe 'Answer templates' {
    It 'template alone fails the check' {
        $p = Join-Path $TestDrive 'prediction.txt'
        New-AnswerTemplate -Kind Prediction -Path $p
        (Read-AnswerFile -Path $p -MinWords @{ PREDICTION = 30 }).Ok | Should -BeFalse
    }
    It 'prediction template has the marker and the question as # lines' {
        $p = Join-Path $TestDrive 'p2.txt'
        New-AnswerTemplate -Kind Prediction -Path $p
        $t = Get-Content -Raw $p
        $t | Should -Match '(?m)^### PREDICTION ###\s*$'
        $t | Should -Match '(?m)^# Which headline metric will change most'
    }
    It 'reflection template has all six markers in order' {
        $p = Join-Path $TestDrive 'r.txt'
        New-AnswerTemplate -Kind Reflection -Path $p
        $m = [regex]::Matches((Get-Content -Raw $p), '(?m)^### ([A-Z0-9-]+) ###') | ForEach-Object { $_.Groups[1].Value }
        $m | Should -Be @('STARTUP', 'OPTIONAL', 'SHARED-PC', 'Q1', 'Q2', 'Q3')
    }
    It 'the answer check lists sections in the template order' {
        @((Get-ReflectionMinWords).Keys) | Should -Be @('STARTUP', 'OPTIONAL', 'SHARED-PC', 'Q1', 'Q2', 'Q3')
        $p = Join-Path $TestDrive 'order.txt'
        New-AnswerTemplate -Kind Reflection -Path $p
        $r = Read-AnswerFile $p (Get-ReflectionMinWords)
        $names = @($r.Problems | ForEach-Object { if ($_ -match '### ([A-Z0-9-]+) ###') { $Matches[1] } })
        $names | Should -Be @('STARTUP', 'OPTIONAL', 'SHARED-PC', 'Q1', 'Q2', 'Q3')
    }
    It 'a filled prediction passes' {
        $p = Join-Path $TestDrive 'p3.txt'
        New-AnswerTemplate -Kind Prediction -Path $p
        Add-Content -Path $p -Value (Get-Words 35) -Encoding UTF8
        $r = Read-AnswerFile -Path $p -MinWords @{ PREDICTION = 30 }
        $r.Ok | Should -BeTrue
        $r.Sections.PREDICTION | Should -Match 'word35'
    }
    It 'missing marker is reported by name' {
        $p = Join-Path $TestDrive 'r2.txt'
        $body = "### STARTUP ###`n$(Get-Words 41)`n### OPTIONAL ###`nnone`n### SHARED-PC ###`nno`n### Q1 ###`n$(Get-Words 41)`n### Q3 ###`n$(Get-Words 41)`n"
        [IO.File]::WriteAllText($p, $body, (New-Object Text.UTF8Encoding $false))
        $r = Read-AnswerFile -Path $p -MinWords (Get-ReflectionMinWords)
        $r.Ok | Should -BeFalse
        $r.Problems | Should -Contain 'Section ### Q2 ### is missing'
    }
    It 'short section is reported with its word count' {
        $p = Join-Path $TestDrive 'r3.txt'
        $body = "### STARTUP ###`n$(Get-Words 10)`n### OPTIONAL ###`nnone`n### SHARED-PC ###`nno`n### Q1 ###`n$(Get-Words 41)`n### Q2 ###`n$(Get-Words 41)`n### Q3 ###`n$(Get-Words 41)`n"
        [IO.File]::WriteAllText($p, $body, (New-Object Text.UTF8Encoding $false))
        $r = Read-AnswerFile -Path $p -MinWords (Get-ReflectionMinWords)
        ($r.Problems -join ' ') | Should -Match 'STARTUP.*10 words.*40'
    }
    It 'reads UTF-8 without BOM incl. Bangla' {
        $p = Join-Path $TestDrive 'bn.txt'
        $bn = -join ([char[]](0x0986, 0x09AE, 0x09BF))
        [IO.File]::WriteAllText($p, "### PREDICTION ###`n$bn RAM will drop", (New-Object Text.UTF8Encoding $false))
        (Read-AnswerFile -Path $p -MinWords @{ PREDICTION = 1 }).Sections.PREDICTION | Should -Match $bn
    }
    It 'reads UTF-8 with BOM' {
        $p = Join-Path $TestDrive 'bom.txt'
        [IO.File]::WriteAllText($p, "### PREDICTION ###`nhello there", (New-Object Text.UTF8Encoding $true))
        (Read-AnswerFile -Path $p -MinWords @{ PREDICTION = 2 }).Ok | Should -BeTrue
    }
}

Describe 'Get-OptionalTweakList' {
    It 'exact order on a desktop' {
        (Get-OptionalTweakList -IsLaptop:$false).Id | Should -Be @('animations', 'transparency', 'searchIndexing', 'sysMain', 'pauseUpdates', 'ultimatePlan')
    }
    It 'laptop does not see Ultimate Performance' {
        (Get-OptionalTweakList -IsLaptop:$true).Id | Should -Not -Contain 'ultimatePlan'
    }
    It 'animations default text' {
        ((Get-OptionalTweakList -IsLaptop:$true) | Where-Object Id -eq 'animations').Default | Should -Be 'Animations stay ON unless you choose this.'
    }
    It 'never offers Defender, VBS or Edge removal' {
        ((Get-OptionalTweakList -IsLaptop:$false) | ForEach-Object { $_.Title }) -join ' ' | Should -Not -Match 'Defender|Memory Integrity|VBS|Edge'
    }
}
