# Helpers for the ozo-windows-installer-customizer unit tests. Dot-source this file in a BeforeAll block.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Mock bodies record calls in one global; inside a mock, $script: can mean the code under test (powershell-pitfalls.md).')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helpers that build fake state in memory and in TestDrive; they have no -WhatIf to honour.')]
Param ()
# Nothing here changes the machine: the fakes refuse paths outside Pester's TestDrive, and every DISM, disk image and process command is mocked.

# Paths
$script:OWICRepoRoot   = [System.IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath "..\.."))
$script:OWICScriptName = "ozo-windows-installer-customizer.ps1"
$script:OWICScriptPath = Join-Path -Path $script:OWICRepoRoot -ChildPath $script:OWICScriptName
$script:OWICAnswer24H2 = Join-Path -Path $script:OWICRepoRoot -ChildPath "Example Answer Files\Windows-11-Pro-24H2-000-Autounattend.xml"
$script:OWICExampleConfiguration = Join-Path -Path $script:OWICRepoRoot -ChildPath "example-configuration.json"
# The development OZO and OZOFiles modules the script requires, cloned beside this repo on their development branches (never a copy from the PowerShell Gallery), in import order: OZO first, because OZOFiles requires OZO 1.6.0 and would otherwise load an installed, older OZO
$script:OWICDevModule = [Ordered]@{
    OZO      = [PSCustomObject]@{ Manifest = [System.IO.Path]::GetFullPath((Join-Path -Path $script:OWICRepoRoot -ChildPath "..\OZO-PowerShell-Module\OZO\OZO.psd1")); Minimum = [Version]"1.10.0" }
    OZOFiles = [PSCustomObject]@{ Manifest = [System.IO.Path]::GetFullPath((Join-Path -Path $script:OWICRepoRoot -ChildPath "..\OZOFiles-PowerShell-Module\OZOFiles\OZOFiles.psd1")); Minimum = [Version]"1.3.0" }
}
# Iterate over the development modules to check each one before anything is imported
ForEach ($ModuleName in $script:OWICDevModule.Keys) {
    $DevModule = $script:OWICDevModule[$ModuleName]
    If ((Test-Path -LiteralPath $DevModule.Manifest -PathType Leaf) -eq $false) { throw ("The tests need the development " + $ModuleName + " module at " + $DevModule.Manifest + "; clone OZO-PowerShell-Module and OZOFiles-PowerShell-Module beside this repo, on their development branches.") }
    If ([Version](Import-PowerShellDataFile -LiteralPath $DevModule.Manifest).ModuleVersion -lt $DevModule.Minimum) { throw ("The development " + $ModuleName + " module at " + $DevModule.Manifest + " is older than " + $DevModule.Minimum + ", which the script requires; pull its development branch.") }
}
# Determine if no OZOLogger that OZOFiles accepts (1.1.0 or later) is loaded or installed; if so, write and load a stand-in with OZOLogger's GUID, so OZOFiles' RequiredModules entry is met (the script's own New-OZOLogger is always a stub or a mock in these tests)
If ($null -eq (Get-Module -Name OZOLogger) -and @(Get-Module -ListAvailable -Name OZOLogger | Where-Object { $_.Version -ge [Version]"1.1.0" }).Count -eq 0) {
    $StandIn = Join-Path -Path ([System.IO.Path]::GetFullPath((Get-PSDrive -Name TestDrive).Root)) -ChildPath "StandIn\OZOLogger"
    $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $StandIn -Force
    [System.IO.File]::WriteAllText((Join-Path -Path $StandIn -ChildPath "OZOLogger.psm1"), 'Function New-OZOLogger { throw "OZOLogger stand-in; the tests mock New-OZOLogger." }', [System.Text.Encoding]::ASCII)
    [System.IO.File]::WriteAllText((Join-Path -Path $StandIn -ChildPath "OZOLogger.psd1"), "@{ RootModule = 'OZOLogger.psm1'; ModuleVersion = '1.2.1'; GUID = 'bfac40de-f4c1-4607-b0e6-ebd1ce8ca9a3'; FunctionsToExport = @('New-OZOLogger') }", [System.Text.Encoding]::ASCII)
    Import-Module -Name (Join-Path -Path $StandIn -ChildPath "OZOLogger.psd1") -ErrorAction Stop
}
# Iterate over the development modules to import each one, once per session (importing a module with classes again can hide mocks from them on 5.1), and refuse another loaded copy
ForEach ($ModuleName in $script:OWICDevModule.Keys) {
    $DevModuleBase = Split-Path -Path $script:OWICDevModule[$ModuleName].Manifest -Parent
    $Loaded = @(Get-Module -Name $ModuleName)
    If ($Loaded.Count -eq 0) {
        Import-Module -Name $script:OWICDevModule[$ModuleName].Manifest -ErrorAction Stop
    } ElseIf ($Loaded.Count -gt 1 -or [String]::Equals($Loaded[0].ModuleBase.TrimEnd("\"), $DevModuleBase.TrimEnd("\"), [System.StringComparison]::OrdinalIgnoreCase) -eq $false) {
        throw ("Another copy of " + $ModuleName + " is loaded (" + (@($Loaded | ForEach-Object { $_.ModuleBase }) -join "; ") + "). Run the tests in a new session.")
    }
}
# Every external command the classes call that reads or changes images, disks or processes; each gets a fail-closed mock
$script:OWICExternalCommands = @(
    "Mount-DiskImage", "Get-DiskImage", "Dismount-DiskImage", "Get-Volume",
    "Export-WindowsImage", "Mount-WindowsImage", "Dismount-WindowsImage", "Get-WindowsImage",
    "Add-WindowsDriver", "Get-AppxProvisionedPackage", "Remove-AppxProvisionedPackage", "Start-Process", "Set-Acl"
)

Function Get-OWICScriptAst {
    # Parses a script file and returns its AST; throws on parse errors
    Param ([Parameter(Mandatory = $true)][String] $Path)
    $Tokens = $null
    $Errors = $null
    $Ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$Tokens, [ref]$Errors)
    If (@($Errors).Count -gt 0) { throw ("Parse errors in " + $Path + ": " + ($Errors -join "; ")) }
    return $Ast
}

Function Get-OWICTestDriveRoot {
    # Returns the file-system path of Pester's TestDrive, with a trailing backslash
    return ([System.IO.Path]::GetFullPath((Get-PSDrive -Name TestDrive).Root).TrimEnd("\") + "\")
}

Function Assert-OWICTestDrivePath {
    # Throws unless the path is fully qualified and inside TestDrive, resolved the way .NET will resolve it
    Param ([Parameter(Mandatory = $true)][AllowEmptyString()][AllowNull()][String] $Path)
    If ([String]::IsNullOrEmpty($Path) -or $Path -notmatch '^[A-Za-z]:\\') { throw ("Test guard: refusing a path that isn't fully qualified: '" + $Path + "'") }
    $Full = [System.IO.Path]::GetFullPath($Path)
    If ($Full.StartsWith((Get-OWICTestDriveRoot), [System.StringComparison]::OrdinalIgnoreCase) -eq $false) { throw ("Test guard: refusing a path outside TestDrive: '" + $Full + "'") }
}

Function Import-OWICUnderTest {
    # Loads the script's classes (everything between the Param block and the "# MAIN" line, including Set-StrictMode) into a uniquely named module, so that Mock -ModuleName reaches the class methods. Returns the module name.
    # A stub New-OZOLogger is added first, so the tests never need OZOLogger installed and the real logger can't be reached.
    Param ([Parameter(Mandatory = $true)][String] $Path)
    $Ast = Get-OWICScriptAst -Path $Path
    $Text = [System.IO.File]::ReadAllText($Path)
    $Start = $Ast.ParamBlock.Extent.EndOffset
    $End = $Text.IndexOf("`n# MAIN")
    If ($End -lt $Start) { throw ("No '# MAIN' line after the Param block in " + $Path) }
    $Body = $Text.Substring($Start, $End - $Start)
    $Name = "OWICUnderTest" + [Guid]::NewGuid().ToString("N")
    $Module = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath ($Name + ".psm1")
    $Stub = "Function New-OZOLogger { throw 'Test stub of New-OZOLogger called without a mock.' }`r`n"
    [System.IO.File]::WriteAllText($Module, ($Stub + $Body), [System.Text.Encoding]::ASCII)
    Import-Module -Name $Module -ErrorAction Stop
    return $Name
}

Function New-OWICFakeLogger {
    # Returns a fake OZOLogger object that records each message in its Entries list
    $Logger = [PSCustomObject]@{
        writeOutput = $true
        Entries     = [System.Collections.Generic.List[Object]]::new()
    }
    Add-Member -InputObject $Logger -MemberType ScriptMethod -Name Write -Value {
        Param ([String] $Message, [String] $Level)
        $this.Entries.Add([PSCustomObject]@{ Message = $Message; Level = $Level })
    }
    return $Logger
}

Function New-OWICFakeProcess {
    # Returns a fake process object for a mocked Start-Process -PassThru
    Param ([Object] $ExitCode = 0)
    $Process = [PSCustomObject]@{ ExitCode = $ExitCode; Handle = [IntPtr]::Zero }
    Add-Member -InputObject $Process -MemberType ScriptMethod -Name WaitForExit -Value { }
    return $Process
}

Function New-OWICFakeAcl {
    # Returns a file security object for a mocked Get-Acl: full control for Administrators and SYSTEM, plus -WriterRights (Modify by default) for each SID in -Writers (inherit-only with -InheritOnly, deny with -Deny), plus ReadAndExecute for each SID in -Readers, owned by -Owner if given (no owner otherwise)
    Param ([String[]] $Writers = @(), [String[]] $Readers = @(), [Switch] $InheritOnly, [Switch] $Deny, [String] $WriterRights = "Modify", [String] $Owner = "")
    $Acl = New-Object -TypeName System.Security.AccessControl.DirectorySecurity
    $Acl.SetAccessRuleProtection($true, $false)
    $Rule = { Param ($Sid, $Rights, $Propagation, $Type) New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList ([System.Security.Principal.SecurityIdentifier]$Sid), ([System.Security.AccessControl.FileSystemRights]$Rights), ([System.Security.AccessControl.InheritanceFlags]"ContainerInherit, ObjectInherit"), ([System.Security.AccessControl.PropagationFlags]$Propagation), ([System.Security.AccessControl.AccessControlType]$Type) }
    ForEach ($Sid in @("S-1-5-32-544", "S-1-5-18")) { $Acl.AddAccessRule((& $Rule $Sid "FullControl" "None" "Allow")) }
    $Propagation = "None"
    If ($InheritOnly) { $Propagation = "InheritOnly" }
    $Type = "Allow"
    If ($Deny) { $Type = "Deny" }
    ForEach ($Sid in $Writers) { $Acl.AddAccessRule((& $Rule $Sid $WriterRights $Propagation $Type)) }
    ForEach ($Sid in $Readers) { $Acl.AddAccessRule((& $Rule $Sid "ReadAndExecute" "None" "Allow")) }
    If ([String]::IsNullOrEmpty($Owner) -eq $false) { $Acl.SetOwner([System.Security.Principal.SecurityIdentifier]$Owner) }
    return $Acl
}

Function New-OWICFakeDiskImage {
    # Returns a client-only MSFT_DiskImage CIM instance, because the real Get-Volume (whose parameters the mock keeps) binds pipeline input only from a disk image CIM instance
    Param ([String] $ImagePath, [Boolean] $Attached)
    return (New-CimInstance -ClassName MSFT_DiskImage -Namespace root/Microsoft/Windows/Storage -ClientOnly -Property @{ ImagePath = $ImagePath; Attached = $Attached })
}

Function Set-OWICFailClosedMock {
    # Mocks every external command in the module under test: each throws unless a test mocks it again, and every call is recorded in $global:OWICCalls.
    # File cmdlets that change things (New-Item, Remove-Item) pass through only for paths inside TestDrive; Copy-Item and Move-Item are recorded and do nothing.
    # Call from BeforeEach (or an It) inside a Describe.
    Param ([Parameter(Mandatory = $true)][String] $ModuleName)
    $global:OWICCalls = [System.Collections.Generic.List[Object]]::new()
    Mock -ModuleName $ModuleName -CommandName New-OZOLogger -MockWith { New-OWICFakeLogger }
    ForEach ($Command in $script:OWICExternalCommands) {
        Mock -ModuleName $ModuleName -CommandName $Command -MockWith ([ScriptBlock]::Create("`$global:OWICCalls.Add([PSCustomObject]@{ Command = '" + $Command + "'; Parameters = `$PesterBoundParameters }); throw 'Fail-closed mock: " + $Command + " was called without a test-specific mock.'"))
    }
    # Read-only permission and signature checks answer as on a well-kept workstation (admin-only permissions, a valid Microsoft signature) unless a test mocks them again; Get-OZOAclWriter (OZOFiles) runs for real on the fake permissions
    Mock -ModuleName $ModuleName -CommandName Get-Acl -MockWith { New-OWICFakeAcl }
    Mock -ModuleName $ModuleName -CommandName Test-OZOMicrosoftSignature -MockWith { [PSCustomObject]@{ Valid = $true; Reason = "" } }
    Mock -ModuleName $ModuleName -CommandName Copy-Item -MockWith {
        $global:OWICCalls.Add([PSCustomObject]@{ Command = 'Copy-Item'; Parameters = $PesterBoundParameters })
        Assert-OWICTestDrivePath -Path ([String]$PesterBoundParameters.Destination)
    }
    Mock -ModuleName $ModuleName -CommandName Move-Item -MockWith {
        $global:OWICCalls.Add([PSCustomObject]@{ Command = 'Move-Item'; Parameters = $PesterBoundParameters })
        Assert-OWICTestDrivePath -Path ([String]$PesterBoundParameters.Destination)
    }
    Mock -ModuleName $ModuleName -CommandName New-Item -MockWith {
        $global:OWICCalls.Add([PSCustomObject]@{ Command = 'New-Item'; Parameters = $PesterBoundParameters })
        Assert-OWICTestDrivePath -Path ([String]$PesterBoundParameters.Path)
        Microsoft.PowerShell.Management\New-Item @PesterBoundParameters
    }
    Mock -ModuleName $ModuleName -CommandName Remove-Item -MockWith {
        $global:OWICCalls.Add([PSCustomObject]@{ Command = 'Remove-Item'; Parameters = $PesterBoundParameters })
        $Target = $PesterBoundParameters.LiteralPath
        If ($null -eq $Target) { $Target = $PesterBoundParameters.Path }
        ForEach ($Item in @($Target)) { Assert-OWICTestDrivePath -Path ([String]$Item) }
        Microsoft.PowerShell.Management\Remove-Item @PesterBoundParameters
    }
}

Function Get-OWICCall {
    # Returns the recorded calls of one command, in order
    Param ([Parameter(Mandatory = $true)][String] $Command)
    return @($global:OWICCalls | Where-Object { $_.Command -eq $Command })
}

Function New-OWICJobFixture {
    # Creates the files a valid job needs in a fresh TestDrive folder (a small fake source ISO, the example 24H2 answer file, logo, icon and wallpaper, and one drivers folder) and returns the job JSON object, as OWICMain would pass it to OWICJob
    $Root = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath ("job-" + [Guid]::NewGuid().ToString("N"))
    $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $Root
    $Temp = Join-Path -Path $Root -ChildPath "Temp"
    $Drivers = Join-Path -Path $Root -ChildPath "Drivers"
    $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $Temp
    $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $Drivers
    $Iso = Join-Path -Path $Root -ChildPath "source.iso"
    [System.IO.File]::WriteAllBytes($Iso, [Byte[]](1..16))
    $Answer = Join-Path -Path $Root -ChildPath "Autounattend.xml"
    [System.IO.File]::Copy($script:OWICAnswer24H2, $Answer)
    ForEach ($Media in @("logo.png", "icon.png", "wallpaper.png")) { [System.IO.File]::WriteAllBytes((Join-Path -Path $Root -ChildPath $Media), [Byte[]](1..4)) }
    return [PSCustomObject]@{
        Enabled                       = $true
        Name                          = "Test job"
        OSName                        = "Windows"
        Version                       = "11"
        Edition                       = "Pro"
        Feature                       = "24H2"
        Build                         = "000"
        Files                         = [PSCustomObject]@{
            answerPath    = $Answer
            sourceISOPath = $Iso
            logoPath      = (Join-Path -Path $Root -ChildPath "logo.png")
            iconPath      = (Join-Path -Path $Root -ChildPath "icon.png")
            wallpaperPath = (Join-Path -Path $Root -ChildPath "wallpaper.png")
        }
        Drivers                       = @($Drivers)
        removeAppxProvisionedPackages = @("Microsoft.BingNews", "Microsoft.ZuneMusic")
        OscdimgPath                   = (Join-Path -Path $Root -ChildPath "oscdimg.exe")
        tempDir                       = $Temp
        noCleanup                     = $false
        tempFree                      = [Int64]1TB
    }
}

Function New-OWICJob {
    # Constructs an OWICJob in the module under test from a job JSON object
    Param ([Parameter(Mandatory = $true)][String] $ModuleName, [Parameter(Mandatory = $true)][Object] $Json)
    return (& (Get-Module -Name $ModuleName) { Param ($J) [OWICJob]::new($J) } $Json)
}

Function New-OWICMain {
    # Constructs an OWICMain in the module under test, which validates and runs the configuration at once; -Cmdlet stands in for the script's $PSCmdlet
    Param ([Parameter(Mandatory = $true)][String] $ModuleName, [Parameter(Mandatory = $true)][AllowEmptyString()][String] $Configuration, [Switch] $NoCleanup, [Object] $Cmdlet = $null)
    If ($null -eq $Cmdlet) { return (& (Get-Module -Name $ModuleName) { Param ($C, $N) [OWICMain]::new($C, $N) } $Configuration $NoCleanup) }
    return (& (Get-Module -Name $ModuleName) { Param ($C, $N, $P) [OWICMain]::new($C, $N, $P) } $Configuration $NoCleanup $Cmdlet)
}

Function New-OWICConfigurationFile {
    # Writes a configuration object (or raw text) to a JSON file in TestDrive and returns its path
    Param ([Parameter(Mandatory = $false)][Object] $Configuration = $null, [Parameter(Mandatory = $false)][String] $Text = $null)
    $Path = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath ("config-" + [Guid]::NewGuid().ToString("N") + ".json")
    If ([String]::IsNullOrEmpty($Text) -eq $true) { $Text = ConvertTo-Json -InputObject $Configuration -Depth 10 }
    [System.IO.File]::WriteAllText($Path, $Text, [System.Text.Encoding]::ASCII)
    return $Path
}

Function New-OWICModuleFolder {
    # Writes a fake module under <TestDrive>\Modules-<Folder>\<Name>\<Version> and returns the folder to put on PSModulePath; nothing runs while it loads (powershell-pitfalls.md: exit code 0 under #Requires)
    Param ([Parameter(Mandatory = $true)][String] $Folder, [Parameter(Mandatory = $true)][String] $Name, [Parameter(Mandatory = $true)][String] $Version, [Parameter(Mandatory = $true)][String] $Guid, [Parameter(Mandatory = $true)][String] $Body)
    $Root = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath ("Modules-" + $Folder)
    $Base = Join-Path -Path $Root -ChildPath ($Name + "\" + $Version)
    If ((Test-Path -LiteralPath $Base) -eq $false) {
        $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $Base -Force
        [System.IO.File]::WriteAllText((Join-Path -Path $Base -ChildPath ($Name + ".psm1")), $Body, [System.Text.Encoding]::ASCII)
        [System.IO.File]::WriteAllText((Join-Path -Path $Base -ChildPath ($Name + ".psd1")), ("@{ RootModule = '" + $Name + ".psm1'; ModuleVersion = '" + $Version + "'; GUID = '" + $Guid + "'; FunctionsToExport = '*' }"), [System.Text.Encoding]::ASCII)
    }
    return $Root
}

Function Get-OWICChildModulePath {
    # Returns the PSModulePath for a sandbox child: a fake OZOLogger (the script's New-OZOLogger is a stub there), the development OZO and OZOFiles (or -ModuleFolder instead), and Windows PowerShell's own modules (Dism and the core modules); 5.1 also adds Program Files\WindowsPowerShell\Modules itself
    Param ([String[]] $ModuleFolder = @())
    $Logger = New-OWICModuleFolder -Folder "Logger" -Name "OZOLogger" -Version "1.2.1" -Guid "bfac40de-f4c1-4607-b0e6-ebd1ce8ca9a3" -Body 'Function New-OZOLogger { throw "Fake OZOLogger: the sandbox copy stubs New-OZOLogger." }'
    If (@($ModuleFolder).Count -eq 0) { $ModuleFolder = @($script:OWICDevModule.Values | ForEach-Object { Split-Path -Path (Split-Path -Path $_.Manifest -Parent) -Parent }) }
    return ((@($Logger) + @($ModuleFolder) + @(Join-Path -Path ([Environment]::SystemDirectory) -ChildPath "WindowsPowerShell\v1.0\Modules")) -join ";")
}

Function New-OWICSandboxCopy {
    # Copies the script into a TestDrive folder with -RunAsAdministrator removed from line 1, so it runs unelevated while #Requires still loads its modules (Invoke-OWICSandbox gives the child a PSModulePath with the development OZO and OZOFiles), and inserts stubs just before the "# MAIN" line:
    # a fake New-OZOLogger that writes each message to standard output, and a throwing function for every external command, which shadows the real cmdlet (a canary: a call ends the job with a failure, never a change).
    Param ([Parameter(Mandatory = $true)][String] $Path, [Switch] $LoggerThrows)
    $Lines = @(Get-Content -LiteralPath $Path)
    If ($Lines[0] -notlike "#Requires *" -or $Lines[0] -notlike "* -RunAsAdministrator") { throw "Line 1 of the script isn't a #Requires line ending in -RunAsAdministrator; the sandbox copy would drift." }
    $Body = @($Lines[0].Substring(0, $Lines[0].Length - " -RunAsAdministrator".Length)) + @($Lines[1..($Lines.Count - 1)])
    $Stub = [System.Collections.Generic.List[String]]::new()
    # Print each loaded OZO, OZOFiles and OZOLogger module, so tests can check which copy #Requires loaded
    $Stub.Add("ForEach (`$StubModule in @(Get-Module -Name OZO, OZOFiles, OZOLogger)) { [Console]::Out.WriteLine('STUB MODULE ' + `$StubModule.Name + ' ' + `$StubModule.Version + ' ' + `$StubModule.ModuleBase) }")
    If ($LoggerThrows) {
        $Stub.Add("Function New-OZOLogger { throw 'Logger unavailable.' }")
    } Else {
        $Stub.Add("Function New-OZOLogger { `$L = [PSCustomObject]@{ writeOutput = `$true }; Add-Member -InputObject `$L -MemberType ScriptMethod -Name Write -Value { Param (`$M, `$V) [Console]::Out.WriteLine('LOG[' + `$V + '] ' + `$M) }; return `$L }")
    }
    ForEach ($Command in $script:OWICExternalCommands) {
        # Set-Acl only restricts the permissions of the job folder in TestDrive; it does nothing here, so the build reaches the mount canary
        If ($Command -eq "Set-Acl") { $Stub.Add("Function Set-Acl { [Console]::Out.WriteLine('STUB Set-Acl') }"); continue }
        # Get-Volume reads only; it answers with a fixed drive with plenty of free space so that validation can pass
        If ($Command -eq "Get-Volume") { $Stub.Add("Function Get-Volume { [PSCustomObject]@{ DriveType = 'Fixed'; SizeRemaining = [Int64]1TB; DriveLetter = 'C' } }"); continue }
        $Stub.Add("Function " + $Command + " { [Console]::Out.WriteLine('CANARY " + $Command + "'); throw 'Sandbox stub: " + $Command + "' }")
    }
    $Index = [Array]::IndexOf($Body, "# MAIN")
    If ($Index -lt 0) { throw "No '# MAIN' line to insert the stubs before." }
    $Body = @($Body[0..($Index - 1)]) + @($Stub) + @($Body[$Index..($Body.Count - 1)])
    $Folder = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath ("sut-" + [Guid]::NewGuid().ToString("N"))
    $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $Folder
    $Copy = Join-Path -Path $Folder -ChildPath $script:OWICScriptName
    [System.IO.File]::WriteAllText($Copy, (($Body -join "`r`n") + "`r`n"), [System.Text.Encoding]::ASCII)
    return $Copy
}

Function Invoke-OWICSandbox {
    # Runs a sandbox copy with -File in a child process (of the current edition, or -Exe) whose PSModulePath is -ModulePath (Get-OWICChildModulePath by default), and returns its exit code and standard output; with -Command, runs that command instead of the copy
    Param ([Parameter(Mandatory = $false)][String] $Path = "", [Parameter(Mandatory = $false)][String[]] $Arguments = @(), [Parameter(Mandatory = $false)][String] $Exe = "", [Parameter(Mandatory = $false)][String] $ModulePath = "", [Parameter(Mandatory = $false)][String] $Command = "")
    If ([String]::IsNullOrEmpty($Exe) -eq $true) { $Exe = (Get-Process -Id $PID).Path }
    If ([String]::IsNullOrEmpty($ModulePath) -eq $true) { $ModulePath = Get-OWICChildModulePath }
    $Saved = [Environment]::GetEnvironmentVariable("PSModulePath", "Process")
    $global:LASTEXITCODE = -999
    Try {
        [Environment]::SetEnvironmentVariable("PSModulePath", $ModulePath, "Process")
        # A 5.1 child's standard error can become an ErrorRecord, so keep the preference at Continue
        $ErrorActionPreference = "Continue"
        If ([String]::IsNullOrEmpty($Command) -eq $false) {
            $Output = & $Exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $Command 2>&1
        } Else {
            $Output = & $Exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Path @Arguments 2>&1
        }
        $Code = $LASTEXITCODE
    } Finally {
        [Environment]::SetEnvironmentVariable("PSModulePath", $Saved, "Process")
    }
    return [PSCustomObject]@{ ExitCode = $Code; Output = (@($Output | ForEach-Object { [String]$_ }) -join "`n") }
}
