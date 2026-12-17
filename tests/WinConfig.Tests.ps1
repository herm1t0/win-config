BeforeAll {
    $script:RepositoryRoot = Split-Path -Parent $PSScriptRoot
    $script:AppsPath = Join-Path -Path $script:RepositoryRoot -ChildPath 'apps.psd1'
    Import-Module -Name (Join-Path -Path $script:RepositoryRoot -ChildPath 'WinConfig.psm1') -Force
}

Describe 'Get-ApplicationList' {
    It 'loads the shipped application list' {
        $applications = @(Get-ApplicationList -Path $script:AppsPath)
        $applications.Count | Should -BeGreaterThan 0
        foreach ($application in $applications) {
            $application.Name | Should -Not -BeNullOrEmpty
            $application.Id | Should -Not -BeNullOrEmpty
        }
        @($applications | Where-Object { $_.Id -eq 'ImputNet.Helium' }).Count | Should -Be 1
        @($applications | Select-Object -ExpandProperty Id -Unique).Count | Should -Be $applications.Count
    }

    It 'rejects duplicate identifiers' {
        $path = Join-Path -Path $TestDrive -ChildPath 'duplicates.psd1'
        @'
@{
    Applications = @(
        @{ Name = 'First'; Id = 'Example.Same' }
        @{ Name = 'Second'; Id = 'Example.Same' }
    )
}
'@ | Set-Content -LiteralPath $path -Encoding ASCII

        { Get-ApplicationList -Path $path } | Should -Throw -ExpectedMessage '*Duplicate application Id*'
    }

    It 'rejects an entry without an Id' {
        $path = Join-Path -Path $TestDrive -ChildPath 'missing-id.psd1'
        @'
@{
    Applications = @(
        @{ Name = 'Missing Id' }
    )
}
'@ | Set-Content -LiteralPath $path -Encoding ASCII

        { Get-ApplicationList -Path $path } | Should -Throw -ExpectedMessage '*Name and Id*'
    }

    It 'rejects an empty identifier' {
        $path = Join-Path -Path $TestDrive -ChildPath 'empty-id.psd1'
        @'
@{
    Applications = @(
        @{ Name = 'Empty Id'; Id = '   ' }
    )
}
'@ | Set-Content -LiteralPath $path -Encoding ASCII

        { Get-ApplicationList -Path $path } | Should -Throw -ExpectedMessage '*empty Id*'
    }

    It 'rejects a missing file' {
        { Get-ApplicationList -Path (Join-Path -Path $TestDrive -ChildPath 'does-not-exist.psd1') } | Should -Throw -ExpectedMessage '*not found*'
    }
}

Describe 'Install-Application' {
    BeforeAll {
        $script:SampleApplication = [PSCustomObject]@{
            Name = 'Sample Application'
            Id   = 'Example.Sample'
        }
    }

    It 'skips an already installed application' {
        Mock -ModuleName WinConfig -CommandName Test-ApplicationInstalled -MockWith { $true }
        Mock -ModuleName WinConfig -CommandName Invoke-WingetInstall -MockWith { 0 }

        $result = Install-Application -Application $script:SampleApplication

        $result.Status | Should -Be 'Skipped'
        Should -Invoke -ModuleName WinConfig -CommandName Invoke-WingetInstall -Times 0 -Exactly
    }

    It 'installs a missing application' {
        Mock -ModuleName WinConfig -CommandName Test-ApplicationInstalled -MockWith { $false }
        Mock -ModuleName WinConfig -CommandName Invoke-WingetInstall -MockWith { 0 }

        $result = Install-Application -Application $script:SampleApplication

        $result.Status | Should -Be 'Installed'
        Should -Invoke -ModuleName WinConfig -CommandName Invoke-WingetInstall -Times 1 -Exactly
    }

    It 'reports the exit code of a failed install' {
        Mock -ModuleName WinConfig -CommandName Test-ApplicationInstalled -MockWith { $false }
        Mock -ModuleName WinConfig -CommandName Invoke-WingetInstall -MockWith { 7 }

        $result = Install-Application -Application $script:SampleApplication

        $result.Status | Should -Be 'Failed'
        $result.Detail | Should -Match '7'
    }
}

