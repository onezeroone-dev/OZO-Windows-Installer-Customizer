# Module prerequisite tests: run a sandbox copy of the whole script with -File in a Windows PowerShell 5.1 and a PowerShell 7 child, with #Requires -Modules kept (only -RunAsAdministrator removed), and check which OZO and OZOFiles copies it loads and its exit codes (powershell-pitfalls.md, "exit 1 becomes 0 under -File when #Requires loads ...").
# The child's PSModulePath holds a fake OZOLogger, the development OZO and OZOFiles cloned beside this repo (or fakes just below the minimums), and Windows PowerShell's own modules; never a copy from the PowerShell Gallery.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSReviewUnusedParameter", "ScriptPath", Justification = "Pester container data; read in BeforeAll.")]
Param (
    [Parameter(Mandatory = $false)][String] $ScriptPath = ""
)

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OWICTestSupport.ps1")
    $script:Target = $script:OWICScriptPath
    If ([String]::IsNullOrEmpty($ScriptPath) -eq $false) { $script:Target = $ScriptPath }
    $script:DevOZOBase = Split-Path -Path $script:OWICDevModule["OZO"].Manifest -Parent
    $script:DevOZOFilesBase = Split-Path -Path $script:OWICDevModule["OZOFiles"].Manifest -Parent
    # Read each development module's version from its manifest, so the tests follow its releases, and the minimum the script's #Requires asks for, which that version must meet
    $script:DevModuleVersion = @{}
    $script:RequiredModuleMinimum = @{}
    ForEach ($ModuleName in @("OZO", "OZOFiles")) { $script:DevModuleVersion[$ModuleName] = [Version](Import-PowerShellDataFile -LiteralPath $script:OWICDevModule[$ModuleName].Manifest).ModuleVersion }
    ForEach ($Module in (Get-OWICScriptAst -Path $script:Target).ScriptRequirements.RequiredModules) { $script:RequiredModuleMinimum[$Module.Name] = $Module.Version }
    # Fakes just below the minimums, so a test that would pass on an older minimum can't pass by accident; nothing runs while they load
    $script:OldOZOFolder = New-OWICModuleFolder -Folder "OldOZO" -Name "OZO" -Version "1.9.1" -Guid "c3ef00b7-bd75-482f-bbe1-9291799943b9" -Body 'Function Get-OZOFakeOld { "old" }'
    $script:OldOZOFilesFolder = New-OWICModuleFolder -Folder "OldOZOFiles" -Name "OZOFiles" -Version "1.2.0" -Guid "00000000-0000-0000-0000-0000000000f1" -Body 'Function Get-OZOFilesFakeOld { "old" }'
    # A configuration whose Paths validate, with no jobs, in TestDrive
    $Root = Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath ("rq-" + [Guid]::NewGuid().ToString("N"))
    $Temp = Join-Path -Path $Root -ChildPath "Temp"
    $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $Temp
    $Oscdimg = Join-Path -Path $Root -ChildPath "oscdimg.exe"
    [System.IO.File]::WriteAllBytes($Oscdimg, [Byte[]](1..4))
    $script:Configuration = New-OWICConfigurationFile -Configuration ([PSCustomObject]@{ Paths = [PSCustomObject]@{ TempDir = $Temp; OscdimgPath = $Oscdimg }; Jobs = @() })
    $script:Copy = New-OWICSandboxCopy -Path $script:Target
    # The hosts: Windows PowerShell 5.1 always, PowerShell 7 when installed
    $script:PowerShell51 = Join-Path -Path ([Environment]::SystemDirectory) -ChildPath "WindowsPowerShell\v1.0\powershell.exe"
    $script:PowerShell7 = [String](@(Get-Command -Name pwsh.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 | ForEach-Object { $_.Source }) -join "")
}

