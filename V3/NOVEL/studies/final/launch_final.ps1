$v3 = 'C:\Users\prasanna\Documents\MATLAB\SRC_CODE\V3'
$study = Join-Path $v3 'NOVEL\studies\final'
$partDir = Join-Path $study 'results\parts'
$logDir = Join-Path $study 'logs'
New-Item -ItemType Directory -Force $logDir | Out-Null
Get-ChildItem $partDir -Filter '*smoke*' | Remove-Item
$jobs = New-Object System.Collections.ArrayList
$cells = @(@('small','release'), @('large','p10'), @('small','p10'), @('large','release'))
foreach ($c in $cells) {
  foreach ($m in 'NOVEL','GREEDY-FLEET','MS-GREEDY','PLAIN-LNS','DROP-ONLY','LNS-ONLY','REGRETK1','NO-SCARCITY','NO-CAPACITY') {
    foreach ($a in 4001,4026,4051,4076,4101,4126,4151,4176,4201,4226,4251,4276) {
      [void]$jobs.Add(@($c[0], $c[1], $m, $a, ($a + 24)))
    }
  }
}
$maxProc = 4
$running = @()
$idx = 0
while ($idx -lt $jobs.Count -or $running.Count -gt 0) {
  $running = @($running | Where-Object { -not $_.HasExited })
  $freeGB = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
  $limit = $maxProc
  if ($freeGB -lt 2.0) { $limit = [math]::Max(1, $running.Count - 1) }
  if ($freeGB -gt 3.5 -and $running.Count -lt 5) { $limit = 5 }
  while ($idx -lt $jobs.Count -and $running.Count -lt $limit) {
    $j = $jobs[$idx]; $idx++
    $tag = 's' + $j[3]
    $part = Join-Path $partDir ($j[2].ToLower() + '_' + $j[1] + '_' + $j[0] + '_' + $tag + '.csv')
    if (Test-Path $part) { continue }
    $cmd = "cd('C:/Users/prasanna/Documents/MATLAB/SRC_CODE/V3'); addpath('NOVEL/studies/final'); run_final_study('" + $j[0] + "','" + $j[1] + "','" + $j[2] + "'," + $j[3] + "," + $j[4] + ",'" + $tag + "')"
    $name = $j[2] + '_' + $j[1] + '_' + $j[0] + '_' + $tag
    $p = Start-Process -FilePath 'C:\Program Files\MATLAB\R2026a\bin\matlab.exe' -ArgumentList '-batch', ('"' + $cmd + '"') -WorkingDirectory $v3 -RedirectStandardOutput (Join-Path $logDir ($name + '.log')) -RedirectStandardError (Join-Path $logDir ($name + '.err')) -WindowStyle Hidden -PassThru
    $running += $p
    Start-Sleep 5
    $freeGB = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
    Add-Content (Join-Path $logDir 'launcher_status.txt') ("{0} started {1} running {2} freeGB {3:N2}" -f (Get-Date -Format 'HH:mm:ss'), $name, $running.Count, $freeGB)
    if ($freeGB -lt 1.5) { $limit = $running.Count }
  }
  Start-Sleep 10
}
Set-Content (Join-Path $logDir 'ALL_DONE.txt') (Get-Date)
