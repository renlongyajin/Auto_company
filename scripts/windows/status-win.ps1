param(
    [string]$Distro = "Ubuntu"
)

$ErrorActionPreference = "Stop"
$script:LastWslExitCode = 0

function Assert-WslAvailable {
    if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
        throw "wsl.exe not found. Enable WSL first."
    }
}

function Get-RepoPaths {
    $repoWin = (Resolve-Path (Join-Path $PSScriptRoot "..\\..")).Path
    $repoWinForWsl = $repoWin -replace "\\", "/"
    $repoWslRaw = & wsl.exe -d $Distro wslpath -a "$repoWinForWsl"
    $repoWslCode = $LASTEXITCODE
    $repoWsl = @($repoWslRaw | ForEach-Object { "$_".Trim() } | Where-Object { $_ -match '^/' }) | Select-Object -Last 1
    if ($repoWslCode -ne 0 -or -not $repoWsl) {
        throw "Failed to convert repository path to WSL path for distro '$Distro'. Ensure WSL distro is installed/running: wsl -l -v"
    }
    return @{
        RepoWin = $repoWin
        RepoWsl = $repoWsl
    }
}

function Invoke-WslCommand {
    param(
        [Parameter(Mandatory = $true)][string]$RepoWsl,
        [Parameter(Mandatory = $true)][string]$Command,
        [switch]$IgnoreExitCode
    )

    $oldNativeErrorPref = $global:PSNativeCommandUseErrorActionPreference
    $global:PSNativeCommandUseErrorActionPreference = $false
    try {
        $output = & wsl.exe -d $Distro --cd $RepoWsl bash -lc "$Command" 2>&1
        $code = $LASTEXITCODE
        $script:LastWslExitCode = $code

        if ($output) {
            foreach ($line in $output) {
                Write-Output $line
            }
        }
        if (-not $IgnoreExitCode -and $code -ne 0) {
            throw "WSL command failed ($code): $Command"
        }
    }
    finally {
        $global:PSNativeCommandUseErrorActionPreference = $oldNativeErrorPref
    }
}

function Get-AutostartTaskState {
    if (-not (Get-Command cmd.exe -ErrorAction SilentlyContinue)) {
        return "unavailable"
    }

    & cmd.exe /c "schtasks /Query /TN ""AutoCompany-WSL-Start"" /FO LIST >nul 2>&1"
    $code = $LASTEXITCODE
    if ($code -eq 0) {
        return "configured"
    }
    if ($code -eq 1) {
        return "not_configured"
    }
    return "unknown"
}

function Get-WslEnvValue {
    param(
        [Parameter(Mandatory = $true)][string]$RepoWsl,
        [Parameter(Mandatory = $true)][string]$Name
    )

    $oldNativeErrorPref = $global:PSNativeCommandUseErrorActionPreference
    $global:PSNativeCommandUseErrorActionPreference = $false
    try {
        $fileRaw = & wsl.exe -d $Distro --cd $RepoWsl bash -lc "cat ~/.config/environment.d/10-codex-crs.conf 2>/dev/null || true" 2>$null
        if ($LASTEXITCODE -eq 0 -and $fileRaw) {
            $pattern = "^{0}=(.*)$" -f [regex]::Escape($Name)
            foreach ($line in @($fileRaw)) {
                if ($line -match $pattern) {
                    return $Matches[1].Trim()
                }
            }
        }

        $envRaw = & wsl.exe -d $Distro --cd $RepoWsl bash -lc "printenv $Name 2>/dev/null || true" 2>$null
        if ($LASTEXITCODE -ne 0) {
            return ""
        }
        return (@($envRaw) -join "`n").Trim()
    }
    finally {
        $global:PSNativeCommandUseErrorActionPreference = $oldNativeErrorPref
    }
}

Assert-WslAvailable
$paths = Get-RepoPaths
$repoWin = $paths.RepoWin
$repoWsl = $paths.RepoWsl

Write-Output "=== Windows Guardian ==="
$awakeScript = Join-Path $repoWin "scripts\\windows\\awake-guardian-win.ps1"
if (Test-Path $awakeScript) {
    & $awakeScript -Action status
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Awake guardian status command returned non-zero."
    }
} else {
    Write-Output "Awake guardian script not found."
}

Write-Output ""
Write-Output "=== WSL Keepalive Anchor ==="
$anchorScript = Join-Path $repoWin "scripts\\windows\\wsl-anchor-win.ps1"
if (Test-Path $anchorScript) {
    & $anchorScript -Action status -Distro $Distro -RepoWsl $repoWsl
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "WSL anchor status command returned non-zero."
    }
} else {
    Write-Output "WSL anchor script not found."
}

Write-Output ""
Write-Output "=== Windows Autostart Task ==="
switch (Get-AutostartTaskState) {
    "configured" { Write-Output "Autostart: CONFIGURED (AutoCompany-WSL-Start)" }
    "not_configured" { Write-Output "Autostart: NOT CONFIGURED" }
    "unavailable" { Write-Output "Autostart: schtasks unavailable" }
    default { Write-Output "Autostart: UNKNOWN (query failed)" }
}

Write-Output ""
Write-Output "=== Codex Auth Env ==="
$crsKey = Get-WslEnvValue -RepoWsl $repoWsl -Name "CRS_OAI_KEY"
if ($crsKey) {
    Write-Output "CRS_OAI_KEY: SET (length $($crsKey.Length))"
} else {
    Write-Output "CRS_OAI_KEY: NOT SET"
}

Write-Output ""
Write-Output "=== WSL Daemon (systemd --user) ==="
Invoke-WslCommand -RepoWsl $repoWsl -Command "systemctl --user cat auto-company.service >/dev/null 2>&1" -IgnoreExitCode
if ($script:LastWslExitCode -eq 0) {
    Invoke-WslCommand -RepoWsl $repoWsl -Command "systemctl --user is-active auto-company.service || true" -IgnoreExitCode
    Invoke-WslCommand -RepoWsl $repoWsl -Command "systemctl --user show auto-company.service -p MainPID -p ActiveState -p SubState --no-pager" -IgnoreExitCode
} else {
    Write-Output "auto-company.service: not installed"
}

Write-Output ""
Write-Output "=== Loop Status (monitor.sh) ==="
Invoke-WslCommand -RepoWsl $repoWsl -Command "make status" -IgnoreExitCode

exit 0



