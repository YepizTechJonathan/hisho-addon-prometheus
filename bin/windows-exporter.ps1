# Puts windows_exporter (node_exporter's Windows twin) on the Windows machine it runs on, or takes it
# off. Core copies this file over with scp and runs it with -File:
#   install <version> <sha256> <port> <core-address>      remove
# A Windows service from the project's own MSI (checked against its sha256), with only the collectors
# the page reads, and one firewall rule that lets only the Core machine (Prometheus) in on that port.
# The MSI stays in C:\ProgramData\Hisho\windows_exporter, so remove can uninstall it.
param([string]$Action, [string]$Version, [string]$Sha256, [int]$Port, [string]$From)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$dir = 'C:\ProgramData\Hisho\windows_exporter'
$rule = 'Hisho windows_exporter'
$collectors = 'cpu,memory,logical_disk,os,system'

function Remove-Old {
  foreach ($old in Get-ChildItem $dir -Filter 'windows_exporter-*.msi' -ErrorAction SilentlyContinue) {
    # 1605: that version isn't installed (nothing to do)
    $p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList @('/x', "`"$($old.FullName)`"", '/qn', '/norestart')
    if ($p.ExitCode -notin 0, 1605, 3010) { throw "uninstalling $($old.Name) failed (msiexec $($p.ExitCode))" }
  }
  Get-NetFirewallRule -DisplayName $rule -ErrorAction SilentlyContinue | Remove-NetFirewallRule
}

if ($Action -eq 'remove') {
  Remove-Old
  Write-Output "windows_exporter removed (installer kept in $dir)"
  exit 0
}
if ($Action -ne 'install' -or -not $Version -or -not $Sha256 -or -not $Port -or -not $From) {
  [Console]::Error.WriteLine('usage: install <version> <sha256> <port> <core-address> | remove')
  exit 2
}
New-Item -ItemType Directory -Force $dir | Out-Null
$msi = Join-Path $dir "windows_exporter-$Version-amd64.msi"
if (-not (Test-Path $msi) -or (Get-FileHash $msi -Algorithm SHA256).Hash -ne $Sha256.ToUpper()) {
  $url = "https://github.com/prometheus-community/windows_exporter/releases/download/v$Version/windows_exporter-$Version-amd64.msi"
  Invoke-WebRequest -UseBasicParsing -TimeoutSec 120 -Uri $url -OutFile "$msi.part"
  if ((Get-FileHash "$msi.part" -Algorithm SHA256).Hash -ne $Sha256.ToUpper()) {
    Remove-Item "$msi.part"
    throw "the windows_exporter $Version download doesn't match its sha256"
  }
  Move-Item -Force "$msi.part" $msi
}
Remove-Old
$p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList @('/i', "`"$msi`"", '/qn', '/norestart',
  "ENABLED_COLLECTORS=$collectors", "LISTEN_PORT=$Port")
if ($p.ExitCode -notin 0, 3010) { throw "installing windows_exporter failed (msiexec $($p.ExitCode))" }
New-NetFirewallRule -DisplayName $rule -Direction Inbound -Protocol TCP -LocalPort $Port -RemoteAddress $From `
  -Action Allow -Profile Any | Out-Null
for ($i = 0; $i -lt 30; $i++) {
  try {
    Invoke-WebRequest -UseBasicParsing -TimeoutSec 5 "http://localhost:$Port/metrics" | Out-Null
    Write-Output "windows_exporter $Version on port $Port, open to $From only"
    exit 0
  } catch { Start-Sleep 2 }
}
throw "windows_exporter was installed but doesn't answer on port $Port"
