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
    It 'OneDrive tagged Keep; HP Smart tagged KeepIfPrinter; Discord untagged' {
        Mock Get-RunEntries { @(
                [pscustomobject]@{ Name = 'OneDrive'; Command = '"C:\Users\x\AppData\Local\Microsoft\OneDrive\OneDrive.exe" /background'; Approval = $null },
                [pscustomobject]@{ Name = 'Discord'; Command = 'C:\Users\x\AppData\Local\Discord\Update.exe --processStart Discord.exe'; Approval = $null }) }
        Mock Get-FilePublisher { param($Path) if ($Path -match 'OneDrive') { 'Microsoft Corporation' } else { 'Discord Inc.' } }
        Mock Get-PackagedStartupDefs { @([pscustomobject]@{ PackageFamilyName = 'AD2F1837.HPPrinterControl_v10z8vjag6ke6'; TaskId = 'HPSmart'; DisplayName = 'HP Smart'; Publisher = 'HP Inc.'; ManifestEnabled = $true }) }
        $all = Get-TaskManagerStartupItems
        ($all | Where-Object Name -eq 'OneDrive').Tag | Should -Be 'Keep'
        ($all | Where-Object Name -eq 'HP Smart').Tag | Should -Be 'KeepIfPrinter'
        ($all | Where-Object Name -eq 'Discord').Tag | Should -Be 'None'
    }
    It 'Teams and Edge are suggested to turn off, although Microsoft makes them' {
        Get-StartupTag -Name 'Microsoft Teams' -Publisher 'Microsoft Corporation' | Should -Be 'Suggest'
        Get-StartupTag -Name 'MicrosoftEdgeAutoLaunch_0A1B2C' -Publisher 'Microsoft Corporation' | Should -Be 'Suggest'
        Get-StartupTag -Name 'SecurityHealth' -Publisher 'Microsoft Corporation' | Should -Be 'Keep'
    }
    It 'security vendor is Keep' {
        Get-StartupTag -Name 'ESET GUI' -Publisher 'ESET, spol. s r.o.' | Should -Be 'Keep'
        Get-StartupTag -Name 'Realtek HD Audio' -Publisher 'Realtek Semiconductor' | Should -Be 'Keep'
        Get-StartupTag -Name 'Amdocs thing' -Publisher 'Amdocs' | Should -Be 'None'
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
