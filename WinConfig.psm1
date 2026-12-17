$script:ModuleRoot = $PSScriptRoot

Set-StrictMode -Version 2.0

function Test-Administrator {
    [CmdletBinding()]
    param()

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Update-SessionPath {
    [CmdletBinding()]
    param()

    $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $currentEntries = @($env:Path -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $newEntries = [System.Collections.Generic.List[string]]::new()

    foreach ($source in @($machinePath, $userPath)) {
        if ([string]::IsNullOrWhiteSpace($source)) {
            continue
        }
        foreach ($entry in ($source -split ';')) {
            if ([string]::IsNullOrWhiteSpace($entry)) {
                continue
            }
            if (($currentEntries -contains $entry) -or ($newEntries -contains $entry)) {
                continue
            }
            $newEntries.Add($entry)
        }
    }

    if ($newEntries.Count -gt 0) {
        $env:Path = (@($currentEntries) + @($newEntries.ToArray())) -join ';'
    }
}

function Test-InternetConnection {
    [CmdletBinding()]
    param(
        [string]$Uri = 'https://github.com/robots.txt',
        [int]$TimeoutSec = 15
    )

    try {
        $response = Invoke-WebRequest -Uri $Uri -UseBasicParsing -TimeoutSec $TimeoutSec -ErrorAction Stop
        return ($response.StatusCode -ge 200 -and $response.StatusCode -lt 400)
    } catch {
        Write-Verbose "Internet check failed for $Uri`: $($_.Exception.Message)"
        return $false
    }
}

function Test-WinGetInstallation {
    [CmdletBinding()]
    param()

    if (-not (Get-Command -Name winget -ErrorAction SilentlyContinue)) {
        return $false
    }

    try {
        $null = & winget --version 2>&1
        return ($LASTEXITCODE -eq 0)
    } catch {
        Write-Verbose "WinGet check failed: $($_.Exception.Message)"
        return $false
    }
}

function Install-WinGet {
    [CmdletBinding()]
    param()

    try {
        Write-Host 'Installing the Microsoft.WinGet.Client module...' -ForegroundColor Yellow
        if (Get-Command -Name Install-PackageProvider -ErrorAction SilentlyContinue) {
            Install-PackageProvider -Name NuGet -Force -ErrorAction Stop | Out-Null
        }
        Install-Module -Name Microsoft.WinGet.Client -RequiredVersion '1.30.320' -Force -Repository PSGallery -ErrorAction Stop | Out-Null
        Import-Module -Name Microsoft.WinGet.Client -RequiredVersion '1.30.320' -Force -ErrorAction Stop
        Write-Host 'Repairing WinGet...' -ForegroundColor Yellow
        Repair-WinGetPackageManager -AllUsers -ErrorAction Stop
        Update-SessionPath
        return (Test-WinGetInstallation)
    } catch {
        Write-Warning "Failed to install WinGet: $($_.Exception.Message)"
        return $false
    }
}

function Get-ApplicationList {
    [CmdletBinding()]
    param(
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        $Path = Join-Path -Path $script:ModuleRoot -ChildPath 'apps.psd1'
    }

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Application list not found: $Path"
    }

    $data = Import-PowerShellDataFile -LiteralPath $Path
    if (($null -eq $data) -or ($data -isnot [hashtable]) -or (-not $data.ContainsKey('Applications'))) {
        throw "Application list must define an 'Applications' key: $Path"
    }

    $entries = @($data.Applications)
    if ($entries.Count -eq 0) {
        throw "Application list is empty: $Path"
    }

    $seen = @{}
    $result = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in $entries) {
        if ($entry -isnot [System.Collections.IDictionary]) {
            throw "Application entries must be hashtables: $Path"
        }
        if ((-not $entry.Contains('Name')) -or (-not $entry.Contains('Id'))) {
            throw "Application entries must contain Name and Id: $Path"
        }

        $name = [string]$entry.Name
        $id = [string]$entry.Id
        if ([string]::IsNullOrWhiteSpace($name)) {
            throw "Application entry has an empty Name: $Path"
        }
        if ([string]::IsNullOrWhiteSpace($id)) {
            throw "Application entry '$name' has an empty Id: $Path"
        }
        if ($seen.ContainsKey($id)) {
            throw "Duplicate application Id '$id' in $Path"
        }

        $seen[$id] = $true
        $result.Add([PSCustomObject]@{
            Name = $name
            Id   = $id
        })
    }

    return $result.ToArray()
}

function Invoke-WingetList {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Id
    )

    $null = & winget list --id $Id --exact --disable-interactivity --accept-source-agreements 2>&1
    return $LASTEXITCODE
}

function Test-ApplicationInstalled {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Id
    )

    try {
        return ((Invoke-WingetList -Id $Id) -eq 0)
    } catch {
        Write-Verbose "Could not query installed state for '$Id': $($_.Exception.Message)"
        return $false
    }
}

