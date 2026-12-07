# lib/Tools.ps1 - pinned tool downloads (Win11Debloat, Geekbench) and hash checks.
# Changes: creates %ProgramData%\CSE216\tools (Administrators and SYSTEM only) and downloads into it.
Set-StrictMode -Version 2.0

$script:Win11DebloatCommit = '5d88bfe9ef2be5a8a643166a6400eb78a30c46ec'
$script:Win11DebloatUrl = "https://codeload.github.com/Raphire/Win11Debloat/zip/$($script:Win11DebloatCommit)"
$script:GeekbenchVersion = '6.7.1'
$script:GeekbenchFile = 'Geekbench-6.7.1-WindowsSetup.exe'
$script:GeekbenchUrls = @("https://geekbench-cdn.b-cdn.net/$($script:GeekbenchFile)", "https://cdn.geekbench.com/$($script:GeekbenchFile)")   # the first is much faster from Bangladesh; the hash and the signature are checked either way
$script:RepoRoot = Split-Path $PSScriptRoot -Parent
$script:DefaultManifest = Join-Path $script:RepoRoot 'configs\manifest.sha256'

function New-ToolError {
    param([string]$Message)
    $ex = New-Object System.Security.SecurityException $Message
    return (New-Object System.Management.Automation.ErrorRecord $ex, 'ToolHashMismatch', 'SecurityError', $null)
}

function Read-ToolManifest {
    param([string]$Manifest = $script:DefaultManifest)
    $m = @{}
    foreach ($line in (Get-Content -Path $Manifest -Encoding UTF8)) {
        if ($line -match '^([0-9A-Fa-f]{64})\s+(\S.*)$') { $m[$Matches[2].Trim()] = $Matches[1].ToUpperInvariant() }
    }
    return $m
}

function Get-ToolsFolder {
    param([string]$Root = $env:ProgramData)
    $f = Join-Path $Root 'CSE216\tools'
    if (-not (Test-Path $f)) { New-Item -ItemType Directory -Force $f | Out-Null }
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $inh = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
    foreach ($sid in 'S-1-5-32-544', 'S-1-5-18') {
        $id = New-Object System.Security.Principal.SecurityIdentifier $sid
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule $id, 'FullControl', $inh, 'None', 'Allow'
        $acl.AddAccessRule($rule)
    }
    $acl.SetOwner((New-Object System.Security.Principal.SecurityIdentifier 'S-1-5-32-544'))
    Set-Acl -Path $f -AclObject $acl
    return $f
}

