param(
    [string]$Distro = "Ubuntu"
)

$ErrorActionPreference = "Stop"

function Assert-WslAvailable {
    if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
        throw "wsl.exe not found. Enable WSL first."
    }
}

Assert-WslAvailable

$repoWin = (Resolve-Path (Join-Path $PSScriptRoot "..\\..")).Path
$repoWinForWsl = $repoWin -replace "\\", "/"
$repoWslRaw = & wsl.exe -d $Distro wslpath -a "$repoWinForWsl"
$repoWslCode = $LASTEXITCODE
$repoWsl = @($repoWslRaw | ForEach-Object { "$_".Trim() } | Where-Object { $_ -match '^/' }) | Select-Object -Last 1
if ($repoWslCode -ne 0 -or -not $repoWsl) {
    throw "Failed to convert repository path to WSL path for distro '$Distro'. Ensure WSL distro is installed/running: wsl -l -v"
}

Write-Host "Tailing WSL logs via make monitor (daemon/foreground compatible)..."
& wsl.exe -d $Distro --cd $repoWsl bash -lc "make monitor"
exit $LASTEXITCODE



