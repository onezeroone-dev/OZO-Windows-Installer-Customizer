# Configuration and environment tests: OWICJson's helpers, and OWICMain's validation of the JSON file, Paths, enabled jobs, reporting and exit code.
# The classes are loaded into a test module; every external command is mocked fail-closed, and the logger is a fake.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Mock bodies record calls in one global (powershell-pitfalls.md).')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSReviewUnusedParameter", "ScriptPath", Justification = "Pester container data; read in BeforeAll.")]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helpers that build fake state in memory and in TestDrive; they have no -WhatIf to honour.')]
Param (
    [Parameter(Mandatory = $false)][String] $ScriptPath = ""
)

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OWICTestSupport.ps1")
    $script:Target = $script:OWICScriptPath
    If ([String]::IsNullOrEmpty($ScriptPath) -eq $false) { $script:Target = $ScriptPath }
    $script:M = Import-OWICUnderTest -Path $script:Target

    Function New-OWICValidConfiguration {
        # A configuration whose Paths validate (TempDir and oscdimg.exe in TestDrive) with the given jobs
        Param ([Object[]] $Jobs = @())
        $Root = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath ("paths-" + [Guid]::NewGuid().ToString("N"))
        $Temp = Join-Path -Path $Root -ChildPath "Temp"
        $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $Temp
        $Oscdimg = Join-Path -Path $Root -ChildPath "oscdimg.exe"
        [System.IO.File]::WriteAllBytes($Oscdimg, [Byte[]](1..4))
        return [PSCustomObject]@{ Paths = [PSCustomObject]@{ TempDir = $Temp; OscdimgPath = $Oscdimg }; Jobs = $Jobs }
    }
    Function Get-OWICLogText {
        # All logged messages of a main object, joined
        Param ($Main)
        return (@($Main.ozoLogger.Entries | ForEach-Object { $_.Level + ": " + $_.Message }) -join "`n")
    }
}

Describe "OWICJson helpers" {
    It "Normalize adds missing properties with a null value and keeps existing ones" {
        $Result = & (Get-Module -Name $script:M) { [OWICJson]::Normalize([PSCustomObject]@{ a = 1 }, @("a", "b")) }
        $Result.a | Should -Be 1
        $Result.PSObject.Properties["b"] | Should -Not -BeNullOrEmpty
        $Result.b | Should -BeNullOrEmpty
    }
    It "Normalize replaces <Name> with an empty object holding the names" -ForEach @(
        @{ Name = "null"; Value = $null },
        @{ Name = "a string"; Value = "text" },
        @{ Name = "a number"; Value = 5 },
        @{ Name = "an array"; Value = @(1, 2) }
    ) {
        $Result = & (Get-Module -Name $script:M) { Param ($V) [OWICJson]::Normalize($V, @("Paths")) } $Value
        @($Result.PSObject.Properties.Name) | Should -Be @("Paths")
    }
    It "List returns <Expected> non-empty strings for <Name>" -ForEach @(
        @{ Name = "null"; Value = $null; Expected = 0 },
        @{ Name = "a single string"; Value = "C:\Drivers"; Expected = 1 },
        @{ Name = "a list with empty entries"; Value = @("a", "", $null, "b"); Expected = 2 },
        @{ Name = "an empty list"; Value = @(); Expected = 0 }
    ) {
        $Result = & (Get-Module -Name $script:M) { Param ($V) , [OWICJson]::List($V) } $Value
        @($Result).Count | Should -Be $Expected
    }
}