function Get-RelativeToolPath {
    param([string]$Path, [string]$ToolsRoot)
    $full = [IO.Path]::GetFullPath($Path)
    $root = [IO.Path]::GetFullPath($ToolsRoot).TrimEnd('\') + '\'
    if (-not $full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { return $null }
    return $full.Substring($root.Length).Replace('\', '/')
}

function Assert-ToolHash {
    # Re-verify one file against the manifest. Call immediately before running it.
    param([Parameter(Mandatory, Position = 0)][string]$Path, [string]$ToolsRoot, [string]$Manifest = $script:DefaultManifest)
    if (-not $ToolsRoot) { $ToolsRoot = Join-Path $env:ProgramData 'CSE216\tools' }
    $m = Read-ToolManifest -Manifest $Manifest
    $rel = Get-RelativeToolPath -Path $Path -ToolsRoot $ToolsRoot
    if (-not $rel -or -not $m.ContainsKey($rel)) { throw (New-ToolError "Not a pinned file: $Path") }
    if (-not (Test-Path -LiteralPath $Path)) { throw (New-ToolError "Missing pinned file: $Path") }
    $h = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
    if ($h -ne $m[$rel]) { throw (New-ToolError "File changed since it was checked: $rel") }
}

function Assert-ToolTree {
    # Every manifest file for the tool matches, and no unlisted file exists in its folder.
    param([Parameter(Mandatory)][ValidateSet('Win11Debloat', 'Geekbench')][string]$Name, [string]$ToolsRoot, [string]$Manifest = $script:DefaultManifest)
    if (-not $ToolsRoot) { $ToolsRoot = Join-Path $env:ProgramData 'CSE216\tools' }
    $prefix = $Name.ToLowerInvariant() + '/'
    $m = Read-ToolManifest -Manifest $Manifest
    $want = @($m.Keys | Where-Object { $_.StartsWith($prefix) })
    if ($want.Count -eq 0) { throw (New-ToolError "No manifest entries for $Name") }
    foreach ($rel in $want) {
        $p = Join-Path $ToolsRoot ($rel.Replace('/', '\'))
        if (-not (Test-Path -LiteralPath $p)) { throw (New-ToolError "Missing pinned file: $rel") }
        if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne $m[$rel]) { throw (New-ToolError "File changed since it was checked: $rel") }
    }
    $dir = Join-Path $ToolsRoot $Name.ToLowerInvariant()
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Recurse -File)) {
        $rel = Get-RelativeToolPath -Path $f.FullName -ToolsRoot $ToolsRoot
        if (-not $m.ContainsKey($rel)) { throw (New-ToolError "Unexpected file in pinned tool folder: $rel") }
    }
}

function Invoke-Download {
    param([string[]]$Urls, [string]$OutFile)
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $old = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        foreach ($u in $Urls) {
            for ($try = 1; $try -le 3; $try++) {
                try { Invoke-WebRequest -Uri $u -OutFile $OutFile -UseBasicParsing -TimeoutSec 600; return }
                catch { Start-Sleep -Seconds (5 * $try) }
            }
        }
        throw "Download failed. Check your internet connection, then try again."
    } finally { $ProgressPreference = $old }
}

function Save-PinnedTool {
    param([Parameter(Mandatory)][ValidateSet('Win11Debloat', 'Geekbench')][string]$Name, [string]$Manifest = $script:DefaultManifest)
    $root = Get-ToolsFolder
    if ($Name -eq 'Geekbench') {
        $dir = Join-Path $root 'geekbench'
        New-Item -ItemType Directory -Force $dir | Out-Null
        $exe = Join-Path $dir $script:GeekbenchFile
        $ok = $false
        if (Test-Path $exe) { try { Assert-ToolHash $exe -ToolsRoot $root -Manifest $Manifest; $ok = $true } catch { Remove-Item -LiteralPath $exe -Force } }
        if (-not $ok) { Invoke-Download -Urls $script:GeekbenchUrls -OutFile $exe; Assert-ToolHash $exe -ToolsRoot $root -Manifest $Manifest }
        $sig = Get-AuthenticodeSignature -FilePath $exe
        if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'Primate Labs') {
            Remove-Item -LiteralPath $exe -Force
            throw (New-ToolError 'Geekbench installer signature is not valid (expected Primate Labs).')
        }
        return $exe
    }
    $dir = Join-Path $root 'win11debloat'
    try { Assert-ToolTree -Name Win11Debloat -ToolsRoot $root -Manifest $Manifest; return $dir } catch { }
    if (Test-Path $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
    $zip = Join-Path $root 'win11debloat.zip'
    $tmp = Join-Path $root 'w11d-extract'
    if (Test-Path $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    Invoke-Download -Urls @($script:Win11DebloatUrl) -OutFile $zip
    Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
    $inner = Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1
    Move-Item -LiteralPath $inner.FullName -Destination $dir
    $tests = Join-Path $dir 'Tests'
    if (Test-Path $tests) { Remove-Item -LiteralPath $tests -Recurse -Force }
    $gh = Join-Path $dir '.github'; if (Test-Path $gh) { Remove-Item -LiteralPath $gh -Recurse -Force }
    Remove-Item -LiteralPath $zip, $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Assert-ToolTree -Name Win11Debloat -ToolsRoot $root -Manifest $Manifest
    return $dir
}

function Test-GeekbenchInstalled {
    foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*') {
        $hit = Get-ItemProperty $k -ErrorAction SilentlyContinue | Where-Object { $_.PSObject.Properties.Name -contains 'DisplayName' -and $_.DisplayName -like 'Geekbench 6*' }
        if ($hit) { return $true }
    }
    return (Test-Path (Join-Path $env:ProgramFiles 'Geekbench 6\geekbench6.exe'))
}

function Get-ReleaseInfo {
    param([string]$Path = (Join-Path $script:RepoRoot 'release.json'))
    if (Test-Path $Path) {
        try {
            $j = Get-Content -Raw -Encoding UTF8 $Path | ConvertFrom-Json
            return [pscustomobject]@{ Tag = [string]$j.tag; Commit = [string]$j.commit }
        } catch { }
    }
    return [pscustomobject]@{ Tag = 'dev'; Commit = 'dev' }
}
