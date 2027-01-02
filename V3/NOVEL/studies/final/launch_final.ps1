$v3 = 'C:\Users\prasanna\Documents\MATLAB\SRC_CODE\V3'
$study = Join-Path $v3 'NOVEL\studies\final'
$partDir = Join-Path $study 'results\parts'
$logDir = Join-Path $study 'logs'
New-Item -ItemType Directory -Force $logDir, $partDir | Out-Null
$methods = 'NOVEL','GREEDY-FLEET','MS-GREEDY','PLAIN-LNS','DROP-ONLY','LNS-ONLY','REGRETK1','NO-SCARCITY','NO-CAPACITY'
$perCell = @{}
foreach ($c in @(@('small','release'), @('large','p10'), @('small','p10'), @('large','release'))) {
  $key = $c[0] + '_' + $c[1]
  $perCell[$key] = New-Object System.Collections.ArrayList
  foreach ($m in $methods) {
    foreach ($a in 4001,4026,4051,4076,4101,4126,4151,4176,4201,4226,4251,4276) {
      $name = $m + '_' + $c[1] + '_' + $c[0] + '_s' + $a
      [void]$perCell[$key].Add(@{sc=$c[0]; trig=$c[1]; m=$m; a=$a; b=($a+24); name=$name; part=(Join-Path $partDir ($m.ToLower() + '_' + $c[1] + '_' + $c[0] + '_s' + $a + '.csv'))})
    }
  }
}
# Primary cells first (each method interleaved inside a cell is not needed; finished parts are skipped).
# Secondary cells are interleaved, so Small p10 and Large release run side by side.
$jobs = New-Object System.Collections.ArrayList
$jobs.AddRange($perCell['small_release'])
$jobs.AddRange($perCell['large_p10'])
$s = $perCell['small_p10']; $l = $perCell['large_release']
for ($i=0; $i -lt $s.Count; $i++) { [void]$jobs.Add($s[$i]); [void]$jobs.Add($l[$i]) }
# Retry a missing primary part before the secondary cells; keep the first secondary start on Large release if only later jobs remain.

$maxProc = 7
$attempts = @{}
$preferLarge = $true
while ($true) {
  $active = @{}
  $procs = @(Get-CimInstance Win32_Process -Filter "Name='matlab.exe'" | Where-Object { $_.CommandLine -match 'run_final_study' -and $_.ExecutablePath -notmatch 'win64' })
  foreach ($p in $procs) {
    if ($p.CommandLine -match "run_final_study\('([^']+)','([^']+)','([^']+)',(\d+),\d+,'([^']+)'\)") {
      $active[$Matches[3] + '_' + $Matches[2] + '_' + $Matches[1] + '_' + $Matches[5]] = $p.ProcessId
    }
  }
  $pending = @($jobs | Where-Object { -not (Test-Path $_.part) -and -not $active.ContainsKey($_.name) })
  $retryable = @($pending | Where-Object { -not $attempts.ContainsKey($_.name) -or $attempts[$_.name] -lt 3 })
  if ($pending.Count -eq 0 -and $active.Count -eq 0) { break }
  if ($retryable.Count -eq 0) {
    if ($active.Count -eq 0) { break }
    Start-Sleep 5; continue
  }
  $freeGB = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
  if ($active.Count -lt $maxProc -and ($freeGB -gt 1.8 -or $active.Count -eq 0)) {
    $j = $retryable[0]
    if (-not (($j.sc -eq 'small' -and $j.trig -eq 'release') -or ($j.sc -eq 'large' -and $j.trig -eq 'p10'))) {
      $smallActive = @($active.Keys | Where-Object { $_ -match '_p10_small_' }).Count
      $largeActive = @($active.Keys | Where-Object { $_ -match '_release_large_' }).Count
      $want = if ($largeActive -le $smallActive) { '_release_large_' } else { '_p10_small_' }
      $cand = @($retryable | Where-Object { $_.name -match $want })
      if ($cand.Count -gt 0) { $j = $cand[0] }
    }
    if ($preferLarge) {
      $firstSecondary = $j.sc + '_' + $j.trig
      if ($firstSecondary -eq 'small_p10' -or $firstSecondary -eq 'large_release') {
        $lj = @($retryable | Where-Object { $_.sc -eq 'large' -and $_.trig -eq 'release' })
        if ($lj.Count -gt 0) { $j = $lj[0] }
        $preferLarge = $false
      }
    }
    $attempts[$j.name] = 1 + [int]$attempts[$j.name]
    $tag = 's' + $j.a
    $cmd = "cd('C:/Users/prasanna/Documents/MATLAB/SRC_CODE/V3'); addpath('NOVEL/studies/final'); run_final_study('" + $j.sc + "','" + $j.trig + "','" + $j.m + "'," + $j.a + "," + $j.b + ",'" + $tag + "')"
    Start-Process -FilePath 'C:\Program Files\MATLAB\R2026a\bin\matlab.exe' -ArgumentList '-batch', ('"' + $cmd + '"') -WorkingDirectory $v3 -RedirectStandardOutput (Join-Path $logDir ($j.name + '.log')) -RedirectStandardError (Join-Path $logDir ($j.name + '.err')) -WindowStyle Hidden | Out-Null
    Start-Sleep 8
    $freeGB = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
    Add-Content (Join-Path $logDir 'launcher_status.txt') ("{0} started {1} running {2} freeGB {3:N2}" -f (Get-Date -Format 'HH:mm:ss'), $j.name, ($active.Count + 1), $freeGB)
  } else {
    Start-Sleep 5
  }
}
Set-Content (Join-Path $logDir 'ALL_DONE.txt') (Get-Date)