Describe 'Set-GitUserIdentity' {
    BeforeEach {
        Mock -ModuleName WinConfig -CommandName Resolve-GitExecutable -MockWith { 'C:\Git\cmd\git.exe' }
    }

    It 'skips when name and email are already configured' {
        Mock -ModuleName WinConfig -CommandName Get-GitConfigValue -ParameterFilter { $Key -eq 'user.name' } -MockWith { 'Existing User' }
        Mock -ModuleName WinConfig -CommandName Get-GitConfigValue -ParameterFilter { $Key -eq 'user.email' } -MockWith { 'user@example.com' }
        Mock -ModuleName WinConfig -CommandName Set-GitConfigValue -MockWith { $true }
        Mock -ModuleName WinConfig -CommandName Read-Host -MockWith { 'should not be prompted' }

        $result = Set-GitUserIdentity

        $result.Status | Should -Be 'Skipped'
        Should -Invoke -ModuleName WinConfig -CommandName Set-GitConfigValue -Times 0 -Exactly
        Should -Invoke -ModuleName WinConfig -CommandName Read-Host -Times 0 -Exactly
    }

    It 'prompts for and sets only the missing email' {
        Mock -ModuleName WinConfig -CommandName Get-GitConfigValue -ParameterFilter { $Key -eq 'user.name' } -MockWith { 'Existing User' }
        Mock -ModuleName WinConfig -CommandName Get-GitConfigValue -ParameterFilter { $Key -eq 'user.email' } -MockWith { $null }
        Mock -ModuleName WinConfig -CommandName Read-Host -MockWith { 'user@example.com' }
        Mock -ModuleName WinConfig -CommandName Set-GitConfigValue -MockWith { $true }

        $result = Set-GitUserIdentity

        $result.Status | Should -Be 'Configured'
        Should -Invoke -ModuleName WinConfig -CommandName Set-GitConfigValue -Times 1 -Exactly
        Should -Invoke -ModuleName WinConfig -CommandName Read-Host -Times 1 -Exactly
    }

    It 'fails when git is not available' {
        Mock -ModuleName WinConfig -CommandName Resolve-GitExecutable -MockWith { $null }

        $result = Set-GitUserIdentity

        $result.Status | Should -Be 'Failed'
    }
}

