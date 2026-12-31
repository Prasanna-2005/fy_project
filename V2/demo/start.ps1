# Start the BDTR / STAR 3D demo (Python bridge + browser UI).
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $here

python -m pip install -r (Join-Path $here "server\requirements.txt")
Write-Host "Starting demo at http://127.0.0.1:8765"
python (Join-Path $here "server\app.py")
