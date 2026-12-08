BeforeAll {
    . "$PSScriptRoot\..\lib\State.ps1"
    . "$PSScriptRoot\..\lib\Ui.ps1"
    . "$PSScriptRoot\..\lib\Tools.ps1"
    . "$PSScriptRoot\..\lib\Debloat.ps1"
    $script:paramsPath = Join-Path $PSScriptRoot '..\configs\win11debloat-params.json'
    $script:params = Get-Content -Raw $script:paramsPath | ConvertFrom-Json
    Mock Get-BootInfo { [pscustomobject]@{ bootId = 'seq:1'; bootSeq = 1; lastBootUtc = '2026-12-06T00:00:00Z'; uptimeSeconds = 10 } }
    function New-TestFolder {
        $p = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '\2210345_CSE216')
        New-Item -ItemType Directory -Force $p | Out-Null
        return $p
    }
    function Set-DebloatMocks {
        Mock Write-Host { }
        Mock Read-TypedAnswer { 'YES' }
        Mock Assert-ToolHash { }
        Mock Assert-ToolTree { }
        Mock Get-InstalledAppNames { @('Microsoft.BingNews', 'Microsoft.WindowsCalculator') }
        Mock Test-DebloatApplied { $true }
        $script:args = $null
        Mock Invoke-Win11Debloat { param($Arguments, $LogPath) $script:args = $Arguments; 0 }
        Mock Set-EdgeBackgroundOff { }
        Mock Set-ExtraSettings { @() }
        Mock Get-SmartAppControlState { 'Off' }
        Mock Disable-ExtraTasks { @() }
        Mock Remove-AdobeUpdateTasks { @() }
    }
}

