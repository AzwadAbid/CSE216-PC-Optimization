BeforeAll {
    . "$PSScriptRoot\..\lib\Startup.ps1"
    function Set-NoSources {
        Mock Get-RunEntries { @() }
        Mock Get-StartupFolderEntries { @() }
        Mock Get-PackagedStartupDefs { @() }
        Mock Get-PackagedTaskState { $null }
    }
}

Describe 'Get-TaskManagerStartupItems' {
    BeforeEach { Set-NoSources }
    It 'packaged Spotify disabled in Task Manager is reported disabled' {
        Mock Get-PackagedStartupDefs { @([pscustomobject]@{ PackageFamilyName = 'SpotifyAB.SpotifyMusic_zpdnekdrzrea0'; TaskId = 'Spotify'; DisplayName = 'Spotify'; Publisher = 'Spotify AB'; ManifestEnabled = $true }) }
        Mock Get-PackagedTaskState { 1 }
        $i = Get-TaskManagerStartupItems | Where-Object Name -eq 'Spotify'
        $i.Enabled | Should -BeFalse
        $i.Source | Should -Be 'Packaged'
    }
    It 'packaged task enabled by the user (State 2) is enabled' {
        Mock Get-PackagedStartupDefs { @([pscustomobject]@{ PackageFamilyName = 'X_1'; TaskId = 'T'; DisplayName = 'WhatsApp'; Publisher = 'WhatsApp Inc.'; ManifestEnabled = $false }) }
        Mock Get-PackagedTaskState { 2 }
        (Get-TaskManagerStartupItems | Where-Object Name -eq 'WhatsApp').Enabled | Should -BeTrue
    }
    It 'packaged task with no state uses the manifest default' {
        Mock Get-PackagedStartupDefs { @([pscustomobject]@{ PackageFamilyName = 'X_1'; TaskId = 'T'; DisplayName = 'Teams'; Publisher = 'Microsoft Corporation'; ManifestEnabled = $true }) }
        (Get-TaskManagerStartupItems | Where-Object Name -eq 'Teams').Enabled | Should -BeTrue
    }
    It 'StartupApproved 03 means disabled' {
        Mock Get-RunEntries { @([pscustomobject]@{ Name = 'Steam'; Command = '"C:\Program Files (x86)\Steam\steam.exe" -silent'; Approval = [byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0) }) }
        Mock Get-FilePublisher { 'Valve' }
        $i = Get-TaskManagerStartupItems | Where-Object Name -eq 'Steam'
        $i.Enabled | Should -BeFalse
        $i.Source | Should -Be 'Run'
    }
    It 'StartupApproved 02 or missing means enabled' {
        Mock Get-RunEntries { @(
                [pscustomobject]@{ Name = 'A'; Command = 'C:\a.exe'; Approval = [byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0) },
                [pscustomobject]@{ Name = 'B'; Command = 'C:\b.exe'; Approval = $null }) }
        Mock Get-FilePublisher { 'Someone' }
        @(Get-TaskManagerStartupItems | Where-Object Enabled).Count | Should -Be 2
    }
    It 'advises <advice> for <name>' -TestCases @(
        @{ name = 'Discord'; publisher = 'Discord Inc.'; advice = 'Turn off' }, @{ name = 'Microsoft Teams'; publisher = 'Microsoft Corporation'; advice = 'Turn off' },
        @{ name = 'MicrosoftEdgeAutoLaunch_0A1B2C'; publisher = 'Microsoft Corporation'; advice = 'Turn off' }, @{ name = 'Amdocs thing'; publisher = 'Amdocs'; advice = 'Turn off' },
        @{ name = 'OneDrive'; publisher = 'Microsoft Corporation'; advice = 'Turn off; open it to sync your files' }, @{ name = 'GoogleDriveFS'; publisher = 'Google LLC'; advice = 'Turn off; open it to sync your files' },
        @{ name = 'Realtek HD Audio'; publisher = 'Realtek Semiconductor'; advice = 'Turn off; on again if something stops' }, @{ name = 'HP Smart'; publisher = 'HP Inc.'; advice = 'Turn off; on again if something stops' },
        @{ name = 'Lenovo Vantage'; publisher = 'Lenovo'; advice = 'Turn off; on again if something stops' }, @{ name = 'Avira'; publisher = 'Avira Operations'; advice = 'Leave on: security' },
        @{ name = 'SecurityHealth'; publisher = 'Microsoft Corporation'; advice = 'Leave on: security' }, @{ name = 'ESET GUI'; publisher = 'ESET, spol. s r.o.'; advice = 'Leave on: security' }) {
        param($name, $publisher, $advice)
        Get-StartupAdvice (Get-StartupTag -Name $name -Publisher $publisher) | Should -Be $advice
    }
    It 'no student text still says that turning nothing off is fine' {
        $r = Split-Path $PSScriptRoot
        Get-ChildItem "$r\steps", "$r\lib", "$r\page", "$r\README.md", "$r\INSTRUCTIONS.html" -File | Select-String -Pattern 'nothing off is|Disabling nothing is|do not need at startup' | Should -BeNullOrEmpty
        foreach ($f in 'steps\startup.ps1', 'INSTRUCTIONS.html') { Get-Content -Raw "$r\$f" | Should -Match 'as many apps as you can[\s\S]*stay on the PC|stay on the PC[\s\S]*as many apps as you can' }
    }
}

Describe 'Get-ExePathFromCommand' {
    It 'quoted path' { Get-ExePathFromCommand '"C:\Program Files\App\app.exe" -x' | Should -Be 'C:\Program Files\App\app.exe' }
    It 'unquoted path with args' { Get-ExePathFromCommand 'C:\Tools\run.exe --quiet' | Should -Be 'C:\Tools\run.exe' }
    It 'expands environment variables' { Get-ExePathFromCommand '%windir%\system32\x.exe' | Should -Be (Join-Path $env:windir 'system32\x.exe') }
}

Describe 'Compare-StartupItems' {
    It 'lists items whose state changed' {
        $b = @([pscustomobject]@{ Key = 'Run|Steam'; Name = 'Steam'; Enabled = $true }, [pscustomobject]@{ Key = 'Run|A'; Name = 'A'; Enabled = $true })
        $a = @([pscustomobject]@{ Key = 'Run|Steam'; Name = 'Steam'; Enabled = $false }, [pscustomobject]@{ Key = 'Run|A'; Name = 'A'; Enabled = $true })
        $c = Compare-StartupItems -Before $b -After $a
        @($c).Count | Should -Be 1
        $c[0].Name | Should -Be 'Steam'
        $c[0].Change | Should -Be 'disabled'
    }
}
