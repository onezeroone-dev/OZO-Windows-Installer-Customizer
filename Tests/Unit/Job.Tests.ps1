# Job validation tests: OWICJob's checks of required keys, the answer file (OEM file names), the source ISO, the target ISO path, free space, media files and drivers folders.
# The classes are loaded into a test module; every external command is mocked fail-closed. Validation only reads files in TestDrive.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Mock bodies record calls in one global (powershell-pitfalls.md).')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSReviewUnusedParameter", "ScriptPath", Justification = "Pester container data; read in BeforeAll.")]
Param (
    [Parameter(Mandatory = $false)][String] $ScriptPath = ""
)

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OWICTestSupport.ps1")
    $script:Target = $script:OWICScriptPath
    If ([String]::IsNullOrEmpty($ScriptPath) -eq $false) { $script:Target = $ScriptPath }
    $script:M = Import-OWICUnderTest -Path $script:Target
}

Describe "OWICJob validation" {
    BeforeEach {
        Set-OWICFailClosedMock -ModuleName $script:M
        $script:Json = New-OWICJobFixture
    }
    It "J1: a complete job validates and builds the target ISO path beside the source ISO" {
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Validates | Should -BeTrue
        $Job.Success | Should -BeTrue
        $Job.targetISOPath | Should -Be (Join-Path -Path (Split-Path -Path $script:Json.Files.sourceISOPath -Parent) -ChildPath "OZO-Windows-11-Pro-24H2-000.iso")
        $Job.jobTempDir | Should -BeLike ([WildcardPattern]::Escape($script:Json.tempDir) + "\*-ozo-windows-installer-customizer")
    }
    It "J2: the OEM file names are read from the answer file" {
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.logoFile | Should -Be "OZO-logo.png"
        $Job.iconFile | Should -Be "OZO-icon.png"
        $Job.wallpaperFile | Should -Be "OZO-wallpaper-1900x1200.png"
    }
    It "J3: a missing <Key> is reported and fails validation" -ForEach @(
        @{ Key = "Name" }, @{ Key = "OSName" }, @{ Key = "Version" }, @{ Key = "Edition" }, @{ Key = "Feature" }, @{ Key = "Build" }
    ) {
        $script:Json.PSObject.Properties.Remove($Key)
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Validates | Should -BeFalse
        $Job.Success | Should -BeFalse
        $Job.Messages | Should -Contain ("Job configuration is missing " + $Key + ".")
    }
    It "J4: a missing sourceISOPath fails validation (v0.1.0 only added a message)" {
        $script:Json.Files.PSObject.Properties.Remove("sourceISOPath")
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Messages | Should -Contain "Job configuration is missing sourceISOPath."
        $Job.Validates | Should -BeFalse
    }
    It "J5: a missing answerPath fails validation" {
        $script:Json.Files.answerPath = ""
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Messages | Should -Contain "Job configuration is missing answerPath."
        $Job.Validates | Should -BeFalse
    }
    It "J6: an answer file that doesn't exist fails validation" {
        $script:Json.Files.answerPath = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath "missing.xml"
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Messages | Should -Contain "Answer file specified but file not found."
        $Job.Validates | Should -BeFalse
    }
    It "J7: an answer file with invalid XML fails validation" {
        [System.IO.File]::WriteAllText($script:Json.Files.answerPath, "<unattend>")
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Messages | Should -Contain "Answer file contains invalid XML."
        $Job.Validates | Should -BeFalse
    }
    It "J8: an answer file without OEM settings is valid and reports each missing name" {
        [System.IO.File]::WriteAllText($script:Json.Files.answerPath, '<?xml version="1.0"?><unattend xmlns="urn:schemas-microsoft-com:unattend"><settings pass="windowsPE"/></unattend>')
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Validates | Should -BeTrue
        $Job.Messages | Should -Contain "Unable to read logo path from Autounattend XML."
        $Job.Messages | Should -Contain "Unable to read icon path from Autounattend XML."
        $Job.Messages | Should -Contain "Unable to read wallpaper path from Autounattend XML."
        $Job.logoFile | Should -BeNullOrEmpty
    }
    It "J9: a source ISO path with spaces fails validation" {
        $Spaced = Join-Path -Path (Split-Path -Path $script:Json.Files.sourceISOPath -Parent) -ChildPath "source copy.iso"
        [System.IO.File]::WriteAllBytes($Spaced, [Byte[]](1..16))
        $script:Json.Files.sourceISOPath = $Spaced
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Messages | Should -Contain "The sourceISOPath contains spaces. Due to a limitation with oscdimg.exe, this path cannot contain spaces."
        $Job.Validates | Should -BeFalse
    }
    It "J10: a source ISO that doesn't exist fails validation" {
        $script:Json.Files.sourceISOPath = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath "missing.iso"
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Messages | Should -Contain "Source ISO specified but file not found."
        $Job.Validates | Should -BeFalse
    }
    It "J11: an existing target ISO skips the job" {
        $Target = Join-Path -Path (Split-Path -Path $script:Json.Files.sourceISOPath -Parent) -ChildPath "OZO-Windows-11-Pro-24H2-000.iso"
        [System.IO.File]::WriteAllBytes($Target, [Byte[]](1))
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Messages | Should -Contain "Target ISO exists; skipping."
        $Job.Validates | Should -BeFalse
    }
    It "J12: less free space than four times the ISO size fails validation" {
        $script:Json.tempFree = 63
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Messages | Should -Contain "Drive does not have enough free space; requires size of ISO x 4."
        $Job.Validates | Should -BeFalse
    }
    It "J13: exactly four times the ISO size is enough" {
        $script:Json.tempFree = 64
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Validates | Should -BeTrue
    }
    It "J14: a configured <Kind> file that doesn't exist fails validation" -ForEach @(
        @{ Kind = "logo"; Key = "logoPath"; Message = "Logo path specified but file not found." },
        @{ Kind = "icon"; Key = "iconPath"; Message = "Icon path specified but file not found." },
        @{ Kind = "wallpaper"; Key = "wallpaperPath"; Message = "Wallpaper path specified but file not found." }
    ) {
        $script:Json.Files.$Key = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath "missing.png"
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Messages | Should -Contain $Message
        $Job.Validates | Should -BeFalse
    }
    It "J15: media keys that are absent are optional" {
        ForEach ($Key in @("logoPath", "iconPath", "wallpaperPath")) { $script:Json.Files.PSObject.Properties.Remove($Key) }
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Validates | Should -BeTrue
    }
    It "J16: a drivers folder that doesn't exist fails validation" {
        $Missing = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath "no-drivers"
        $script:Json.Drivers = @($Missing)
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Messages | Should -Contain ("Missing drivers directory " + $Missing + ".")
        $Job.Validates | Should -BeFalse
    }
    It "J17: no Drivers and no removeAppxProvisionedPackages keys are optional and reported" {
        $script:Json.PSObject.Properties.Remove("Drivers")
        $script:Json.PSObject.Properties.Remove("removeAppxProvisionedPackages")
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Validates | Should -BeTrue
        $Job.Messages | Should -Contain "No drivers directories specified."
        $Job.Messages | Should -Contain "No AppxPackages specified."
    }
    It "J18: a single drivers folder given as a string (not a list) is accepted" {
        $script:Json.Drivers = [String]$script:Json.Drivers[0]
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Validates | Should -BeTrue
        $Job.Messages | Should -Not -Contain "No drivers directories specified."
    }
    It "J19: paths with wildcard characters are taken literally" {
        $Folder = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath ("lit[1]-" + [Guid]::NewGuid().ToString("N"))
        $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $Folder
        $Logo = Join-Path -Path $Folder -ChildPath "logo.png"
        [System.IO.File]::WriteAllBytes($Logo, [Byte[]](1))
        $script:Json.Files.logoPath = $Logo
        $Job = New-OWICJob -ModuleName $script:M -Json $script:Json
        $Job.Messages | Should -Not -Contain "Logo path specified but file not found."
        $Job.Validates | Should -BeTrue
    }
}
