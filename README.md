# win-config

Personal Windows post-reinstall setup: it installs a fixed list of applications through winget and sets the global Git identity. Nothing else.

## Scope

A **Setup run**:

- checks that it is running from an elevated PowerShell console and that the network is reachable;
- bootstraps WinGet through the official `Microsoft.WinGet.Client` module (pinned to `1.30.320`) when WinGet is missing;
- installs missing applications from `apps.psd1` and skips those already present (no upgrades, no reinstalls);
- keeps going after an individual installation failure, prints a summary and exits with a non-zero code if anything failed;
- verifies every application with `winget list` after installation;
- sets the global Git `user.name` and `user.email` when they are missing, and leaves an existing identity untouched;
- writes a transcript to `%TEMP%\win-config-<timestamp>.log`.

It deliberately does **not** activate Windows, change Windows Defender, debloat or tune Windows, or update already installed applications. Those steps stay manual.

## Requirements

- Windows 10 or Windows 11.
- An elevated (Administrator) PowerShell console.
- Internet access.

## Run a pinned release

The documented command runs a pinned release, not the tip of `main`. Run this from an elevated PowerShell console:

```powershell
$tmp = Join-Path $env:TEMP ('win-config-' + [guid]::NewGuid().ToString('N'))
$zip = "$tmp.zip"
New-Item -ItemType Directory -Path $tmp | Out-Null
Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/herm1t0/win-config/archive/refs/tags/v1.0.0.zip' -OutFile $zip
Expand-Archive -LiteralPath $zip -DestinationPath $tmp
$root = Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1
powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root.FullName 'install.ps1')
```

When a new release is tagged, update the tag in the URL. The exit code is `0` when no step failed, and `1` otherwise. The transcript path is printed at the end.

## Application list

Edit `apps.psd1` to add or remove entries:

```powershell
@{
    Applications = @(
        @{
            Name = 'Helium'
            Id   = 'ImputNet.Helium'
        }
    )
}
```

`Id` must be an exact winget package identifier. CI checks that every identifier still exists in the winget source on pull requests and once a week.

## Development

The repository uses Windows PowerShell 5.1-compatible syntax, Pester 5.9.2 and PSScriptAnalyzer 1.25.0. The setup logic lives in `WinConfig.psm1`; `install.ps1` is the entry point.

```powershell
Install-Module -Name Pester -RequiredVersion 5.9.2 -Scope CurrentUser -Force -SkipPublisherCheck
Install-Module -Name PSScriptAnalyzer -RequiredVersion 1.25.0 -Scope CurrentUser -Force
Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1
Invoke-Pester -Path .\tests -Output Detailed
```

Design decisions are recorded in `docs/adr/`; shared vocabulary lives in `GLOSSARY.md`.
