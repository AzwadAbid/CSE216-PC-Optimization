# The hardware details in the report: complete, readable, and nothing that identifies the student or one exact part.
BeforeAll {
    . "$PSScriptRoot\..\lib\Step.ps1"
    . "$PSScriptRoot\..\lib\Report.ps1"
    $script:sample = @'
{"cpu":"Intel Core i5-8250U","cores":4,"logical":8,"ramGB":7.9,"model":"HP Laptop 15","os":"Microsoft Windows 11 Home","build":26200,"ubr":1000,"displayVersion":"25H2",
"hardware":{"formFactor":"Laptop","cpu":{"baseMHz":1600,"l2CacheMB":1,"l3CacheMB":6},"memory":{"slots":2,"modules":[{"sizeGB":8,"type":"DDR4","standardMTs":2667,"runningMTs":2400}]},
"graphics":[{"name":"Intel UHD Graphics 620","memoryGB":1,"driver":"31.0","screen":"1366 x 768, 60 Hz"}],"motherboard":"HP 84C1","firmware":{"version":"F.23","date":"2021-03-04"},
"disks":[{"model":"TOSHIBA MQ04ABF100","type":"HDD","connection":"SATA","sizeGB":1000,"health":"Healthy","hasWindows":true}],"windowsDrive":{"sizeGB":999,"freeGB":120},
"power":{"plan":"Balanced","onBattery":true},"pageFileMB":4096,"virtualizationSecurity":{"running":true,"memoryIntegrity":true}}}
'@
}

Describe 'Saving lists of text' {
    It 'keeps the text and numbers, not their length' {
        $h = ConvertTo-PlainHashtable ('{"disks":["SSD","HDD"],"n":[1,2.5],"b":[true],"one":["x"],"o":[{"a":["y"]}]}' | ConvertFrom-Json)
        ($h | ConvertTo-Json -Depth 6 -Compress) | Should -Be '{"disks":["SSD","HDD"],"n":[1,2.5],"b":[true],"one":["x"],"o":[{"a":["y"]}]}'
    }
}

Describe 'Get-HardwareInfo' {
    It 'reads this PC and survives saving and trimming unchanged' {
        $h = Get-HardwareInfo
        $h.formFactor | Should -BeIn 'Laptop', 'Desktop', 'Virtual machine'
        @($h.disks).Count | Should -BeGreaterThan 0
        $j = $h | ConvertTo-Json -Depth 10
        $j | Should -Not -Match '\{\s*\}'
        (ConvertTo-PlainHashtable ($j | ConvertFrom-Json) | ConvertTo-Json -Depth 10) | Should -Be $j
    }
    It 'contains no serial number, network address or hardware ID of this PC' {
        $j = Get-HardwareInfo | ConvertTo-Json -Depth 10
        $ids = @(Get-CimInstance Win32_PhysicalMemory | ForEach-Object SerialNumber) + @(Get-CimInstance Win32_DiskDrive | ForEach-Object SerialNumber) + @(Get-CimInstance Win32_BaseBoard | ForEach-Object SerialNumber) +
            @(Get-CimInstance Win32_BIOS | ForEach-Object SerialNumber) + @(Get-CimInstance Win32_NetworkAdapter | ForEach-Object MACAddress) + @(Get-MachineUuid)
        foreach ($i in @($ids | Where-Object { $_ -and $_.Trim().Length -ge 6 -and (ConvertTo-HardwareText $_) })) { $j.Contains($i.Trim()) | Should -BeFalse }
    }
    It 'never stops the step when a PC reports nothing' {
        Mock Get-CimInstance { throw 'not supported' }
        $h = Get-HardwareInfo
        @($h.disks).Count | Should -Be 0; $h.memory | Should -BeNullOrEmpty
        $h | ConvertTo-Json -Depth 10 | Should -Not -Match '\{\s*\}'
    }
    It 'drops placeholder text <T>' -TestCases @(@{ T = 'To Be Filled By O.E.M.' }, @{ T = 'Default string' }, @{ T = '  ' }, @{ T = '00000000' }, @{ T = 'System manufacturer' }) { param($T) ConvertTo-HardwareText $T | Should -BeNullOrEmpty }
    It 'keeps real names' { ConvertTo-HardwareText ' ASUSTeK  PRIME B450M ' | Should -Be 'ASUSTeK PRIME B450M' }
}

Describe 'System table in the report' {
    It 'shows every part in plain words' {
        $r = @{}; foreach ($x in (Get-SystemRows ($script:sample | ConvertFrom-Json))) { $r[$x[0]] = $x[1] }
        $r['PC'] | Should -Be 'HP Laptop 15, Laptop'
        $r['RAM module 1'] | Should -Be '8 GB, DDR4, 2400 MT/s, standard 2667 MT/s'
        $r['RAM slots'] | Should -Be '1 used of 2'
        $r['Graphics'] | Should -Be 'Intel UHD Graphics 620, 1 GB, 1366 x 768, 60 Hz'
        $r['Motherboard'] | Should -Be 'HP 84C1'
        $r['Disk with Windows'] | Should -Be 'TOSHIBA MQ04ABF100, HDD, SATA, 1000 GB, Healthy'
        $r['Power plan'] | Should -Be 'Balanced, on battery'
        $r['Memory integrity'] | Should -Be 'On'
    }
    It 'still works for a measurement without hardware details' {
        $s = $script:sample | ConvertFrom-Json; $s.PSObject.Properties.Remove('hardware')
        @((Get-SystemRows $s) | ForEach-Object { $_[0] }) | Should -Be @('PC', 'Processor', 'Memory (RAM)', 'Windows')
    }
}