Describe 'Invoke-SetupRun' {
    BeforeEach {
        Mock -ModuleName WinConfig -CommandName Test-InternetConnection -MockWith { $true }
        Mock -ModuleName WinConfig -CommandName Test-WinGetInstallation -MockWith { $true }
        Mock -ModuleName WinConfig -CommandName Get-ApplicationList -MockWith {
            @(
                [PSCustomObject]@{ Name = 'First'; Id = 'Example.First' }
                [PSCustomObject]@{ Name = 'Second'; Id = 'Example.Second' }
            )
        }
        Mock -ModuleName WinConfig -CommandName Set-GitUserIdentity -MockWith {
            [PSCustomObject]@{ Status = 'Skipped'; Detail = 'Already configured.' }
        }
    }

    It 'returns zero when every application succeeds' {
        Mock -ModuleName WinConfig -CommandName Test-ApplicationInstalled -MockWith { $true }
        Mock -ModuleName WinConfig -CommandName Install-Application -ParameterFilter { $Application.Id -eq 'Example.First' } -MockWith {
            [PSCustomObject]@{ Name = 'First'; Id = 'Example.First'; Status = 'Installed'; Detail = 'Installed successfully.' }
        }
        Mock -ModuleName WinConfig -CommandName Install-Application -ParameterFilter { $Application.Id -eq 'Example.Second' } -MockWith {
            [PSCustomObject]@{ Name = 'Second'; Id = 'Example.Second'; Status = 'Installed'; Detail = 'Installed successfully.' }
        }

        $result = Invoke-SetupRun -ApplicationListPath 'test'

        $result.ExitCode | Should -Be 0
        @($result.ApplicationResults).Count | Should -Be 2
        @($result.Failures).Count | Should -Be 0
    }

    It 'continues after a failed installation and returns exit code 1' {
        Mock -ModuleName WinConfig -CommandName Test-ApplicationInstalled -MockWith { $true }
        Mock -ModuleName WinConfig -CommandName Install-Application -ParameterFilter { $Application.Id -eq 'Example.First' } -MockWith {
            [PSCustomObject]@{ Name = 'First'; Id = 'Example.First'; Status = 'Installed'; Detail = 'Installed successfully.' }
        }
        Mock -ModuleName WinConfig -CommandName Install-Application -ParameterFilter { $Application.Id -eq 'Example.Second' } -MockWith {
            [PSCustomObject]@{ Name = 'Second'; Id = 'Example.Second'; Status = 'Failed'; Detail = 'winget exited with code 1.' }
        }

        $result = Invoke-SetupRun -ApplicationListPath 'test'

        $result.ExitCode | Should -Be 1
        @($result.ApplicationResults).Count | Should -Be 2
        @($result.Failures).Count | Should -Be 1
        $result.Failures[0] | Should -Match 'Example.Second'
    }

    It 'marks an application as failed when it is missing after verification' {
        Mock -ModuleName WinConfig -CommandName Test-ApplicationInstalled -ParameterFilter { $Id -eq 'Example.First' } -MockWith { $true }
        Mock -ModuleName WinConfig -CommandName Test-ApplicationInstalled -ParameterFilter { $Id -eq 'Example.Second' } -MockWith { $false }
        Mock -ModuleName WinConfig -CommandName Install-Application -ParameterFilter { $Application.Id -eq 'Example.First' } -MockWith {
            [PSCustomObject]@{ Name = 'First'; Id = 'Example.First'; Status = 'Installed'; Detail = 'Installed successfully.' }
        }
        Mock -ModuleName WinConfig -CommandName Install-Application -ParameterFilter { $Application.Id -eq 'Example.Second' } -MockWith {
            [PSCustomObject]@{ Name = 'Second'; Id = 'Example.Second'; Status = 'Installed'; Detail = 'Installed successfully.' }
        }

        $result = Invoke-SetupRun -ApplicationListPath 'test'

        $result.ExitCode | Should -Be 1
        ($result.ApplicationResults | Where-Object { $_.Id -eq 'Example.Second' }).Status | Should -Be 'Failed'
    }

    It 'stops before installing applications when there is no internet connection' {
        Mock -ModuleName WinConfig -CommandName Test-InternetConnection -MockWith { $false }
        Mock -ModuleName WinConfig -CommandName Install-Application -MockWith {
            [PSCustomObject]@{ Name = 'First'; Id = 'Example.First'; Status = 'Installed'; Detail = 'Installed successfully.' }
        }

        $result = Invoke-SetupRun -ApplicationListPath 'test'

        $result.ExitCode | Should -Be 1
        @($result.ApplicationResults).Count | Should -Be 0
        Should -Invoke -ModuleName WinConfig -CommandName Install-Application -Times 0 -Exactly
    }

    It 'fails when WinGet cannot be bootstrapped' {
        Mock -ModuleName WinConfig -CommandName Test-WinGetInstallation -MockWith { $false }
        Mock -ModuleName WinConfig -CommandName Install-WinGet -MockWith { $false }

        $result = Invoke-SetupRun -ApplicationListPath 'test'

        $result.ExitCode | Should -Be 1
        (@($result.Failures) -join ' ') | Should -Match 'WinGet'
    }
}
