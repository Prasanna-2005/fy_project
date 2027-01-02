$ErrorActionPreference = 'Continue'
$v3 = 'C:\Users\prasanna\Documents\MATLAB\SRC_CODE\V3'
$logDir = Join-Path $v3 'NOVEL\studies\triggers\logs'
New-Item -ItemType Directory -Force $logDir | Out-Null
$jobs = New-Object System.Collections.ArrayList
foreach ($sc in 'small','large') {
  foreach ($trig in 'fail','release','p60','p30','p10') {
    foreach ($m in 'GREEDY-FLEET','NOVEL') {
      foreach ($a in 4001,4051,4101,4151,4201,4251) {
        [void]$jobs.Add(@($sc, $trig, $m, $a, ($a + 49)))
      }
    }
  }
}
$maxProc = 6
$running = @()
$idx = 0
while ($idx -lt $jobs.Count -or $running.Count -gt 0) {
  $running = @($running | Where-Object { -not $_.HasExited })
  $freeGB = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
  $limit = $maxProc
  if ($freeGB -lt 1.2) { $limit = [math]::Max(1, $running.Count - 1) }
  while ($idx -lt $jobs.Count -and $running.Count -lt $limit) {
    $j = $jobs[$idx]; $idx++
    $tag = 's' + $j[3]
    $part = Join-Path $v3 ('NOVEL\studies\triggers\results\parts\' + $j[2].ToLower() + '_' + $j[1] + '_' + $j[0] + '_' + $tag + '.csv')
    if (Test-Path $part) { continue }
    $cmd = "cd('C:/Users/prasanna/Documents/MATLAB/SRC_CODE/V3'); addpath('NOVEL/studies/triggers'); run_trigger_study('" + $j[0] + "','" + $j[1] + "','" + $j[2] + "'," + $j[3] + "," + $j[4] + ",'" + $tag + "')"
    $name = $j[2] + '_' + $j[1] + '_' + $j[0] + '_' + $tag
    $p = Start-Process -FilePath 'C:\Program Files\MATLAB\R2026a\bin\matlab.exe' -ArgumentList '-batch', ('"' + $cmd + '"') -WorkingDirectory $v3 -RedirectStandardOutput (Join-Path $logDir ($name + '.log')) -RedirectStandardError (Join-Path $logDir ($name + '.err')) -WindowStyle Hidden -PassThru
    $running += $p
    Start-Sleep 4
    $freeGB = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
    if ($freeGB -lt 1.2) { $limit = $running.Count }
  }
  Start-Sleep 10
}
Set-Content (Join-Path $logDir 'ALL_DONE.txt') (Get-Date)