Describe "OWICMain configuration validation" {
    BeforeEach {
        Set-OWICFailClosedMock -ModuleName $script:M
        Mock -ModuleName $script:M -CommandName Get-Volume -MockWith { [PSCustomObject]@{ DriveType = "Fixed"; SizeRemaining = [Int64]1TB } }
    }
    It "C1: a missing configuration file is reported and fails" {
        $Main = New-OWICMain -ModuleName $script:M -Configuration (Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath "missing.json")
        Get-OWICLogText $Main | Should -Match "Configuration file does not exists or is not accessible\."
        $Main.Validates | Should -BeFalse
        $Main.ExitCode() | Should -Be 1
    }
    It "C2: an empty -Configuration is reported as missing, not thrown" {
        $Main = New-OWICMain -ModuleName $script:M -Configuration ""
        Get-OWICLogText $Main | Should -Match "Configuration file does not exists"
        $Main.ExitCode() | Should -Be 1
    }
    It "C3: invalid JSON is reported and fails" {
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Text "{ not json")
        Get-OWICLogText $Main | Should -Match "Invalid JSON\."
        $Main.ExitCode() | Should -Be 1
    }
    It "C4: a configuration without Paths reports both paths and doesn't throw under StrictMode" {
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Text '{ "Jobs": [] }')
        $Log = Get-OWICLogText $Main
        $Log | Should -Match "Temporary directory does not exist\."
        $Log | Should -Match "Did not find oscdimg\.exe\."
        $Main.ExitCode() | Should -Be 1
    }
    It "C5: a missing oscdimg.exe fails validation (Test-Path doesn't throw, so v0.1.0 missed it)" {
        $Configuration = New-OWICValidConfiguration
        $Configuration.Paths.OscdimgPath = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath "no-such\oscdimg.exe"
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration $Configuration)
        Get-OWICLogText $Main | Should -Match "Did not find oscdimg\.exe\."
        $Main.Validates | Should -BeFalse
    }
    It "C6: a missing temporary directory fails validation" {
        $Configuration = New-OWICValidConfiguration
        $Configuration.Paths.TempDir = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath "no-such-temp"
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration $Configuration)
        Get-OWICLogText $Main | Should -Match "Temporary directory does not exist\."
        $Main.Validates | Should -BeFalse
    }
    It "C7: a temporary directory path with spaces fails validation" {
        $Configuration = New-OWICValidConfiguration
        $Spaced = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath "with space"
        $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $Spaced -Force
        $Configuration.Paths.TempDir = $Spaced
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration $Configuration)
        Get-OWICLogText $Main | Should -Match "cannot contain spaces"
        $Main.Validates | Should -BeFalse
    }
    It "C8: a temporary directory on a drive that isn't fixed fails validation" {
        Mock -ModuleName $script:M -CommandName Get-Volume -MockWith { [PSCustomObject]@{ DriveType = "Removable"; SizeRemaining = [Int64]1TB } }
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration))
        Get-OWICLogText $Main | Should -Match "not on a fixed drive"
        $Main.Validates | Should -BeFalse
    }
    It "C9: valid paths and no enabled jobs report zero jobs and exit with 0" {
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration))
        $Main.Validates | Should -BeTrue
        Get-OWICLogText $Main | Should -Match "Processed zero jobs\."
        $Main.ExitCode() | Should -Be 0
    }
    It "C10: only jobs with Enabled true (or the string true) become jobs; a job without Enabled is ignored" {
        $Jobs = @(
            [PSCustomObject]@{ Enabled = $true; Name = "on" },
            [PSCustomObject]@{ Enabled = "true"; Name = "string on" },
            [PSCustomObject]@{ Enabled = $false; Name = "off" },
            [PSCustomObject]@{ Name = "no Enabled key" }
        )
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration -Jobs $Jobs))
        @($Main.Jobs | ForEach-Object { $_.Json.Name }) | Should -Be @("on", "string on")
    }
    It "C11: an enabled job missing every optional key fails validation with messages instead of stopping the script" {
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration -Jobs @([PSCustomObject]@{ Enabled = $true; Name = "bare" })))
        @($Main.Jobs).Count | Should -Be 1
        $Main.Jobs[0].Validates | Should -BeFalse
        ($Main.Jobs[0].Messages -join "`n") | Should -Match "missing sourceISOPath"
        Get-OWICLogText $Main | Should -Match "The following jobs failed:\r\nbare"
        $Main.ExitCode() | Should -Be 1
    }
    It "C12: the example configuration parses; its paths don't exist here, so it fails validation without errors" {
        $Main = New-OWICMain -ModuleName $script:M -Configuration $script:OWICExampleConfiguration
        $Log = Get-OWICLogText $Main
        $Log | Should -Not -Match "Invalid JSON"
        $Main.Json.Jobs.Count | Should -Be 2
        $Main.Json.Jobs[0].Files.answerPath | Should -BeLike "*Answer Files*"
    }
    It "C13: the example configuration uses every key the script reads" {
        $Json = Get-Content -LiteralPath $script:OWICExampleConfiguration -Raw | ConvertFrom-Json
        @($Json.Paths.PSObject.Properties.Name) | Should -Be @("TempDir", "OscdimgPath")
        ForEach ($Job in $Json.Jobs) {
            @($Job.PSObject.Properties.Name) | Should -Be @("Enabled", "Name", "OSName", "Version", "Edition", "Feature", "Build", "Files", "Drivers", "removeAppxProvisionedPackages")
            @($Job.Files.PSObject.Properties.Name) | Should -Be @("answerPath", "sourceISOPath", "logoPath", "iconPath", "wallpaperPath")
        }
    }
}

