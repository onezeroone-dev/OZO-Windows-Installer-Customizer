# Exit code tests: run a sandbox copy of the whole script with -File in a child process of the current edition.
# The sandbox copy has no #Requires line, a fake logger that prints to standard output, a fixed-drive Get-Volume, and a throwing stub for every other external command, which shadows the real cmdlet (powershell-pitfalls.md, "Exit codes and -WhatIf").
[Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSReviewUnusedParameter", "ScriptPath", Justification = "Pester container data; read in BeforeAll.")]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helpers that build fake state in memory and in TestDrive; they have no -WhatIf to honour.')]
Param (
    [Parameter(Mandatory = $false)][String] $ScriptPath = ""
)

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OWICTestSupport.ps1")
    $script:Target = $script:OWICScriptPath
    If ([String]::IsNullOrEmpty($ScriptPath) -eq $false) { $script:Target = $ScriptPath }

    Function New-OWICPathsConfiguration {
        # A configuration whose Paths validate, with the given jobs, written to TestDrive; returns its path
        Param ([Object[]] $Jobs = @())
        $Root = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath ("x-" + [Guid]::NewGuid().ToString("N"))
        $Temp = Join-Path -Path $Root -ChildPath "Temp"
        $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $Temp
        $Oscdimg = Join-Path -Path $Root -ChildPath "oscdimg.exe"
        [System.IO.File]::WriteAllBytes($Oscdimg, [Byte[]](1..4))
        return (New-OWICConfigurationFile -Configuration ([PSCustomObject]@{ Paths = [PSCustomObject]@{ TempDir = $Temp; OscdimgPath = $Oscdimg }; Jobs = $Jobs }))
    }
}

Describe "Exit codes" {
    It "E1: a missing configuration file exits with 1 (v0.1.0 exited with 0)" {
        $Run = Invoke-OWICSandbox -Path (New-OWICSandboxCopy -Path $script:Target) -Arguments @("-Configuration", (Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath "missing.json"))
        $Run.Output | Should -Match "Configuration file does not exists"
        $Run.ExitCode | Should -Be 1
    }
    It "E2: a valid configuration with no enabled jobs exits with 0" {
        $Run = Invoke-OWICSandbox -Path (New-OWICSandboxCopy -Path $script:Target) -Arguments @("-Configuration", (New-OWICPathsConfiguration))
        $Run.Output | Should -Match "Processed zero jobs"
        $Run.Output | Should -Not -Match "CANARY"
        $Run.ExitCode | Should -Be 0
    }
    It "E3: a job that fails validation exits with 1 (v0.1.0 exited with 0)" {
        $Run = Invoke-OWICSandbox -Path (New-OWICSandboxCopy -Path $script:Target) -Arguments @("-Configuration", (New-OWICPathsConfiguration -Jobs @([PSCustomObject]@{ Enabled = $true; Name = "bare" })))
        $Run.Output | Should -Match "The following jobs failed"
        $Run.ExitCode | Should -Be 1
    }
    It "E4: an exception that escapes the classes (here the logger) exits with 1 (v0.1.0 exited with 0)" {
        $Run = Invoke-OWICSandbox -Path (New-OWICSandboxCopy -Path $script:Target -LoggerThrows) -Arguments @("-Configuration", (New-OWICPathsConfiguration))
        $Run.Output | Should -Match "Logger unavailable"
        $Run.ExitCode | Should -Be 1
    }
    It "E5: -WhatIf validates a job, builds nothing and exits with 0" {
        $Job = New-OWICJobFixture | Select-Object -Property * -ExcludeProperty OscdimgPath, tempDir, noCleanup, tempFree
        $Run = Invoke-OWICSandbox -Path (New-OWICSandboxCopy -Path $script:Target) -Arguments @("-Configuration", (New-OWICPathsConfiguration -Jobs @($Job)), "-WhatIf")
        $Run.Output | Should -Match "What if: .*Build customized ISO"
        $Run.Output | Should -Match "were skipped"
        $Run.Output | Should -Not -Match "CANARY"
        $Run.ExitCode | Should -Be 0
    }
    It "E6: a job whose build fails exits with 1, and the stubs prove nothing real was mounted" {
        $Job = New-OWICJobFixture | Select-Object -Property * -ExcludeProperty OscdimgPath, tempDir, noCleanup, tempFree
        $Run = Invoke-OWICSandbox -Path (New-OWICSandboxCopy -Path $script:Target) -Arguments @("-Configuration", (New-OWICPathsConfiguration -Jobs @($Job)))
        $Run.Output | Should -Match "CANARY Mount-DiskImage"
        $Run.Output | Should -Match "Failed to mount source ISO"
        $Run.ExitCode | Should -Be 1
    }
}
