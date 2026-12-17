#Requires -Version 5.1

$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'WinConfig.psm1'
$applicationsPath = Join-Path -Path $PSScriptRoot -ChildPath 'apps.psd1'
Import-Module -Name $modulePath -Force -ErrorAction Stop

$logPath = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('win-config-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
$transcriptStarted = $false
$exitCode = 1

try {
    try {
        Start-Transcript -Path $logPath -Force -ErrorAction Stop | Out-Null
        $transcriptStarted = $true
    } catch {
        Write-Warning "Could not start transcript: $($_.Exception.Message)"
    }

    if (-not (Test-Administrator)) {
        Write-Host 'This script must be run from an elevated PowerShell console. Open PowerShell as Administrator and run it again.' -ForegroundColor Red
        $exitCode = 1
    } else {
        Write-Host 'Starting win-config setup...' -ForegroundColor Cyan
        $result = Invoke-SetupRun -ApplicationListPath $applicationsPath
        $exitCode = $result.ExitCode
        Write-SetupSummary -Result $result
    }
} catch {
    Write-Host "Setup aborted: $($_.Exception.Message)" -ForegroundColor Red
    $exitCode = 1
} finally {
    if ($transcriptStarted) {
        try {
            Stop-Transcript -ErrorAction Stop | Out-Null
        } catch {
            Write-Host "Could not stop transcript: $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
    Write-Host "Transcript: $logPath"
}

exit $exitCode