Describe "OWICMain -WhatIf and -Confirm" {
    BeforeEach {
        Set-OWICFailClosedMock -ModuleName $script:M
        Mock -ModuleName $script:M -CommandName Get-Volume -MockWith { [PSCustomObject]@{ DriveType = "Fixed"; SizeRemaining = [Int64]1TB } }
    }
    It "W1: a valid job that ShouldProcess declines is skipped: nothing is mounted, it isn't a failure, and the exit code is 0" {
        # The keys OWICMain adds itself are left out of the file
        $Job = New-OWICJobFixture | Select-Object -Property * -ExcludeProperty OscdimgPath, tempDir, noCleanup, tempFree
        $Configuration = New-OWICValidConfiguration -Jobs @($Job)
        $Cmdlet = [PSCustomObject]@{ Targets = [System.Collections.Generic.List[String]]::new() }
        Add-Member -InputObject $Cmdlet -MemberType ScriptMethod -Name ShouldProcess -Value { Param ($Target, $Action) $this.Targets.Add($Target + "|" + $Action); return $false }
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration $Configuration) -Cmdlet $Cmdlet
        $Main.Jobs[0].Validates | Should -BeTrue
        $Main.Jobs[0].Skipped | Should -BeTrue
        $Cmdlet.Targets | Should -Be @(($Main.Jobs[0].targetISOPath + "|Build customized ISO"))
        @(Get-OWICCall -Command "Mount-DiskImage").Count | Should -Be 0
        @(Get-OWICCall -Command "New-Item").Count | Should -Be 0
        $Log = Get-OWICLogText $Main
        $Log | Should -Match "were skipped"
        $Log | Should -Not -Match "Successfully processed"
        $Main.ExitCode() | Should -Be 0
    }
}