Describe "Module prerequisites under #Requires, in a -File child (consolidation)" -ForEach @(
    @{ HostName = "Windows PowerShell 5.1"; Key = "51" }
    @{ HostName = "PowerShell 7"; Key = "7" }
) {
    BeforeAll {
        $script:Exe = $(If ($Key -eq "51") { $script:PowerShell51 } Else { $script:PowerShell7 })
    }
    BeforeEach {
        If ([String]::IsNullOrEmpty($script:Exe) -eq $true) { Set-ItResult -Skipped -Because "PowerShell 7 isn't installed" }
    }
    It "RQ1 <HostName>: #Requires loads the development OZO and OZOFiles, never another copy, and a valid configuration exits 0" {
        # The development copies meet the minimums the script's #Requires asks for
        ForEach ($ModuleName in @("OZO", "OZOFiles")) {
            $script:RequiredModuleMinimum[$ModuleName] | Should -Not -BeNullOrEmpty -Because ("the script's #Requires names " + $ModuleName + " with a minimum version")
            $script:DevModuleVersion[$ModuleName] | Should -BeGreaterOrEqual $script:RequiredModuleMinimum[$ModuleName]
        }
        $Run = Invoke-OWICSandbox -Exe $script:Exe -Path $script:Copy -Arguments @("-Configuration", $script:Configuration)
        $Run.Output | Should -Match ("(?m)^STUB MODULE OZO " + [Regex]::Escape([String]$script:DevModuleVersion["OZO"]) + " " + [Regex]::Escape($script:DevOZOBase) + "\s*$")
        $Run.Output | Should -Match ("(?m)^STUB MODULE OZOFiles " + [Regex]::Escape([String]$script:DevModuleVersion["OZOFiles"]) + " " + [Regex]::Escape($script:DevOZOFilesBase) + "\s*$")
        $Run.Output | Should -Match "Processed zero jobs"
        $Run.Output | Should -Not -Match "CANARY"
        $Run.ExitCode | Should -Be 0
    }
    It "RQ2 <HostName>: still exits 1 when validation fails, with OZO and OZOFiles loaded by #Requires" {
        $Run = Invoke-OWICSandbox -Exe $script:Exe -Path $script:Copy -Arguments @("-Configuration", (Join-Path -Path (Get-OWICTestDriveRoot) -ChildPath "missing.json"))
        $Run.Output | Should -Match ("(?m)^STUB MODULE OZOFiles " + [Regex]::Escape([String]$script:DevModuleVersion["OZOFiles"]) + " ")
        $Run.Output | Should -Match "Configuration file does not exists"
        $Run.ExitCode | Should -Be 1
    }
    It "RQ3 <HostName>: refuses to run, exiting 1, with <Name> <Old> instead of <Minimum>" -ForEach @(
        @{ Name = "OZO"; Old = "1.9.1"; Minimum = "1.10.0" }
        @{ Name = "OZOFiles"; Old = "1.2.0"; Minimum = "1.3.0" }
    ) {
        If ($Name -eq "OZO") {
            $Folders = @($script:OldOZOFolder, (Split-Path -Path $script:DevOZOFilesBase -Parent))
        } Else {
            $Folders = @((Split-Path -Path $script:DevOZOBase -Parent), $script:OldOZOFilesFolder)
        }
        $ModulePath = Get-OWICChildModulePath -ModuleFolder $Folders
        # Skip only if a qualifying copy is where this child really looks (powershell-pitfalls.md: ask the child for its PSModulePath)
        $Probe = Invoke-OWICSandbox -Exe $script:Exe -ModulePath $ModulePath -Command ("@(Get-Module -ListAvailable -Name " + $Name + " | Where-Object { `$_.Version -ge [Version]'" + $Minimum + "' } | ForEach-Object { `$_.ModuleBase })")
        $Qualifying = @($Probe.Output -split "`n" | Where-Object { [String]::IsNullOrWhiteSpace($_) -eq $false })
        If ($Qualifying.Count -gt 0) { Set-ItResult -Skipped -Because ($Name + " " + $Minimum + " or later is installed where the child finds it: " + ($Qualifying -join "; ")); return }
        $Run = Invoke-OWICSandbox -Exe $script:Exe -ModulePath $ModulePath -Path $script:Copy -Arguments @("-Configuration", $script:Configuration)
        $Run.Output | Should -Not -Match "(?m)^(LOG|STUB MODULE)"
        # The refusal is #Requires' own, naming the module case-sensitively; 5.1 lists the missing modules, 7 names the module and its minimum
        $Run.Output | Should -Match "ScriptRequiresMissingModules|cannot be found with ModuleVersion"
        If ($Key -eq "51") {
            $Run.Output | Should -CMatch ("are missing: " + [Regex]::Escape($Name) + "\.")
        } Else {
            $Run.Output | Should -CMatch ("The module '" + [Regex]::Escape($Name) + "' cannot be found with ModuleVersion '" + [Regex]::Escape($Minimum) + "'")
        }
        $Run.ExitCode | Should -Be 1
    }
}

Describe "Shared module commands" {
    It "RQ4: every OZO and OZOFiles command the script calls is exported by the development module it requires" {
        $Ast = Get-OWICScriptAst -Path $script:Target
        $Names = @($Ast.FindAll({ Param ($Node) $Node -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ -like "*-OZO*" -and $_ -ne "New-OZOLogger" } | Sort-Object -Unique)
        $Names | Should -Be @("Get-OZOAclWriter", "New-OZOAdminOnlyDirectorySecurity", "Test-OZOMicrosoftSignature")
        ForEach ($Name in $Names) {
            $Command = Get-Command -Name $Name -ErrorAction Stop
            @("OZO", "OZOFiles") | Should -Contain $Command.ModuleName
            $Command.Module.ModuleBase | Should -BeIn @($script:DevOZOBase, $script:DevOZOFilesBase)
        }
    }
}