function Invoke-WingetInstall {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Id
    )

    & winget install --id $Id --exact --source winget --silent --disable-interactivity --accept-source-agreements --accept-package-agreements | Out-Host
    return $LASTEXITCODE
}

function Install-Application {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Application
    )

    if (Test-ApplicationInstalled -Id $Application.Id) {
        Write-Host "Skipping $($Application.Name) ($($Application.Id)): already installed." -ForegroundColor DarkGray
        return [PSCustomObject]@{
            Name   = $Application.Name
            Id     = $Application.Id
            Status = 'Skipped'
            Detail = 'Already installed.'
        }
    }

    Write-Host "Installing $($Application.Name) ($($Application.Id))..." -ForegroundColor Yellow
    $exitCode = Invoke-WingetInstall -Id $Application.Id
    if ($exitCode -ne 0) {
        return [PSCustomObject]@{
            Name   = $Application.Name
            Id     = $Application.Id
            Status = 'Failed'
            Detail = "winget exited with code $exitCode."
        }
    }

    return [PSCustomObject]@{
        Name   = $Application.Name
        Id     = $Application.Id
        Status = 'Installed'
        Detail = 'Installed successfully.'
    }
}

function Resolve-GitExecutable {
    [CmdletBinding()]
    param()

    Update-SessionPath
    $command = Get-Command -Name git.exe -ErrorAction SilentlyContinue
    if ($command) {
        return $command.Source
    }

    $programFiles = [Environment]::GetEnvironmentVariable('ProgramFiles')
    $programFilesX86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
    $candidates = @()
    if (-not [string]::IsNullOrWhiteSpace($programFiles)) {
        $candidates += Join-Path -Path $programFiles -ChildPath 'Git\cmd\git.exe'
    }
    if (-not [string]::IsNullOrWhiteSpace($programFilesX86)) {
        $candidates += Join-Path -Path $programFilesX86 -ChildPath 'Git\cmd\git.exe'
    }

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return $candidate
        }
    }

    return $null
}

function Get-GitConfigValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$GitPath,
        [Parameter(Mandatory = $true)]
        [string]$Key
    )

    $value = & $GitPath config --global --get $Key 2>$null
    if ($LASTEXITCODE -ne 0) {
        return $null
    }

    $text = ($value | Out-String).Trim()
    if ([string]::IsNullOrWhiteSpace($text)) {
        return $null
    }
    return $text
}

function Set-GitConfigValue {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$GitPath,
        [Parameter(Mandatory = $true)]
        [string]$Key,
        [Parameter(Mandatory = $true)]
        [string]$Value
    )

    $null = & $GitPath config --global $Key $Value 2>&1
    return ($LASTEXITCODE -eq 0)
}

function Set-GitUserIdentity {
    [CmdletBinding()]
    param()

    $gitPath = Resolve-GitExecutable
    if (-not $gitPath) {
        return [PSCustomObject]@{
            Status = 'Failed'
            Detail = 'git executable was not found.'
        }
    }

    $name = Get-GitConfigValue -GitPath $gitPath -Key 'user.name'
    $email = Get-GitConfigValue -GitPath $gitPath -Key 'user.email'

    if ($name -and $email) {
        $detail = "Already configured as '$name <$email>'; nothing changed."
        Write-Host "Git identity: $detail" -ForegroundColor DarkGray
        return [PSCustomObject]@{ Status = 'Skipped'; Detail = $detail }
    }

    $nameMissing = [string]::IsNullOrWhiteSpace($name)
    $emailMissing = [string]::IsNullOrWhiteSpace($email)

    if ($nameMissing) {
        $enteredName = Read-Host -Prompt 'Enter git user.name'
        if ([string]::IsNullOrWhiteSpace($enteredName)) {
            return [PSCustomObject]@{ Status = 'Failed'; Detail = 'git user.name was not provided.' }
        }
        $name = $enteredName.Trim()
    }
    if ($emailMissing) {
        $enteredEmail = Read-Host -Prompt 'Enter git user.email'
        if ([string]::IsNullOrWhiteSpace($enteredEmail)) {
            return [PSCustomObject]@{ Status = 'Failed'; Detail = 'git user.email was not provided.' }
        }
        $email = $enteredEmail.Trim()
    }

    if ($nameMissing -and (-not (Set-GitConfigValue -GitPath $gitPath -Key 'user.name' -Value $name))) {
        return [PSCustomObject]@{ Status = 'Failed'; Detail = 'Failed to set git user.name.' }
    }
    if ($emailMissing -and (-not (Set-GitConfigValue -GitPath $gitPath -Key 'user.email' -Value $email))) {
        return [PSCustomObject]@{ Status = 'Failed'; Detail = 'Failed to set git user.email.' }
    }

    $detail = "Configured as '$name <$email>'."
    Write-Host "Git identity: $detail" -ForegroundColor Green
    return [PSCustomObject]@{ Status = 'Configured'; Detail = $detail }
}

