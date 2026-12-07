# Prints INSTRUCTIONS.html to INSTRUCTIONS.pdf (phone-sized pages). Run it after every change to INSTRUCTIONS.html.
$root = Split-Path $PSScriptRoot -Parent
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
$work = Join-Path $env:TEMP "cse216-pdf-$PID"
$uri = ([Uri](Join-Path $root 'INSTRUCTIONS.html')).AbsoluteUri
Start-Process $edge -Wait -ArgumentList '--headless', '--disable-gpu', '--no-pdf-header-footer', "--user-data-dir=`"$work`"", "--print-to-pdf=`"$root\INSTRUCTIONS.pdf`"", $uri
Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
