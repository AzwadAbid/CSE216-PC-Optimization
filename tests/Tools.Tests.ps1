BeforeAll {
    . "$PSScriptRoot\..\lib\State.ps1"
    . "$PSScriptRoot\..\lib\Tools.ps1"
    function New-TempToolCopy {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force (Join-Path $root 'win11debloat\Scripts') | Out-Null
        $f = Join-Path $root 'win11debloat\Scripts\a.ps1'
        Set-Content -Path $f -Value 'Write-Output 1' -Encoding ASCII
        $h = (Get-FileHash $f -Algorithm SHA256).Hash
        $m = Join-Path $root 'manifest.sha256'
        Set-Content -Path $m -Value "$h  win11debloat/Scripts/a.ps1" -Encoding ASCII
        $script:lastRoot = $root; $script:lastManifest = $m
        return $f
    }
}

Describe 'Manifest' {
    It 'the shipped manifest pins Geekbench 6.7.1 and Win11Debloat.ps1' {
        $m = Read-ToolManifest -Manifest (Join-Path $PSScriptRoot '..\configs\manifest.sha256')
        $m.Keys | Should -Contain 'geekbench/Geekbench-6.7.1-WindowsSetup.exe'
        $m.Keys | Should -Contain 'win11debloat/Win11Debloat.ps1'
        $m['win11debloat/Win11Debloat.ps1'] | Should -Match '^[0-9A-F]{64}$'
    }
    It 'params file names the same commit as Tools.ps1' {
        $j = Get-Content -Raw (Join-Path $PSScriptRoot '..\configs\win11debloat-params.json') | ConvertFrom-Json
        $j.commit | Should -Be $script:Win11DebloatCommit
        $j.parameters | Should -Not -Contain '-CreateRestorePoint'
        $j.parameters | Should -Not -Contain '-RunDefaults'
    }
}

Describe 'Assert-ToolHash' {
    It 'passes for an unchanged file' {
        $p = New-TempToolCopy
        { Assert-ToolHash $p -ToolsRoot $script:lastRoot -Manifest $script:lastManifest } | Should -Not -Throw
    }
    It 'Assert-ToolHash throws when a byte changes' {
        $p = New-TempToolCopy; Add-Content $p 'x'
        { Assert-ToolHash $p -ToolsRoot $script:lastRoot -Manifest $script:lastManifest } | Should -Throw -ErrorId ToolHashMismatch
    }
    It 'throws for a file that is not in the manifest' {
        $p = New-TempToolCopy
        $q = Join-Path (Split-Path $p) 'extra.ps1'; Set-Content $q 'x'
        { Assert-ToolHash $q -ToolsRoot $script:lastRoot -Manifest $script:lastManifest } | Should -Throw -ErrorId ToolHashMismatch
    }
    It 'tree check fails when an unlisted script is added' {
        $p = New-TempToolCopy
        Set-Content (Join-Path (Split-Path $p) 'planted.ps1') 'x'
        { Assert-ToolTree -Name Win11Debloat -ToolsRoot $script:lastRoot -Manifest $script:lastManifest } | Should -Throw -ErrorId ToolHashMismatch
    }
    It 'tree check passes for an intact tree' {
        $null = New-TempToolCopy
        { Assert-ToolTree -Name Win11Debloat -ToolsRoot $script:lastRoot -Manifest $script:lastManifest } | Should -Not -Throw
    }
}

Describe 'Get-ToolsFolder' {
    It 'tools folder ACL has only Administrators and SYSTEM' {
        $f = Get-ToolsFolder -Root (Join-Path $TestDrive 'pd')
        $sids = (Get-Acl $f).Access | ForEach-Object { $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } | Sort-Object -Unique
        $sids | Should -Be @('S-1-5-18', 'S-1-5-32-544')
        (Get-Acl $f).AreAccessRulesProtected | Should -BeTrue
    }
}

Describe 'Get-ReleaseInfo' {
    It 'falls back to dev when release.json is missing' {
        $r = Get-ReleaseInfo -Path (Join-Path $TestDrive 'nope.json')
        $r.Tag | Should -Be 'dev'
    }
    It 'reads tag and commit' {
        $p = Join-Path $TestDrive 'release.json'
        '{"tag":"v2026-autumn","commit":"abcdef1234567"}' | Set-Content $p
        $r = Get-ReleaseInfo -Path $p
        $r.Tag | Should -Be 'v2026-autumn'; $r.Commit | Should -Be 'abcdef1234567'
    }
}
