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
    # Returns a file security object for a mocked Get-Acl: full control for Administrators and SYSTEM, plus Modify for each SID in -Writers (inherit-only with -InheritOnly, deny with -Deny), plus ReadAndExecute for each SID in -Readers
    Param ([String[]] $Writers = @(), [String[]] $Readers = @(), [Switch] $InheritOnly, [Switch] $Deny)
    $Acl = New-Object -TypeName System.Security.AccessControl.DirectorySecurity
    $Acl.SetAccessRuleProtection($true, $false)
    $Rule = { Param ($Sid, $Rights, $Propagation, $Type) New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList ([System.Security.Principal.SecurityIdentifier]$Sid), ([System.Security.AccessControl.FileSystemRights]$Rights), ([System.Security.AccessControl.InheritanceFlags]"ContainerInherit, ObjectInherit"), ([System.Security.AccessControl.PropagationFlags]$Propagation), ([System.Security.AccessControl.AccessControlType]$Type) }
    ForEach ($Sid in @("S-1-5-32-544", "S-1-5-18")) { $Acl.AddAccessRule((& $Rule $Sid "FullControl" "None" "Allow")) }
    $Propagation = "None"
    If ($InheritOnly) { $Propagation = "InheritOnly" }
    $Type = "Allow"
    If ($Deny) { $Type = "Deny" }
    ForEach ($Sid in $Writers) { $Acl.AddAccessRule((& $Rule $Sid "Modify" $Propagation $Type)) }
    ForEach ($Sid in $Readers) { $Acl.AddAccessRule((& $Rule $Sid "ReadAndExecute" "None" "Allow")) }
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
    # Read-only permission and signature checks answer as on a well-kept workstation (admin-only permissions, a valid signature) unless a test mocks them again
    Mock -ModuleName $ModuleName -CommandName Get-Acl -MockWith { New-OWICFakeAcl }
    Mock -ModuleName $ModuleName -CommandName Get-AuthenticodeSignature -MockWith { [PSCustomObject]@{ Status = "Valid" } }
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

Function New-OWICSandboxCopy {
    # Copies the script into a TestDrive folder without line 1 (#Requires -Modules Dism,OZOLogger -Version 5.1 -RunAsAdministrator), so it runs unelevated without the modules, and inserts stubs just before the "# MAIN" line:
    # a fake New-OZOLogger that writes each message to standard output, and a throwing function for every external command, which shadows the real cmdlet (a canary: a call ends the job with a failure, never a change).
    Param ([Parameter(Mandatory = $true)][String] $Path, [Switch] $LoggerThrows)
    $Lines = @(Get-Content -LiteralPath $Path)
    If ($Lines[0] -notlike "#Requires *") { throw "Line 1 of the script isn't a #Requires line; the sandbox copy would drift." }
    $Body = @($Lines[1..($Lines.Count - 1)])
    $Stub = [System.Collections.Generic.List[String]]::new()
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
    # Runs a sandbox copy with -File in a child process of the current edition and returns its exit code and standard output
    Param ([Parameter(Mandatory = $true)][String] $Path, [Parameter(Mandatory = $false)][String[]] $Arguments = @())
    $Exe = (Get-Process -Id $PID).Path
    $Output = & $Exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Path @Arguments 2>&1
    return [PSCustomObject]@{ ExitCode = $LASTEXITCODE; Output = (@($Output | ForEach-Object { [String]$_ }) -join "`n") }
}