function Invoke-SetupRun {
    [CmdletBinding()]
    param(
        [string]$ApplicationListPath
    )

    if ([string]::IsNullOrWhiteSpace($ApplicationListPath)) {
        $ApplicationListPath = Join-Path -Path $script:ModuleRoot -ChildPath 'apps.psd1'
    }

    $failures = [System.Collections.Generic.List[string]]::new()

    Write-Host 'Checking internet connectivity...' -ForegroundColor Yellow
    if (-not (Test-InternetConnection)) {
        $failures.Add('No internet connection is available.')
        return [PSCustomObject]@{
            ExitCode           = 1
            ApplicationResults = @()
            GitIdentityResult  = $null
            Failures           = $failures.ToArray()
        }
    }
    Write-Host 'Internet connectivity OK.' -ForegroundColor Green

    if (-not (Test-WinGetInstallation)) {
        Write-Host 'WinGet was not found; bootstrapping it...' -ForegroundColor Yellow
        if (-not (Install-WinGet)) {
            $failures.Add('WinGet is not available and could not be installed.')
            return [PSCustomObject]@{
                ExitCode           = 1
                ApplicationResults = @()
                GitIdentityResult  = $null
                Failures           = $failures.ToArray()
            }
        }
    }
    Write-Host 'WinGet is available.' -ForegroundColor Green

    try {
        $applications = @(Get-ApplicationList -Path $ApplicationListPath)
    } catch {
        $failures.Add("Could not load the application list: $($_.Exception.Message)")
        return [PSCustomObject]@{
            ExitCode           = 1
            ApplicationResults = @()
            GitIdentityResult  = $null
            Failures           = $failures.ToArray()
        }
    }

    $applicationResults = [System.Collections.Generic.List[object]]::new()
    foreach ($application in $applications) {
        try {
            $result = Install-Application -Application $application
        } catch {
            $result = [PSCustomObject]@{
                Name   = $application.Name
                Id     = $application.Id
                Status = 'Failed'
                Detail = $_.Exception.Message
            }
        }
        $applicationResults.Add($result)
        if ($result.Status -eq 'Failed') {
            Write-Warning ("Failed to install {0} ({1}): {2}" -f $result.Name, $result.Id, $result.Detail)
        }
    }

    foreach ($application in $applications) {
        $result = $applicationResults | Where-Object { $_.Id -eq $application.Id } | Select-Object -First 1
        if (-not $result) {
            continue
        }
        if (Test-ApplicationInstalled -Id $application.Id) {
            continue
        }
        if ($result.Status -ne 'Failed') {
            $result.Status = 'Failed'
            $result.Detail = 'Not detected by winget after the setup run.'
        }
    }

    $gitIdentityResult = $null
    try {
        $gitIdentityResult = Set-GitUserIdentity
    } catch {
        $gitIdentityResult = [PSCustomObject]@{ Status = 'Failed'; Detail = $_.Exception.Message }
    }

    foreach ($result in $applicationResults) {
        if ($result.Status -eq 'Failed') {
            $failures.Add(("{0} ({1}): {2}" -f $result.Name, $result.Id, $result.Detail))
        }
    }
    if ($gitIdentityResult.Status -eq 'Failed') {
        $failures.Add("Git identity: $($gitIdentityResult.Detail)")
    }

    $exitCode = 0
    if ($failures.Count -gt 0) {
        $exitCode = 1
    }

    return [PSCustomObject]@{
        ExitCode           = $exitCode
        ApplicationResults = $applicationResults.ToArray()
        GitIdentityResult  = $gitIdentityResult
        Failures           = $failures.ToArray()
    }
}

function Write-SetupSummary {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Result
    )

    Write-Host ''
    Write-Host 'Setup summary:' -ForegroundColor Cyan
    foreach ($item in @($Result.ApplicationResults)) {
        if ($null -eq $item) {
            continue
        }
        $color = 'Green'
        switch ($item.Status) {
            'Failed' { $color = 'Red' }
            'Skipped' { $color = 'DarkGray' }
        }
        Write-Host ("  [{0}] {1} ({2}): {3}" -f $item.Status, $item.Name, $item.Id, $item.Detail) -ForegroundColor $color
    }

    if ($Result.GitIdentityResult) {
        $color = 'Green'
        switch ($Result.GitIdentityResult.Status) {
            'Failed' { $color = 'Red' }
            'Skipped' { $color = 'DarkGray' }
        }
        Write-Host ("  [Git identity: {0}] {1}" -f $Result.GitIdentityResult.Status, $Result.GitIdentityResult.Detail) -ForegroundColor $color
    }

    if (@($Result.Failures).Count -gt 0) {
        Write-Host 'Failures:' -ForegroundColor Red
        foreach ($failure in @($Result.Failures)) {
            Write-Host ("  - {0}" -f $failure) -ForegroundColor Red
        }
    }

    if ($Result.ExitCode -eq 0) {
        Write-Host 'Setup completed successfully.' -ForegroundColor Green
    } else {
        Write-Host 'Setup finished with failures.' -ForegroundColor Red
    }
}