Describe "OWICMain permission and signature warnings (PaulBlart H1 and L1)" {
    BeforeEach {
        Set-OWICFailClosedMock -ModuleName $script:M
        Mock -ModuleName $script:M -CommandName Get-Volume -MockWith { [PSCustomObject]@{ DriveType = "Fixed"; SizeRemaining = [Int64]1TB } }
        $script:Decline = [PSCustomObject]@{ Targets = [System.Collections.Generic.List[String]]::new() }
        Add-Member -InputObject $script:Decline -MemberType ScriptMethod -Name ShouldProcess -Value { Param ($Target, $Action) $this.Targets.Add($Target + "|" + $Action); return $false }
    }
    BeforeAll {
        Function Get-OWICWarning {
            # The warning messages a main object logged
            Param ($Main)
            return @($Main.ozoLogger.Entries | Where-Object { $_.Level -eq "Warning" } | ForEach-Object { $_.Message })
        }
        Function Get-OWICAccountName {
            # The account name Get-OZOAclWriter reports for a SID: translated in the system's language, or the SID itself
            Param ([String] $Sid)
            Try { return ([System.Security.Principal.SecurityIdentifier]$Sid).Translate([System.Security.Principal.NTAccount]).Value } Catch { return $Sid }
        }
        Function Get-OWICWriterWarning {
            # The writable-input warning text for a description, a path and the writers' names
            Param ([String] $Description, [String] $Path, [String] $Names)
            return ("The " + $Description + " " + $Path + " can be changed by " + $Names + ". Whoever can change it controls what this script runs as Administrator or puts into the image. Allow only Administrators and SYSTEM to write to it.")
        }
        $script:CurrentSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        # A SID that names no account here, so it is reported as the SID itself
        $script:StrangerSid = "S-1-5-21-1111111111-2222222222-3333333333-1001"
        # A real certificate in memory, valid but not from Microsoft, for a signature whose status is Valid (CertificateRequest needs .NET Framework 4.7.2 or later on 5.1)
        $Key = [System.Security.Cryptography.RSA]::Create(2048)
        $Request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new([System.Security.Cryptography.X509Certificates.X500DistinguishedName]::new("CN=Contoso Tools, O=Contoso Ltd"), $Key, [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $script:ContosoCertificate = $Request.CreateSelfSigned([DateTimeOffset]::Now.AddDays(-1), [DateTimeOffset]::Now.AddDays(1))
    }
    It "A1: admin-only permissions and a valid signature log no warning" {
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration))
        @(Get-OWICWarning $Main | Where-Object { $_ -notmatch "Processed zero jobs" }).Count | Should -Be 0
        $Main.ExitCode() | Should -Be 0
    }
    It "A2: a configuration file that <Name> can change logs a warning naming it, and validation still passes" -ForEach @(
        @{ Name = "Users"; Sid = "S-1-5-32-545" },
        @{ Name = "Authenticated Users"; Sid = "S-1-5-11" },
        @{ Name = "Everyone"; Sid = "S-1-1-0" },
        @{ Name = "INTERACTIVE"; Sid = "S-1-5-4" }
    ) {
        $Path = New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration)
        $script:WriterSid = $Sid
        $script:ConfigPath = $Path
        Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { New-OWICFakeAcl -Writers @($script:WriterSid) } -ParameterFilter { [String]$LiteralPath -eq $script:ConfigPath }
        $Main = New-OWICMain -ModuleName $script:M -Configuration $Path
        $Warnings = @(Get-OWICWarning $Main | Where-Object { $_ -like "The configuration file *" })
        $Warnings.Count | Should -Be 1
        $Warnings[0] | Should -Be (Get-OWICWriterWarning -Description "configuration file" -Path $Path -Names (Get-OWICAccountName -Sid $Sid))
        $Main.Validates | Should -BeTrue
        $Main.ExitCode() | Should -Be 0
    }
    It "A3: read-only access and deny entries for broad principals log no warning" {
        $Path = New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration)
        Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { New-OWICFakeAcl -Readers @("S-1-5-32-545", "S-1-5-11") }
        $Main = New-OWICMain -ModuleName $script:M -Configuration $Path
        @(Get-OWICWarning $Main | Where-Object { $_ -like "*can be changed by*" }).Count | Should -Be 0
        Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { New-OWICFakeAcl -Writers @("S-1-1-0") -Deny }
        $Main = New-OWICMain -ModuleName $script:M -Configuration $Path
        @(Get-OWICWarning $Main | Where-Object { $_ -like "*can be changed by*" }).Count | Should -Be 0
    }
    It "A4: several broad writers are named once each" {
        Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { New-OWICFakeAcl -Writers @("S-1-5-11", "S-1-5-32-545", "S-1-5-11") }
        $Path = New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration)
        $Main = New-OWICMain -ModuleName $script:M -Configuration $Path
        $Names = @((Get-OWICAccountName -Sid "S-1-5-11"), (Get-OWICAccountName -Sid "S-1-5-32-545"))
        @(Get-OWICWarning $Main | Where-Object { $_ -like "The configuration file *" })[0] | Should -BeIn @((Get-OWICWriterWarning -Description "configuration file" -Path $Path -Names ($Names -join ", ")), (Get-OWICWriterWarning -Description "configuration file" -Path $Path -Names ($Names[1] + ", " + $Names[0])))
    }
    It "A5: a writable oscdimg.exe logs a warning" {
        $Configuration = New-OWICValidConfiguration
        $script:Oscdimg = $Configuration.Paths.OscdimgPath
        Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { New-OWICFakeAcl -Writers @("S-1-5-32-545") } -ParameterFilter { [String]$LiteralPath -eq $script:Oscdimg }
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration $Configuration)
        @(Get-OWICWarning $Main) | Should -Contain (Get-OWICWriterWarning -Description "oscdimg.exe" -Path $script:Oscdimg -Names (Get-OWICAccountName -Sid "S-1-5-32-545"))
        $Main.Validates | Should -BeTrue
    }
    It "A6: a writable answer file and drivers folder each log a warning, and the job still validates" {
        $Job = New-OWICJobFixture | Select-Object -Property * -ExcludeProperty OscdimgPath, tempDir, noCleanup, tempFree
        $script:Writable = @($Job.Files.answerPath, $Job.Drivers[0])
        Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { New-OWICFakeAcl -Writers @("S-1-5-11") } -ParameterFilter { $script:Writable -contains [String]$LiteralPath }
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration -Jobs @($Job))) -Cmdlet $script:Decline
        $Warnings = @(Get-OWICWarning $Main)
        $Warnings | Should -Contain (Get-OWICWriterWarning -Description "answer file" -Path $Job.Files.answerPath -Names (Get-OWICAccountName -Sid "S-1-5-11"))
        $Warnings | Should -Contain (Get-OWICWriterWarning -Description "drivers folder" -Path $Job.Drivers[0] -Names (Get-OWICAccountName -Sid "S-1-5-11"))
        $Main.Jobs[0].Validates | Should -BeTrue
        $Main.ExitCode() | Should -Be 0
    }
    It "A7: permissions that can't be read log a warning, not a failure" {
        Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { throw "access denied" }
        $Path = New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration)
        $Main = New-OWICMain -ModuleName $script:M -Configuration $Path
        @(Get-OWICWarning $Main) | Should -Contain ("Unable to read the permissions of the configuration file " + $Path + ".")
        $Main.Validates | Should -BeTrue
    }
    It "A8: an oscdimg.exe whose signature is <Status> logs a warning with the reason from Test-OZOMicrosoftSignature, and validation still passes" -ForEach @(
        @{ Status = "NotSigned" }, @{ Status = "HashMismatch" }, @{ Status = "UnknownError" }
    ) {
        # The real Test-OZOMicrosoftSignature (module-qualified, so this mock doesn't call itself) reads a mocked signature inside the OZO module
        $script:SignatureStatus = $Status
        Mock -ModuleName $script:M -CommandName Test-OZOMicrosoftSignature -MockWith { OZO\Test-OZOMicrosoftSignature @PesterBoundParameters }
        Mock -ModuleName OZO -CommandName Get-AuthenticodeSignature -MockWith { [PSCustomObject]@{ Status = $script:SignatureStatus } }
        $Configuration = New-OWICValidConfiguration
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration $Configuration)
        @(Get-OWICWarning $Main) | Should -Contain ("The oscdimg.exe " + $Configuration.Paths.OscdimgPath + " is not trusted, because its Authenticode signature is " + $Status + ". Use the copy installed by the Windows ADK Deployment Tools.")
        Should -Invoke -ModuleName OZO -CommandName Get-AuthenticodeSignature -Times 1 -Exactly -ParameterFilter { [String]$LiteralPath -eq $Configuration.Paths.OscdimgPath }
        $Main.Validates | Should -BeTrue
    }
    It "A9: a signature check that throws logs a warning, not a failure" {
        Mock -ModuleName $script:M -CommandName Test-OZOMicrosoftSignature -MockWith { throw "cannot check" }
        $Configuration = New-OWICValidConfiguration
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration $Configuration)
        @(Get-OWICWarning $Main) | Should -Contain ("Unable to check the Authenticode signature of oscdimg.exe at " + $Configuration.Paths.OscdimgPath + ".")
        $Main.Validates | Should -BeTrue
    }
    It "A9b: a signature that can't be read logs a warning with the reason, not a failure" {
        Mock -ModuleName $script:M -CommandName Test-OZOMicrosoftSignature -MockWith { OZO\Test-OZOMicrosoftSignature @PesterBoundParameters }
        Mock -ModuleName OZO -CommandName Get-AuthenticodeSignature -MockWith { throw "cannot read" }
        $Configuration = New-OWICValidConfiguration
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration $Configuration)
        @(Get-OWICWarning $Main) | Should -Contain ("The oscdimg.exe " + $Configuration.Paths.OscdimgPath + " is not trusted, because its Authenticode signature can't be read (cannot read). Use the copy installed by the Windows ADK Deployment Tools.")
        $Main.Validates | Should -BeTrue
    }
    It "A10 (consolidation): a valid signature from a signer other than Microsoft logs a warning naming the signer, and validation still passes (0.2.0 before the switch accepted any Valid signature)" {
        Mock -ModuleName $script:M -CommandName Test-OZOMicrosoftSignature -MockWith { OZO\Test-OZOMicrosoftSignature @PesterBoundParameters }
        Mock -ModuleName OZO -CommandName Get-AuthenticodeSignature -MockWith { [PSCustomObject]@{ Status = "Valid"; SignerCertificate = $script:ContosoCertificate } }
        $Configuration = New-OWICValidConfiguration
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration $Configuration)
        $Warnings = @(Get-OWICWarning $Main | Where-Object { $_ -like "The oscdimg.exe * is not trusted*" })
        $Warnings.Count | Should -Be 1
        $Warnings[0] | Should -BeLike ("The oscdimg.exe " + $Configuration.Paths.OscdimgPath + " is not trusted, because it is signed by '*Contoso Tools*', issued by '*', not Microsoft Corporation. Use the copy installed by the Windows ADK Deployment Tools.")
        $Main.Validates | Should -BeTrue
        $Main.ExitCode() | Should -Be 0
    }
    It "A11 (consolidation): an inherit-only write entry (on a folder, the items inside it can be changed) now logs a warning" {
        $Path = New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration)
        Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { New-OWICFakeAcl -Writers @("S-1-5-11") -InheritOnly }
        $Main = New-OWICMain -ModuleName $script:M -Configuration $Path
        @(Get-OWICWarning $Main) | Should -Contain (Get-OWICWriterWarning -Description "configuration file" -Path $Path -Names (Get-OWICAccountName -Sid "S-1-5-11"))
        $Main.Validates | Should -BeTrue
    }
    It "A12 (consolidation): an entry for Users that grants only <Rights> logs a warning" -ForEach @(
        @{ Rights = "Delete" }, @{ Rights = "WriteAttributes" }, @{ Rights = "WriteExtendedAttributes" }, @{ Rights = "DeleteSubdirectoriesAndFiles" }
    ) {
        $script:WriterRights = $Rights
        $Path = New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration)
        Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { New-OWICFakeAcl -Writers @("S-1-5-32-545") -WriterRights $script:WriterRights }
        $Main = New-OWICMain -ModuleName $script:M -Configuration $Path
        @(Get-OWICWarning $Main) | Should -Contain (Get-OWICWriterWarning -Description "configuration file" -Path $Path -Names (Get-OWICAccountName -Sid "S-1-5-32-545"))
    }
    It "A13 (consolidation): a specific account that can write, and an owner other than Administrators or SYSTEM, each log a warning naming them" {
        $Path = New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration)
        Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { New-OWICFakeAcl -Writers @($script:StrangerSid) }
        $Main = New-OWICMain -ModuleName $script:M -Configuration $Path
        @(Get-OWICWarning $Main) | Should -Contain (Get-OWICWriterWarning -Description "configuration file" -Path $Path -Names $script:StrangerSid)
        Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { New-OWICFakeAcl -Owner $script:StrangerSid }
        $Main = New-OWICMain -ModuleName $script:M -Configuration $Path
        @(Get-OWICWarning $Main) | Should -Contain (Get-OWICWriterWarning -Description "configuration file" -Path $Path -Names $script:StrangerSid)
        $Main.Validates | Should -BeTrue
    }
    It "A14: the account running the script, as owner or writer, and Administrators as owner, log no warning" {
        $Path = New-OWICConfigurationFile -Configuration (New-OWICValidConfiguration)
        ForEach ($Acl in @(@{ Owner = $script:CurrentSid }, @{ Writers = @($script:CurrentSid) }, @{ Owner = "S-1-5-32-544" })) {
            $script:AclArguments = $Acl
            Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { $A = $script:AclArguments; New-OWICFakeAcl @A }
            $Main = New-OWICMain -ModuleName $script:M -Configuration $Path
            @(Get-OWICWarning $Main | Where-Object { $_ -like "*can be changed by*" }).Count | Should -Be 0 -Because ($Acl.Keys -join ",")
        }
    }
    It "A15 (PaulBlart 2026-12-16 L1): a TempDir that another account can change logs a warning saying the risk and the fix, and validation still passes (de36547 didn't check TempDir)" {
        $Configuration = New-OWICValidConfiguration
        $script:TempDir = $Configuration.Paths.TempDir
        Mock -ModuleName $script:M -CommandName Get-Acl -MockWith { New-OWICFakeAcl -Writers @("S-1-5-11") } -ParameterFilter { [String]$LiteralPath -eq $script:TempDir }
        $Main = New-OWICMain -ModuleName $script:M -Configuration (New-OWICConfigurationFile -Configuration $Configuration)
        $Warnings = @(Get-OWICWarning $Main | Where-Object { $_ -like "*can be changed by*" })
        $Warnings.Count | Should -Be 1
        $Warnings[0] | Should -BeExactly ("The temporary folder " + $script:TempDir + " can be changed by " + (Get-OWICAccountName -Sid "S-1-5-11") + ". Another account that can change it could change a job's files while the image is being built. Allow only Administrators and SYSTEM to write to it, as the icacls step in the usage guide's Create an Imaging Directory Structure section shows.")
        Should -Invoke -ModuleName $script:M -CommandName Get-Acl -ParameterFilter { [String]$LiteralPath -eq $script:TempDir } -Times 1 -Exactly
        $Main.Validates | Should -BeTrue
        $Main.ExitCode() | Should -Be 0
    }
}