Describe 'Invoke-DebloatStep' {
    BeforeEach { Set-DebloatMocks }
    It 'shows humanList before running and requires YES' {
        $f = New-TestFolder
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        Should -Invoke Read-TypedAnswer -Times 1 -Exactly
        Should -Invoke Write-Host -ParameterFilter { $Object -match 'Removes app' }
    }
    It 'does not run when the student types NO' {
        Mock Read-TypedAnswer { 'NO' }
        $f = New-TestFolder
        { Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath } | Should -Throw '*chose not to*'
        Should -Invoke Invoke-Win11Debloat -Times 0 -Exactly
    }
    It 'invokes with exactly the signed-off parameters and never the default switch' {
        $f = New-TestFolder
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        $script:args | Should -Be $script:params.parameters
        $script:args | Should -Not -Contain '-RunDefaults'
        $script:args | Should -Not -Contain '-CreateRestorePoint'
    }
    It 'game recording and update sharing are on the list, and Edge background running is turned off once' {
        $f = New-TestFolder
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        $script:args | Should -Contain '-DisableDVR'
        $script:args | Should -Contain '-DisableDeliveryOptimization'
        Should -Invoke Set-EdgeBackgroundOff -Times 1 -Exactly
        ($script:params.humanList -join '|') | Should -Match 'Stop Microsoft Edge running in the background'
        ($script:params.humanList -join '|') | Should -Match 'game/screen recording'
        ($script:params.humanList -join '|') | Should -Match 'sharing downloaded updates'
    }
    It 'Set-EdgeBackgroundOff writes the two Edge policies and nothing else' {
        $k = "TestRegistry:\Edge$(Get-Random)"
        & (Get-Command Set-EdgeBackgroundOff -CommandType Function).ScriptBlock -Key $k
        $p = Get-ItemProperty $k
        $p.StartupBoostEnabled | Should -Be 0
        $p.BackgroundModeEnabled | Should -Be 0
        (Get-Item $k).ValueCount | Should -Be 2
    }
    It 'stops background apps and sets the privacy settings once, and the student sees them first' {
        Invoke-DebloatStep -Folder (New-TestFolder) -ParamsPath $script:paramsPath
        Should -Invoke Set-ExtraSettings -Times 1 -Exactly
        $h = $script:params.humanList -join '|'
        foreach ($x in 'Store apps running in the background', 'Chrome and Brave', 'activity history', 'your clipboard', 'Windows search', 'diagnostic information', 'Customer Experience') { $h | Should -Match $x }
    }
    It 'Set-ExtraSettings writes every setting, and Chrome only when it is installed' {
        Mock Test-BrowserInstalled { $false }
        $k = "TestRegistry:\Extra$(Get-Random)"
        $mine = @($script:ExtraSettings | ForEach-Object { , @("$k\$(($_[0] -split ':\\', 2)[1])", $_[1], $_[2], $_[3]) })
        @(& (Get-Command Set-ExtraSettings -CommandType Function).ScriptBlock -Settings $mine).Count | Should -Be 0
        $p = Get-ItemProperty "$k\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy"
        $p.LetAppsRunInBackground | Should -Be 2
        @($p.LetAppsRunInBackground_ForceAllowTheseApps) | Should -Contain 'Microsoft.WindowsStore_8wekyb3d8bbwe'
        (Get-ItemProperty "$k\SOFTWARE\Policies\Microsoft\Windows\System").AllowCrossDeviceClipboard | Should -Be 0
        Should -Invoke Test-BrowserInstalled -Times 2 -Exactly
    }
    It 'never touches Defender, SmartScreen, Windows Update, camera, microphone or location' {
        ($script:ExtraSettings | ForEach-Object { $_[0] + '\' + $_[1] }) -join '|' | Should -Not -Match 'Defender|SmartScreen|WindowsUpdate|Camera|Microphone|Location|Spynet'
    }
    It 'leaves usage data alone when Smart App Control is <state>, and records it' -TestCases @(@{ state = 'On' }, @{ state = 'Evaluation' }) {
        param($state)
        $script:sac = $state
        Mock Get-SmartAppControlState { $script:sac }
        $f = New-TestFolder
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        $script:args | Should -Not -Contain '-DisableTelemetry'
        $script:args.Count | Should -Be ($script:params.parameters.Count - 1)
        Should -Invoke Write-Host -Times 0 -Exactly -ParameterFilter { $Object -match 'telemetry' }
        $d = Get-Content -Raw (Join-Path $f 'data\debloat.json') | ConvertFrom-Json
        $d.smartAppControl | Should -Be $state
        $d.telemetrySkipped | Should -BeTrue
        $d.parameters | Should -Not -Contain '-DisableTelemetry'
    }
    It 'runs the extra task clean-up once and records what it changed' {
        Mock Disable-ExtraTasks { @('DmClient') }
        Mock Remove-AdobeUpdateTasks { @('Adobe Acrobat Update Task') }
        $f = New-TestFolder
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        $d = Get-Content -Raw (Join-Path $f 'data\debloat.json') | ConvertFrom-Json
        $d.tasksDisabled | Should -Be 'DmClient'
        $d.adobeTasksRemoved | Should -Be 'Adobe Acrobat Update Task'
        Should -Invoke Remove-AdobeUpdateTasks -Times 1 -Exactly -ParameterFilter { $BackupFolder -like '*local-only\adobe-tasks' }
    }
    It 're-verifies the hash right before execution' {
        $f = New-TestFolder
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        Should -Invoke Assert-ToolHash -Times 1 -Exactly
        Should -Invoke Assert-ToolTree -Times 1 -Exactly
    }
    It 'resumes after interruption at ran without re-running' {
        $f = New-TestFolder
        Set-Substage -Folder $f -Stage 'debloat' -Value 'ran'
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        Should -Invoke Invoke-Win11Debloat -Times 0 -Exactly
        (Get-AssignmentState $f).stages.Contains('debloat') | Should -BeTrue
    }
    It 'resumes after interruption at confirmed and runs without asking again' {
        $f = New-TestFolder
        Set-Substage -Folder $f -Stage 'debloat' -Value 'confirmed'
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        Should -Invoke Read-TypedAnswer -Times 0 -Exactly
        Should -Invoke Invoke-Win11Debloat -Times 1 -Exactly
    }
    It 'records sub-stages and the app list' {
        $f = New-TestFolder
        Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath
        Get-Substage -Folder $f -Stage 'debloat' | Should -Be 'verified'
        Test-Path (Join-Path $f 'data\debloat.json') | Should -BeTrue
    }
    It 'a non-zero exit code stops the step' {
        Mock Invoke-Win11Debloat { 5 }
        $f = New-TestFolder
        { Invoke-DebloatStep -Folder $f -ParamsPath $script:paramsPath } | Should -Throw '*exit code 5*'
        (Get-AssignmentState $f).stages.Contains('debloat') | Should -BeFalse
    }
}

Describe 'Extra task clean-up' {
    It 'turns off only the four named tasks, by exact path' {
        $script:off = @()
        Mock Get-ScheduledTask { [pscustomobject]@{ TaskName = $TaskName; TaskPath = $TaskPath; State = 'Ready' } }
        Mock Disable-ScheduledTask { $script:off += "$TaskPath$TaskName" }
        $r = @(Disable-ExtraTasks)
        $script:off | Should -Be @('\Microsoft\Windows\Feedback\Siuf\DmClient', '\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload', '\Microsoft\Windows\Maps\MapsUpdateTask', '\Microsoft\Windows\Maps\MapsToastTask')
        $r.Count | Should -Be 4
    }
    It 'a task that is missing or cannot be changed does not stop the step' {
        Mock Get-ScheduledTask { if ($TaskName -like 'Maps*') { throw 'not found' }; [pscustomobject]@{ TaskName = $TaskName; TaskPath = $TaskPath; State = 'Ready' } }
        Mock Disable-ScheduledTask { throw 'denied' }
        @(Disable-ExtraTasks).Count | Should -Be 0
    }
    Context 'with a real scheduled task' {
        BeforeAll {
            $script:tp = '\CSE216Test' + (Get-Random) + '\'
            $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
            $script:canTask = $admin
            if ($admin) {
                $t = New-ScheduledTaskTrigger -Once -At (Get-Date).AddYears(5)
                Register-ScheduledTask -TaskPath $script:tp -TaskName 'Adobe Acrobat Update Task' -Trigger $t -Action (New-ScheduledTaskAction -Execute 'C:\Program Files (x86)\Common Files\Adobe\ARM\1.0\AdobeARM.exe') | Out-Null
                Register-ScheduledTask -TaskPath $script:tp -TaskName 'Adobe Other' -Trigger $t -Action (New-ScheduledTaskAction -Execute 'C:\x\other.exe') | Out-Null
            }
        }
        AfterAll {
            if ($script:canTask) {
                Get-ScheduledTask -TaskPath $script:tp -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false
                $s = New-Object -ComObject Schedule.Service; $s.Connect(); $s.GetFolder('\').DeleteFolder($script:tp.Trim('\'), 0)
            }
        }
        It 'removes only the Adobe updater and saves a copy that can be imported again' {
            if (-not $script:canTask) { Set-ItResult -Skipped -Because 'not admin'; return }
            $b = Join-Path $TestDrive 'adobe'
            $all = @(Get-ScheduledTask -TaskPath $script:tp)
            @(Remove-AdobeUpdateTasks -BackupFolder $b -Tasks $all) | Should -Be 'Adobe Acrobat Update Task'
            @(Get-ScheduledTask -TaskPath $script:tp).TaskName | Should -Be 'Adobe Other'
            $xml = Get-Content -Raw (Get-ChildItem $b -Filter *.xml).FullName
            Register-ScheduledTask -TaskPath $script:tp -TaskName 'Adobe Acrobat Update Task' -Xml $xml | Out-Null
            @(Get-ScheduledTask -TaskPath $script:tp).Count | Should -Be 2
        }
    }
    It 'keeps the Adobe task when its copy cannot be saved' {
        Mock Export-ScheduledTask { throw 'no' }
        Mock Unregister-ScheduledTask { }
        $t = [pscustomobject]@{ TaskName = 'Adobe Acrobat Update Task'; TaskPath = '\'; Actions = @([pscustomobject]@{ Execute = 'C:\a\AdobeARM.exe' }) }
        @(Remove-AdobeUpdateTasks -BackupFolder (Join-Path $TestDrive 'a2') -Tasks @($t)).Count | Should -Be 0
        Should -Invoke Unregister-ScheduledTask -Times 0 -Exactly
    }
    It 'reads Smart App Control as <want> for value <v>' -TestCases @(@{ v = 0; want = 'Off' }, @{ v = 1; want = 'On' }, @{ v = 2; want = 'Evaluation' }) {
        param($v, $want)
        $k = "TestRegistry:\ci$(Get-Random)"; New-Item $k | Out-Null
        New-ItemProperty $k -Name VerifiedAndReputablePolicyState -Value $v -PropertyType DWord | Out-Null
        Get-SmartAppControlState -Key $k | Should -Be $want
    }
    It 'a PC without Smart App Control reads as Off' { Get-SmartAppControlState -Key 'TestRegistry:\missing' | Should -Be 'Off' }
}

Describe 'Signed-off parameter list' {
    It 'covers AI in Edge, Paint and Notepad, Recall screenshots, the tasks and the Adobe updater' {
        foreach ($p in '-DisableEdgeAI', '-DisablePaintAI', '-DisableNotepadAI', '-DisableRecall') { $script:params.parameters | Should -Contain $p }
        $h = $script:params.humanList -join '|'
        foreach ($x in 'delete its saved screenshots', 'eight Windows usage-data tasks', 'feedback and maps tasks', 'Adobe Reader') { $h | Should -Match $x }
    }
    It 'marks changes that only one Windows version has' {
        foreach ($x in 'Microsoft Copilot', 'Windows Recall', 'Click To Do', 'AI features in Microsoft Edge') { @($script:params.humanList | Where-Object { $_ -like "*Disable*$x*" -and $_ -like 'Changes setting (Windows 11)*' }).Count | Should -BeGreaterOrEqual 1 }
    }
    It 'params file contains no excluded item' {
        ($script:params.humanList -join ' ') | Should -Not -Match 'Spooler|Printer|Printing|Fax|Hibernat|Fast Startup|Animation|Visual effect|Restore point'
        $script:params.parameters | Should -Not -Contain '-DisableFastStartup'
        $script:params.parameters | Should -Not -Contain '-DisableAnimations'
        $script:params.parameters | Should -Not -Contain '-DisableAISvcAutoStart'
    }
    It 'keeps apps that hold the student''s own data' {
        $apps = ($script:params.parameters[[array]::IndexOf($script:params.parameters, '-Apps') + 1]) -split ','
        foreach ($k in 'Microsoft.MicrosoftStickyNotes', 'Microsoft.WindowsSoundRecorder') { $apps | Should -Not -Contain $k }
        # instructor decision, 7 Dec 2026: these go too
        foreach ($k in 'Microsoft.Office.OneNote', 'Microsoft.MicrosoftJournal', 'Microsoft.Todos', 'MSTeams', 'MicrosoftTeams', 'SpotifyAB.SpotifyMusic', '4DF9E0F8.Netflix', 'AmazonVideo.PrimeVideo', 'HULULLC.HULUPLUS', 'Disney.37853FC22B2CE') { $apps | Should -Contain $k }
    }
}
