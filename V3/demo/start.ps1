# Start the BDTR / STAR 3D demo using only the private V2/demo/.venv interpreter.
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$python = Join-Path $here ".venv\Scripts\python.exe"
$frontend = Join-Path $here "frontend"
$distIndex = Join-Path $frontend "dist\index.html"

if (-not (Test-Path $python)) {
    Write-Host "The demo virtual environment is missing: $python"
    Write-Host ""
    Write-Host "Create it from the repository root (do not use the global Python install):"
    Write-Host "  uv venv --managed-python --python 3.12 V2/demo/.venv"
    Write-Host "  uv pip install --python V2/demo/.venv/Scripts/python.exe -r V2/demo/server/requirements.txt"
    Write-Host "  uv pip install --python V2/demo/.venv/Scripts/python.exe `"C:\Program Files\MATLAB\R2026a\extern\engines\python`""
    Write-Host "If the local Engine install fails:"
    Write-Host "  uv pip install --python V2/demo/.venv/Scripts/python.exe matlabengine==26.1.1"
    exit 1
}

if (-not (Test-Path $distIndex)) {
    $npm = Get-Command npm -ErrorAction SilentlyContinue
    if (-not $npm) {
        Write-Host "The frontend build is missing: $distIndex"
        Write-Host "Install Node.js, then from V2/demo/frontend run: npm install; npm run build"
        exit 1
    }
    Write-Host "Frontend build missing. Installing packages and building V2/demo/frontend..."
    Push-Location $frontend
    try {
        if (-not (Test-Path (Join-Path $frontend "node_modules"))) {
            npm install
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        npm run build
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    finally {
        Pop-Location
    }
}

$matlabRoot = "C:\Program Files\MATLAB\R2026a"
if ($env:MATLAB_EXE) {
    $matlabRoot = Split-Path (Split-Path $env:MATLAB_EXE -Parent) -Parent
}
$env:PATH = "$matlabRoot\bin\win64;$matlabRoot\bin;$matlabRoot\extern\bin\win64;" + $env:PATH

Set-Location $here
Write-Host "Starting demo at http://127.0.0.1:8765"
& $python (Join-Path $here "server\app.py")
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}
