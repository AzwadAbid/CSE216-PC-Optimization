BeforeAll {
    . "$PSScriptRoot\..\lib\State.ps1"
    . "$PSScriptRoot\..\lib\Checks.ps1"
    function Set-AllGood {
        Mock Get-LanguageMode { 'FullLanguage' }
        Mock Test-IsAdmin { $true }
        Mock Get-UserMatch { [pscustomobject]@{ Elevated = 'PC\rafiq'; LoggedOn = 'PC\rafiq' } }
        Mock Test-SMode { $false }
        Mock Get-ManagementState { 'None' }
        Mock Get-PowerState { 'AC' }
        Mock Get-FreeSpaceGB { 50 }
    }
    function Get-Item2($name) { Get-EligibilityReport | Where-Object Name -eq $name }
}

Describe 'Get-EligibilityReport' {
    BeforeEach { Set-AllGood; Mock Test-Path { $false } -ParameterFilter { $Path -like 'HKLM:*' } }
    It 'all OK on a good PC' { (Get-EligibilityReport | Where-Object Result -ne 'OK') | Should -BeNullOrEmpty }
    It 'STOP when language mode is constrained' {
        Mock Get-LanguageMode { 'ConstrainedLanguage' }
        (Get-Item2 'PowerShell mode').Result | Should -Be 'STOP'
    }
    It 'STOP when not admin' { Mock Test-IsAdmin { $false }; (Get-Item2 'Running as administrator').Result | Should -Be 'STOP' }
    It 'STOP when the elevated user is not the logged-on user' {
        Mock Get-UserMatch { [pscustomobject]@{ Elevated = 'PC\admin'; LoggedOn = 'PC\rafiq' } }
        (Get-Item2 'Same user').Result | Should -Be 'STOP'
    }
    It 'STOP in S mode' { Mock Test-SMode { $true }; (Get-Item2 'Not in S mode').Result | Should -Be 'STOP' }
    It 'workplace-registered is NOTE, MDM is STOP, domain is STOP' {
        Mock Get-ManagementState { 'Workplace' }; (Get-Item2 'Personal PC').Result | Should -Be 'NOTE'
        Mock Get-ManagementState { 'Mdm' }; (Get-Item2 'Personal PC').Result | Should -Be 'STOP'
        Mock Get-ManagementState { 'Domain' }; (Get-Item2 'Personal PC').Result | Should -Be 'STOP'
    }
    It 'STOP on battery, OK with no battery' {
        Mock Get-PowerState { 'Battery' }; (Get-Item2 'Plugged in').Result | Should -Be 'STOP'
        Mock Get-PowerState { 'NoBattery' }; (Get-Item2 'Plugged in').Result | Should -Be 'OK'
    }
    It 'ignores PendingFileRenameOperations' {
        Mock Get-ItemProperty { @{ PendingFileRenameOperations = 'x' } }
        (Get-Item2 'No restart waiting').Result | Should -Be 'OK'
    }
    It 'STOP when Windows Update needs a restart' {
        Mock Test-Path { $true } -ParameterFilter { $Path -like '*RebootRequired' }
        (Get-Item2 'No restart waiting').Result | Should -Be 'STOP'
    }
    It 'STOP below 5 GB free' { Mock Get-FreeSpaceGB { 4.9 }; (Get-Item2 'Free disk space').Result | Should -Be 'STOP' }
}

Describe 'Get-BitLockerState' {
    It 'BitLocker waiting for activation is reported as such' {
        Mock Get-CimInstance { [pscustomobject]@{ DriveLetter = $env:SystemDrive; ProtectionStatus = 0; ConversionStatus = 1 } } -ParameterFilter { $ClassName -eq 'Win32_EncryptableVolume' }
        Get-BitLockerState | Should -Be 'WaitingForActivation'
    }
    It 'On when protection is on' {
        Mock Get-CimInstance { [pscustomobject]@{ DriveLetter = $env:SystemDrive; ProtectionStatus = 1; ConversionStatus = 1 } } -ParameterFilter { $ClassName -eq 'Win32_EncryptableVolume' }
        Get-BitLockerState | Should -Be 'On'
    }
    It 'Off when decrypted' {
        Mock Get-CimInstance { [pscustomobject]@{ DriveLetter = $env:SystemDrive; ProtectionStatus = 0; ConversionStatus = 0 } } -ParameterFilter { $ClassName -eq 'Win32_EncryptableVolume' }
        Get-BitLockerState | Should -Be 'Off'
    }
    It 'Unknown when the class cannot be read' {
        Mock Get-CimInstance { throw 'no class' } -ParameterFilter { $ClassName -eq 'Win32_EncryptableVolume' }
        Get-BitLockerState | Should -Be 'Unknown'
    }
}

Describe 'Get-PcProfile' {
    It 'returns the documented fields' {
        $p = Get-PcProfile
        foreach ($k in 'IsVM', 'IsLaptop', 'RamGB', 'Arch', 'OsName', 'OsBuild', 'OsUbr') { $p.PSObject.Properties.Name | Should -Contain $k }
        $p.RamGB | Should -BeGreaterThan 0
    }
}

Describe 'Working folder with a non-ASCII profile path' {
    It 'works when USERPROFILE has spaces and Bangla' {
        $old = $env:USERPROFILE
        try {
            $bn = -join ([char[]](0x09B0, 0x09AB, 0x09BF, 0x0995))
            $env:USERPROFILE = Join-Path $TestDrive "$bn Ahmed"
            Get-WorkingFolder 2210345 | Should -BeLike "*$bn Ahmed\CSE216\2210345_CSE216"
        } finally { $env:USERPROFILE = $old }
    }
}
