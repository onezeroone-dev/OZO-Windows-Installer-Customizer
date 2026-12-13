#Requires -Modules Dism,OZOLogger -Version 5.1 -RunAsAdministrator

<#PSScriptInfo
    .VERSION 0.2.0
    .GUID 798c9379-3b13-41c0-a2d9-04c7957dff49
    .AUTHOR Andy Lievertz <alievertz@onezeroone.dev>
    .COMPANYNAME One Zero One
    .COPYRIGHT Copyright (C) 2025-2026 Andy Lievertz. Released under the GNU General Public License, version 2 only (GPL-2.0-only).
    .TAGS
    .LICENSEURI https://github.com/onezeroone-dev/OZO-Windows-Installer-Customizer/blob/main/LICENSE
    .PROJECTURI https://github.com/onezeroone-dev/OZO-Windows-Installer-Customizer
    .ICONURI
    .EXTERNALMODULEDEPENDENCIES Dism,OZOLogger
    .REQUIREDSCRIPTS
    .EXTERNALSCRIPTDEPENDENCIES
    .RELEASENOTES https://github.com/onezeroone-dev/OZO-Windows-Installer-Customizer/blob/main/CHANGELOG.md
    .PRIVATEDATA
#>

<#
    .SYNOPSIS
    Builds customized Windows installer ISOs from a JSON configuration file.
    .DESCRIPTION
    The ozo-windows-installer-customizer script builds customized Windows installer ISOs from the jobs in a JSON configuration file. For each enabled job, it exports one edition from the source ISO's install.wim, adds drivers, removes provisioned AppX packages, copies OEM logo, icon and wallpaper files, adds an Autounattend.xml answer file, and writes a new ISO with oscdimg.exe. Run it as Administrator.
    .PARAMETER Configuration
    Specifies the path to the JSON configuration file. The default is ozo-windows-installer-customizer.json in the folder that holds this script.
    .PARAMETER NoCleanup
    Keeps each job's temporary folder instead of deleting it, for testing and debugging.
    .PARAMETER WhatIf
    Shows which ISOs the script would build, after validating the configuration and the jobs, without building them.
    .PARAMETER Confirm
    Prompts you for confirmation before building each ISO.
    .EXAMPLE
    ozo-windows-installer-customizer -Configuration "C:\Imaging\Configuration\ozo-windows-installer-customizer.json"
    Builds an ISO for each enabled job in the configuration file.
    .EXAMPLE
    ozo-windows-installer-customizer -Configuration "C:\Imaging\Configuration\ozo-windows-installer-customizer.json" -WhatIf
    Validates the configuration and the jobs, and shows which ISOs would be built, without building them.
    .INPUTS
    None. You can't pipe objects to this script.
    .OUTPUTS
    None. The script writes its progress to the console and the Windows Event Log, and exits with 0 when the configuration validates and no enabled job fails (jobs skipped with -WhatIf or at the -Confirm prompt don't count as failed), and with 1 otherwise.
    .LINK
    https://github.com/onezeroone-dev/OZO-Windows-Installer-Customizer/blob/main/README.md
    .NOTES
    Run this script as Administrator.

    Copyright (C) 2025-2026 Andy Lievertz. SPDX-License-Identifier: GPL-2.0-only. This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License version 2 as published by the Free Software Foundation. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See https://www.gnu.org/licenses/old-licenses/gpl-2.0.html for details.
#>

# Parameters
[CmdletBinding(SupportsShouldProcess=$true)]
param(
    [Parameter(Mandatory=$false,HelpMessage="Specifies the path to the JSON configuration file. The default is ozo-windows-installer-customizer.json in the folder that holds this script.")][String]$Configuration = (Join-Path -Path $PSScriptRoot -ChildPath "ozo-windows-installer-customizer.json"),
    [Parameter(Mandatory=$false,HelpMessage="Keeps each job's temporary folder instead of deleting it, for testing and debugging.")][Switch]$NoCleanup
)
# Set StrictMode so that reading an undefined property is an error
Set-StrictMode -Version Latest

# CLASSES
# OWICJson class
Class OWICJson {
    # METHODS: Normalize static method; adds each missing named property with a null value, so that reading an optional key under Set-StrictMode does not throw, and replaces anything that is not a JSON object with an empty object
    static [PSCustomObject] Normalize([Object] $InputObject,[String[]] $Names) {
        # Control variable
        [PSCustomObject] $Return = $null
        # Determine if the input is a JSON object
        If ($null -ne $InputObject -And $InputObject.GetType().FullName -eq "System.Management.Automation.PSCustomObject") {
            # Input is a JSON object; use it
            $Return = $InputObject
        } Else {
            # Input is missing or is not a JSON object; use an empty object
            $Return = [PSCustomObject]@{}
        }
        # Iterate over the names
        ForEach ($Name in $Names) {
            # Determine if the property is missing
            If ($null -eq $Return.PSObject.Properties[$Name]) {
                # Property is missing; add it with a null value
                Add-Member -InputObject $Return -MemberType NoteProperty -Name $Name -Value $null
            }
        }
        # Return
        return $Return
    }
    # METHODS: List static method; returns the non-empty strings in a JSON value that may be missing, a single string or a list
    static [String[]] List([Object] $Value) {
        # Return
        return [String[]]@(@($Value) | Where-Object {$null -ne $_ -And [String]::IsNullOrEmpty([String]$_) -eq $false} | ForEach-Object {[String]$_})
    }
}

# OWICAcl class
Class OWICAcl {
    # METHODS: AdminOnlyDirectorySecurity static method; returns permissions that grant full control to Administrators (S-1-5-32-544) and SYSTEM (S-1-5-18) only, inherited by every subfolder and file, with inheritance from the parent removed
    static [System.Security.AccessControl.DirectorySecurity] AdminOnlyDirectorySecurity() {
        # Control variable
        [System.Security.AccessControl.DirectorySecurity] $Return = (New-Object -TypeName System.Security.AccessControl.DirectorySecurity)
        # Remove inheritance from the parent without copying the inherited entries
        $Return.SetAccessRuleProtection($true,$false)
        # Iterate over the Administrators and SYSTEM SIDs
        ForEach ($Sid in @("S-1-5-32-544","S-1-5-18")) {
            # Grant full control to this folder, its subfolders and files
            $Return.AddAccessRule((New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList ([System.Security.Principal.SecurityIdentifier]$Sid),([System.Security.AccessControl.FileSystemRights]::FullControl),([System.Security.AccessControl.InheritanceFlags]"ContainerInherit, ObjectInherit"),([System.Security.AccessControl.PropagationFlags]::None),([System.Security.AccessControl.AccessControlType]::Allow)))
        }
        # Return
        return $Return
    }
    # METHODS: NonAdminWriters static method; returns the broad non-admin principals (Users, Authenticated Users, Everyone, INTERACTIVE) that an allow entry lets write to, take ownership of or change the permissions of the object itself; entries that apply only to children are ignored, and deny entries are not subtracted
    static [String[]] NonAdminWriters([System.Security.AccessControl.FileSystemSecurity] $Acl) {
        # Local variables
        [Hashtable] $Principals = @{"S-1-5-32-545" = "Users"; "S-1-5-11" = "Authenticated Users"; "S-1-1-0" = "Everyone"; "S-1-5-4" = "INTERACTIVE"}
        [Int32]     $writeMask  = [Int32]([System.Security.AccessControl.FileSystemRights]"WriteData, AppendData, ChangePermissions, TakeOwnership")
        [System.Collections.Generic.List[String]] $Return = @()
        # Iterate over the explicit and inherited access rules by SID, so that the names do not depend on the system language
        ForEach ($Rule in @($Acl.GetAccessRules($true,$true,[System.Security.Principal.SecurityIdentifier]))) {
            # Determine if this is an allow entry for a broad non-admin principal that applies to the object itself and grants a write right
            If ($Rule.AccessControlType -eq [System.Security.AccessControl.AccessControlType]::Allow -And $Principals.ContainsKey($Rule.IdentityReference.Value) -And ($Rule.PropagationFlags -band [System.Security.AccessControl.PropagationFlags]::InheritOnly) -eq 0 -And ([Int32]$Rule.FileSystemRights -band $writeMask) -ne 0 -And $Return.Contains($Principals[$Rule.IdentityReference.Value]) -eq $false) {
                # Entry lets a broad non-admin principal write; add its name
                $Return.Add($Principals[$Rule.IdentityReference.Value])
            }
        }
        # Return
        return [String[]]$Return.ToArray()
    }
}

# OWICMain class
Class OWICMain {
    # PROPERTIES: Booleans, Longs, Strings
    [Boolean] $Validates = $true
    [Long]    $tempFree  = $null
    [String]  $jsonPath  = $null
    # PROPERTIES: PSCustomObjects
    [PSCustomObject] $Json      = $null
    [PSCustomObject] $ozoLogger = (New-OZOLogger)
    # PROPERTIES: Lists
    [System.Collections.Generic.List[String]] $Editions = @(
        "Home",
        "Home N",
        "Home Single Language",
        "Education",
        "Education N",
        "Pro",
        "Pro N",
        "Pro Education",
        "Pro Education N",
        "Pro for Workstations",
        "Pro N for Workstations",
        "Enterprise",
        "Enterprise N",
        "Enterprise Evaluation",
        "Enterprise N Evaluation"
        "Standard Evaluation",
        "Standard Evaluation (Desktop Experience)",
        "Datacenter Evaluation",
        "Datacenter Evaluation (Desktop Experience)"
    )
    [System.Collections.Generic.List[PSCustomObject]] $Jobs = @()
    # METHODS: Constructor method
    OWICMain($Configuration,$NoCleanup) {
        # Call Run without a cmdlet, so that every valid job is processed
        $this.Run($Configuration,$NoCleanup,$null)
    }
    # METHODS: Constructor method with the script's PSCmdlet, for -WhatIf and -Confirm
    OWICMain($Configuration,$NoCleanup,$Cmdlet) {
        # Call Run
        $this.Run($Configuration,$NoCleanup,$Cmdlet)
    }
    # METHODS: Run method
    Hidden [Void] Run($Configuration,$NoCleanup,$Cmdlet) {
        # Set properties
        $this.jsonPath  = $Configuration
        # Log that the process is starting
        $this.ozoLogger.Write("Starting process.","Information")
        # Determine if the configuration and the environment validate
        If (($this.ValidateConfiguration() -And $this.ValidateEnvironment()) -eq $true) {
            # Configuration and environment validate; iterate over the enabled jobs, ignoring anything in Jobs that is not a JSON object
            ForEach($jobJson in @(@($this.Json.Jobs) | Where-Object {$null -ne $_ -And $_.GetType().FullName -eq "System.Management.Automation.PSCustomObject" -And $null -ne $_.PSObject.Properties["Enabled"] -And $_.Enabled -eq $true})) {
                # Add OscdimgPath, tempDir, noCleanup and tempFree to the job object
                Add-Member -InputObject $jobJson -MemberType NoteProperty -Name "OscdimgPath" -Value $this.Json.Paths.OscdimgPath -Force
                Add-Member -InputObject $jobJson -MemberType NoteProperty -Name "tempDir" -Value $this.Json.Paths.tempDir -Force
                Add-Member -InputObject $jobJson -MemberType NoteProperty -Name "noCleanup" -Value ([Boolean]$NoCleanup) -Force
                Add-Member -InputObject $jobJson -MemberType NoteProperty -Name "tempFree" -Value $this.tempFree -Force
                # Create the job and add it to the jobs list
                $newJob = [OWICJob]::new($jobJson)
                $this.Jobs.Add($newJob)
                # Warn if the job's answer file can be changed by non-admin users
                $this.WarnIfWritable($newJob.Json.Files.answerPath,"answer file")
                # Iterate over the job's drivers folders; warn if one can be changed by non-admin users
                ForEach ($Driver in [OWICJson]::List($newJob.Json.Drivers)) {
                    $this.WarnIfWritable($Driver,"drivers folder")
                }
            }
            # Iterate over the valid jobs
            ForEach ($Job in @($this.Jobs | Where-Object {$_.Validates -eq $true})) {
                # Determine if there is no cmdlet (every job runs) or the operator confirms this job (-WhatIf and -Confirm)
                If ($null -eq $Cmdlet -Or $Cmdlet.ShouldProcess($Job.targetISOPath,"Build customized ISO") -eq $true) {
                    # No cmdlet, or the operator confirms the job; call CustomizeISO
                    $Job.CustomizeISO()
                } Else {
                    # Job is skipped by -WhatIf or declined at the -Confirm prompt; mark it as skipped
                    $Job.Skipped = $true
                    $Job.Messages.Add("Skipped: -WhatIf, or declined at the -Confirm prompt.")
                }
            }
        } Else {
            # Configuration or environment does not validate; set Validates
            $this.Validates = $false
        }
        # Call Report
        $this.Report()
        # Log that the process is complete
        $this.ozoLogger.Write("Process complete.","Information")
    }
    # METHODS: ValidateConfiguration method
    Hidden [Boolean] ValidateConfiguration() {
        # Control variable
        [Boolean] $Return = $true
        # Determine if the configuration file path is set and the file exists
        If ([String]::IsNullOrEmpty($this.jsonPath) -eq $false -And (Test-Path -LiteralPath $this.jsonPath) -eq $true) {
            # File exists; try to read it and convert it from JSON
            Try {
                $this.Json = (Get-Content -LiteralPath $this.jsonPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop)
                # Success; add any missing keys the script reads, so that a missing key is reported rather than stopping the script under Set-StrictMode
                $this.Json = [OWICJson]::Normalize($this.Json,@("Paths","Jobs"))
                $this.Json.Paths = [OWICJson]::Normalize($this.Json.Paths,@("TempDir","OscdimgPath"))
                # Warn if the configuration file can be changed by non-admin users
                $this.WarnIfWritable($this.jsonPath,"configuration file")
            } Catch {
                # Failure
                $this.ozoLogger.Write("Invalid JSON.","Error")
                $Return = $false
            }
        } Else {
            # Path is not set or the file does not exist; log the error
            $this.ozoLogger.Write("Configuration file does not exists or is not accessible.","Error")
            $Return = $false
        }
        # Return
        return $Return
    }
    # METHODS: ValidateEnvironment method
    Hidden [Boolean] ValidateEnvironment() {
        # Control variable
        [Boolean] $Return = $true
        # Local variables
        [String] $tempDrive = $null
        # Determine if TempDir contains spaces
        If ($this.Json.Paths.TempDir -Match " ") {
            # TempDir contains spaces; log the error (an oscdimg.exe limitation)
            $this.ozoLogger.Write("Path to temporary directory cannot contain spaces. This is a limitation of the Microsoft oscdimg.exe command.","Error")
            $Return = $false
        }
        # Try to check that TempDir exists and is on a fixed drive, and get its free space
        Try {
            # Determine if TempDir is not set or does not exist; Test-Path returns $false rather than throwing, so test its result
            If ([String]::IsNullOrEmpty($this.Json.Paths.TempDir) -eq $true -Or (Test-Path -LiteralPath $this.Json.Paths.TempDir -PathType Container) -eq $false) {
                # TempDir is not set or does not exist; throw to the Catch block
                throw "Temporary directory does not exist."
            }
            # TempDir exists; get its drive letter and free space
            $tempDrive = (Get-Item -LiteralPath $this.Json.Paths.TempDir -ErrorAction Stop).PSDrive.Name
            $this.tempFree = (Get-Volume -DriveLetter $tempDrive -ErrorAction Stop).SizeRemaining
            # Determine if the TempDir drive is not fixed
            If ((Get-Volume -DriveLetter $tempDrive -ErrorAction Stop).DriveType -ne "Fixed") {
                # Drive is not fixed; log the error
                $this.ozoLogger.Write("Temporary directory is not on a fixed drive.","Error")
                $Return = $false
            }
            # Success
        } Catch {
            # Failure; TempDir is missing or its volume cannot be read, so log the error
            $this.ozoLogger.Write("Temporary directory does not exist.","Error")
            $Return = $false
        }
        # Determine if OscdimgPath is not set or the file does not exist
        If ([String]::IsNullOrEmpty($this.Json.Paths.OscdimgPath) -eq $true -Or (Test-Path -LiteralPath $this.Json.Paths.OscdimgPath -PathType Leaf) -eq $false) {
            # oscdimg.exe is not found; log the error
            $this.ozoLogger.Write("Did not find oscdimg.exe.","Error")
            $Return = $false
        } Else {
            # oscdimg.exe is found; warn if it can be changed by non-admin users
            $this.WarnIfWritable($this.Json.Paths.OscdimgPath,"oscdimg.exe")
            # Try to check its Authenticode signature; a signature that is not valid is reported but does not stop the script
            Try {
                [String] $signatureStatus = [String](Get-AuthenticodeSignature -LiteralPath $this.Json.Paths.OscdimgPath -ErrorAction Stop).Status
                # Determine if the signature is not valid
                If ($signatureStatus -ne "Valid") {
                    # Signature is not valid; warn
                    $this.ozoLogger.Write(("The Authenticode signature of oscdimg.exe at " + $this.Json.Paths.OscdimgPath + " is not valid (" + $signatureStatus + "). Use the copy installed by the Windows ADK Deployment Tools."),"Warning")
                }
                # Success
            } Catch {
                # Failure; warn that the signature cannot be checked
                $this.ozoLogger.Write(("Unable to check the Authenticode signature of oscdimg.exe at " + $this.Json.Paths.OscdimgPath + "."),"Warning")
            }
        }
        # Return
        return $Return
    }
    # METHODS: WarnIfWritable method; logs a warning when a file or folder the script trusts can be changed by broad non-admin principals (a warning, not a failure, so that existing setups keep working)
    Hidden [Void] WarnIfWritable([String] $Path,[String] $Description) {
        # Local variables
        [String[]] $Writers = @()
        # Determine if the path is set and exists; validation reports missing paths
        If ([String]::IsNullOrEmpty($Path) -eq $false -And (Test-Path -LiteralPath $Path) -eq $true) {
            # Path exists; try to read its permissions
            Try {
                $Writers = [OWICAcl]::NonAdminWriters((Get-Acl -LiteralPath $Path -ErrorAction Stop))
                # Determine if any broad non-admin principal can write to it
                If (@($Writers).Count -gt 0) {
                    # Broad non-admin principals can write to it; warn
                    $this.ozoLogger.Write(("The " + $Description + " " + $Path + " can be changed by " + ($Writers -Join(", ")) + ". Whoever can change it controls what this script runs as Administrator or puts into the image. Allow only Administrators and SYSTEM to write to it."),"Warning")
                }
                # Success
            } Catch {
                # Failure; warn that the permissions cannot be read
                $this.ozoLogger.Write(("Unable to read the permissions of the " + $Description + " " + $Path + "."),"Warning")
            }
        }
    }
    # METHODS: Report method
    [Void] Report() {
        # Determine if any jobs were processed
        If ($this.Jobs.Count -gt 0) {
            # At least one job was processed; determine if any job succeeded
            If (@($this.Jobs | Where-Object {$_.Success -eq $true -And $_.Skipped -eq $false}).Count -gt 0) {
                # At least one job succeeded; log their names
                $this.ozoLogger.Write(("Successfully processed the following jobs:`r`n" + (@($this.Jobs | Where-Object {$_.Success -eq $true -And $_.Skipped -eq $false} | ForEach-Object {$_.Json.Name}) -Join("`r`n"))),"Information")
                # Iterate over the successful jobs; log each job's messages to the event log only
                ForEach ($successJob in @($this.Jobs | Where-Object {$_.Success -eq $true -And $_.Skipped -eq $false})) {
                    $this.ozoLogger.writeOutput = $false
                    $this.ozoLogger.Write(("The " + $successJob.Json.Name + " job succeeded with the following messages:`r`n" + ($successJob.Messages -Join("`r`n"))),"Information")
                    $this.ozoLogger.writeOutput = $true
                }
            }
            # Determine if any jobs were skipped by -WhatIf or at the -Confirm prompt
            If (@($this.Jobs | Where-Object {$_.Skipped -eq $true}).Count -gt 0) {
                # At least one job was skipped; log their names
                $this.ozoLogger.Write(("The following jobs validated but were skipped (-WhatIf, or declined at the -Confirm prompt):`r`n" + (@($this.Jobs | Where-Object {$_.Skipped -eq $true} | ForEach-Object {$_.Json.Name}) -Join("`r`n"))),"Information")
            }
            # Determine if any job failed
            If (@($this.Jobs | Where-Object {$_.Success -eq $false}).Count -gt 0) {
                # At least one job failed; log their names
                $this.ozoLogger.Write(("The following jobs failed:`r`n" + (@($this.Jobs | Where-Object {$_.Success -eq $false} | ForEach-Object {$_.Json.Name}) -Join("`r`n"))),"Warning")
                # Iterate over the failed jobs; log each job's messages to the event log only
                ForEach ($failureJob in @($this.Jobs | Where-Object {$_.Success -eq $false})) {
                    $this.ozoLogger.writeOutput = $false
                    $this.ozoLogger.Write(("The " + $failureJob.Json.Name + " job failed with the following messages:`r`n" + ($failureJob.Messages -Join("`r`n"))),"Warning")
                    $this.ozoLogger.writeOutput = $true
                }
            }
            # Tell the operator where to find more detail
            $this.ozoLogger.Write("Please see the One Zero One Windows Event Provider Log for additional detail. If you have not installed the One Zero One Windows Event Provider, messages can be found in the Microsoft Windows PowerShell Event Log Provider under event ID 4100.","Information")
        } Else {
            # No jobs were processed; warn
            $this.ozoLogger.Write("Processed zero jobs.","Warning")
        }
    }
    # METHODS: ExitCode method; returns 0 when the configuration and environment validate and no job failed (skipped jobs do not count as failed), otherwise 1
    [Int32] ExitCode() {
        # Determine if the configuration and environment validate and no job failed
        If ($this.Validates -eq $true -And @($this.Jobs | Where-Object {$_.Success -eq $false}).Count -eq 0) {
            # Configuration validates and no job failed; return 0
            return 0
        }
        # Configuration does not validate or a job failed; return 1
        return 1
    }
}

# OWICJob class
Class OWICJob {
    # PROPERTIES: Booleans, Strings
    [Boolean] $Validates     = $true
    [Boolean] $Success       = $true
    [Boolean] $Skipped       = $false
    [String]  $dvdDir        = $null
    [String]  $iconFile      = $null
    [String]  $jobTempDir    = $null
    [String]  $logoFile      = $null
    [String]  $mountDir      = $null
    [String]  $mountDrive    = $null
    [String]  $OscdimgPath   = $null
    [String]  $targetISOPath = $null
    [String]  $wallpaperFile = $null
    [String]  $wimDir        = $null
    # PROPERTIES: PSCustomObjects
    [PSCustomObject] $Json   = $null
    # PROPERTIES: Lists
    [System.Collections.Generic.List[String]] $Messages = @()
    # METHODS: Constructor method
    OWICJob($Json) {
        # Set properties; make sure the keys the script reads exist, so that a missing optional key does not stop the script under Set-StrictMode
        $this.Json       = [OWICJson]::Normalize($Json,@("Name","OSName","Version","Edition","Feature","Build","Files","Drivers","removeAppxProvisionedPackages","OscdimgPath","tempDir","noCleanup","tempFree"))
        $this.Json.Files = [OWICJson]::Normalize($this.Json.Files,@("answerPath","sourceISOPath","logoPath","iconPath","wallpaperPath"))
        # Determine if tempDir is set
        If ([String]::IsNullOrEmpty($this.Json.tempDir) -eq $false) {
            # tempDir is set; build the job temporary directory path
            $this.jobTempDir = (Join-Path -Path $this.Json.tempDir -ChildPath ((New-Guid).Guid + "-ozo-windows-installer-customizer"))
        }
        # Log that the job is starting
        $this.Messages.Add("Processing job.")
        # Call ValidateJob to determine if the job validates
        If ($this.ValidateJob() -eq $true) {
            # Job validates; log it and set Validates
            $this.Messages.Add("Job validates.")
            $this.Validates = $true
        } Else {
            # Job does not validate; log it and set Validates and Success
            $this.Messages.Add("Job does not validate.")
            $this.Validates = $false
            $this.Success   = $false
        }
    }
    # METHODS: ValidateJob method
    Hidden [Boolean] ValidateJob() {
        # Control variable
        [Boolean] $Return = $true
        # Local variables
        [Xml] $answerXml = $null
        # Determine if Name is not set
        If ([String]::IsNullOrEmpty($this.Json.Name) -eq $true) {
            # Name is not set; log the error
            $this.Messages.Add("Job configuration is missing Name.")
            $Return = $false
        }
        # Determine if OSName is not set
        If ([String]::IsNullOrEmpty($this.Json.OSName) -eq $true) {
            # OSName is not set; log the error
            $this.Messages.Add("Job configuration is missing OSName.")
            $Return = $false
        }
        # Determine if Version is not set
        If ([String]::IsNullOrEmpty($this.Json.Version) -eq $true) {
            # Version is not set; log the error
            $this.Messages.Add("Job configuration is missing Version.")
            $Return = $false
        }
        # Determine if Edition is not set
        If ([String]::IsNullOrEmpty($this.Json.Edition) -eq $true) {
            # Edition is not set; log the error
            $this.Messages.Add("Job configuration is missing Edition.")
            $Return = $false
        }
        # Determine if Feature is not set
        If ([String]::IsNullOrEmpty($this.Json.Feature) -eq $true) {
            # Feature is not set; log the error
            $this.Messages.Add("Job configuration is missing Feature.")
            $Return = $false
        }
        # Determine if Build is not set
        If ([String]::IsNullOrEmpty($this.Json.Build) -eq $true) {
            # Build is not set; log the error
            $this.Messages.Add("Job configuration is missing Build.")
            $Return = $false
        }
        # Determine if answerPath is not set
        If ([String]::IsNullOrEmpty($this.Json.Files.answerPath) -eq $true) {
            # answerPath is not set; log the error
            $this.Messages.Add("Job configuration is missing answerPath.")
            $Return = $false
        } Else {
            # answerPath is set; determine if the file exists
            If ((Test-Path -LiteralPath $this.Json.Files.answerPath -PathType Leaf) -eq $true) {
                # File exists; try to read it as XML
                Try {
                    $answerXml = [Xml](Get-Content -LiteralPath $this.Json.Files.answerPath -Raw -ErrorAction Stop)
                    # Success; try to get the logo file name from the answer file
                    Try {
                        $this.logoFile = (Split-Path -Path (($answerXml.unattend.settings | Where-Object {$_.pass -eq "specialize"}).component | Where-Object {$_.name -eq "Microsoft-Windows-Shell-Setup"}).OEMInformation.Logo -Leaf -ErrorAction Stop)
                        # Success
                    } Catch {
                        # Failure
                        $this.Messages.Add("Unable to read logo path from Autounattend XML.")
                    }
                    # Try to get the icon file name from the answer file
                    Try {
                        $this.iconFile = (Split-Path -Path (($answerXml.unattend.settings | Where-Object {$_.pass -eq "oobeSystem"}).component | Where-Object {$_.name -eq "Microsoft-Windows-Shell-Setup"}).Themes.BrandIcon -Leaf -ErrorAction Stop)
                        # Success
                    } Catch {
                        # Failure
                        $this.Messages.Add("Unable to read icon path from Autounattend XML.")
                    }
                    # Try to get the wallpaper file name from the answer file
                    Try {
                        $this.wallpaperFile = (Split-Path -Path (($answerXml.unattend.settings | Where-Object {$_.pass -eq "oobeSystem"}).component | Where-Object {$_.name -eq "Microsoft-Windows-Shell-Setup"}).Themes.DesktopBackground -Leaf -ErrorAction Stop)
                        # Success
                    } Catch {
                        # Failure
                        $this.Messages.Add("Unable to read wallpaper path from Autounattend XML.")
                    }
                } Catch {
                    # Failure; the answer file is not valid XML, so log the error
                    $this.Messages.Add("Answer file contains invalid XML.")
                    $Return = $false
                }
            } Else {
                # File does not exist; log the error
                $this.Messages.Add("Answer file specified but file not found.")
                $Return = $false
            }
        }
        # Determine if sourceISOPath is not set
        If ([String]::IsNullOrEmpty($this.Json.Files.sourceISOPath) -eq $true) {
            # sourceISOPath is not set; log the error
            $this.Messages.Add("Job configuration is missing sourceISOPath.")
            $Return = $false
        } Else {
            # sourceISOPath is set; determine if it contains spaces
            If ($this.Json.Files.sourceISOPath -Match " ") {
                # Path contains spaces; log the error, since oscdimg.exe cannot handle them
                $this.Messages.Add("The sourceISOPath contains spaces. Due to a limitation with oscdimg.exe, this path cannot contain spaces.")
                $Return = $false
            }
            # Determine if the source ISO exists
            If ((Test-Path -LiteralPath $this.Json.Files.sourceISOPath -PathType Leaf) -eq $true) {
                # Source ISO exists; build targetISOPath from the job details
                $this.targetISOPath = (Join-Path -Path (Split-Path -Path $this.Json.Files.sourceISOPath -Parent) -ChildPath ("OZO-" + $this.Json.OSName + "-" + $this.Json.Version + "-" + $this.Json.Edition + "-" + $this.Json.Feature + "-" + $this.Json.Build + ".iso"))
                # Determine if the target ISO already exists
                If ((Test-Path -LiteralPath $this.targetISOPath) -eq $true) {
                    # Target ISO exists; log that the job is skipped (it counts as failed)
                    $this.Messages.Add("Target ISO exists; skipping.")
                    $Return = $false
                }
                # Determine if the TempDir drive has less than four times the source ISO size free
                If ($this.Json.tempFree -lt ((Get-Item -LiteralPath $this.Json.Files.sourceISOPath).Length * 4)) {
                    # Drive does not have enough free space; log the error
                    $this.Messages.Add("Drive does not have enough free space; requires size of ISO x 4.")
                    $Return = $false
                }
            } Else {
                # Source ISO does not exist; log the error
                $this.Messages.Add("Source ISO specified but file not found.")
                $Return = $false
            }
        }
        # Determine if logoPath is set
        If ([String]::IsNullOrEmpty($this.Json.Files.logoPath) -eq $false) {
            # logoPath is set; determine if the file does not exist
            If ((Test-Path -LiteralPath $this.Json.Files.logoPath -PathType Leaf) -eq $false) {
                # File does not exist; log the error
                $this.Messages.Add("Logo path specified but file not found.")
                $Return = $false
            }
        }
        # Determine if iconPath is set
        If ([String]::IsNullOrEmpty($this.Json.Files.iconPath) -eq $false) {
            # iconPath is set; determine if the file does not exist
            If ((Test-Path -LiteralPath $this.Json.Files.iconPath -PathType Leaf) -eq $false) {
                # File does not exist; log the error
                $this.Messages.Add("Icon path specified but file not found.")
                $Return = $false
            }
        }
        # Determine if wallpaperPath is set
        If ([String]::IsNullOrEmpty($this.Json.Files.wallpaperPath) -eq $false) {
            # wallpaperPath is set; determine if the file does not exist
            If ((Test-Path -LiteralPath $this.Json.Files.wallpaperPath -PathType Leaf) -eq $false) {
                # File does not exist; log the error
                $this.Messages.Add("Wallpaper path specified but file not found.")
                $Return = $false
            }
        }
        # Determine if any drivers folders are set
        If (@([OWICJson]::List($this.Json.Drivers)).Count -gt 0) {
            # At least one drivers folder is set; iterate over them
            ForEach ($Driver in [OWICJson]::List($this.Json.Drivers)) {
                # Determine if the folder does not exist
                If ((Test-Path -LiteralPath $Driver) -eq $false) {
                    # Folder does not exist; log the error
                    $this.Messages.Add(("Missing drivers directory " + $Driver + "."))
                    $Return = $false
                }
            }
        } Else {
            # No drivers folders are set; log it
            $this.Messages.Add("No drivers directories specified.")
        }
        # Determine if no AppX packages are listed for removal
        If (@([OWICJson]::List($this.Json.removeAppxProvisionedPackages)).Count -eq 0) {
            # No AppX packages are listed; log it
            $this.Messages.Add("No AppxPackages specified.")
        }
        # Return
        return $Return
    }
    # METHODS: CustomizeISO method
    [Void] CustomizeISO() {
        # Try to call each step in order to set Success; Cleanup runs in Finally, so that an unexpected error still dismounts the images
        Try {
            $this.Success = (
                $this.CreateJobTempDirs() -And
                $this.MountISO() -And
                $this.CopyISO() -And
                $this.MoveWIM() -And
                $this.ExportIndex() -And
                $this.MountWIM() -And
                $this.CopyMediaAssets() -And
                $this.AddDrivers() -And
                $this.RemoveAppxPackages() -And
                $this.DismountWIM() -And
                $this.CopyAnswerFile() -And
                $this.WriteISO()
            )
        } Catch {
            # Failure; an unexpected error fails this job, and the next job still runs
            $this.Messages.Add(("Unexpected error: " + $_.Exception.Message))
            $this.Success = $false
        } Finally {
            # Call Cleanup to dismount the images and remove the temporary files
            $this.Cleanup()
        }
    }
    # METHODS: CreateJobTempDirs method
    Hidden [Boolean] CreateJobTempDirs() {
        # Control variable
        [Boolean] $Return = $true
        # Try to create jobTempDir
        Try {
            New-Item -ItemType Directory -Path $this.jobTempDir -ErrorAction Stop
            # Folder created; try to allow only Administrators and SYSTEM into it before anything is copied there, so that other users cannot change the image contents during the build
            Try {
                Set-Acl -LiteralPath $this.jobTempDir -AclObject ([OWICAcl]::AdminOnlyDirectorySecurity()) -ErrorAction Stop
                # Success
            } Catch {
                # Failure; log it (the folder exists, so Cleanup removes it)
                $this.Messages.Add(("Unable to restrict the permissions of the job temporary directory " + $this.jobTempDir + " to Administrators and SYSTEM."))
                # Return
                return $false
            }
            # Set the subfolder paths
            $this.dvdDir   = (Join-Path -Path $this.jobTempDir -ChildPath "DVD")
            $this.wimDir   = (Join-Path -Path $this.jobTempDir -ChildPath "WIM")
            $this.mountDir = (Join-Path -Path $this.jobTempDir -ChildPath "Mount")
            # Try to create the subfolders
            Try {
                New-Item -ItemType Directory -Path $this.dvdDir -Force -ErrorAction Stop
                New-Item -ItemType Directory -Path $this.wimDir -Force -ErrorAction Stop
                New-Item -ItemType Directory -Path $this.mountDir -Force -ErrorAction Stop
                # Success
            } Catch {
                # Failure
                $this.Messages.Add(("Unable to create one or more subdirectories of " + $this.jobTempDir))
                $Return = $false
            }
        } Catch {
            # Failure
            $this.Messages.Add("Failed to create temporary job directory")
            $Return = $false
        }

        # Return
        return $Return
    }
    # METHODS: MountISO method
    Hidden [Boolean] MountISO() {
        # Control variable
        [Boolean] $Return = $true
        # Try to mount the source ISO
        Try {
            Mount-DiskImage -ImagePath $this.Json.Files.sourceISOPath -ErrorAction Stop
            # ISO mounted; get its drive letter
            $this.mountDrive = (Get-DiskImage -ImagePath $this.Json.Files.sourceISOPath -ErrorAction Stop | Get-Volume -ErrorAction Stop).DriveLetter
            # Determine if Windows did not assign a drive letter
            If ([String]::IsNullOrWhiteSpace($this.mountDrive) -eq $true) {
                # No drive letter; throw to the Catch block
                throw "The mounted ISO has no drive letter."
            }
            # Success
        } Catch {
            # Failure
            $this.Messages.Add("Failed to mount source ISO")
            $Return = $false
        }
        # Return
        return $Return
    }
    # METHODS: CopyISO method
    Hidden [Boolean] CopyISO() {
        # Control variable
        [Boolean] $Return = $true
        # Try to copy the ISO contents to the DVD folder
        Try {
            Copy-Item -Path ($this.mountDrive + ":\*") -Recurse -Destination ($this.dvdDir + "\") -ErrorAction Stop
            # Success
        } Catch {
            # Failure
            $this.Messages.Add("Failed to copy ISO contents to the DVD directory")
            $Return = $false
        }
        # Return
        return $Return
    }
    # METHODS: MoveWIM method
    Hidden [Boolean] MoveWIM() {
        # Control variable
        [Boolean] $Return = $true
        # Try to move install.wim from the DVD folder to the WIM folder
        Try {
            Move-Item -Path (Join-Path -Path $this.dvdDir -ChildPath "sources\install.wim") -Destination ($this.wimDir + "\") -ErrorAction Stop
            # Success
        } Catch {
            # Failure
            $this.Messages.Add("Failed to move the WIM")
            $Return = $false
        }
        # Return
        return $Return
    }
    # METHODS: ExportIndex method
    Hidden [Boolean] ExportIndex() {
        # Control variable
        [Boolean] $Return    = $true
        # Local variables
        [String]  $IndexName = ($this.Json.OSName + " " + $this.Json.Version + " " + $this.Json.Edition)
        # Try to export the edition to a new install.wim in the DVD folder
        Try {
            Export-WindowsImage -SourceName $IndexName -SourceImagePath (Join-Path -Path $this.wimDir -ChildPath "install.wim") -DestinationImagePath (Join-Path -Path $this.dvdDir -ChildPath "sources\install.wim") -ErrorAction Stop
            # Success
        } Catch {
            # Failure
            $this.Messages.Add(("Failed to export the " + $IndexName + " index"))
            $Return = $false
        }
        # Return
        return $Return
    }
    # METHODS: MountWIM method
    Hidden [Boolean] MountWIM() {
        # Control variable
        [Boolean] $Return = $true
        # Try to mount the exported image
        Try {
            Mount-WindowsImage -Path $this.mountDir -ImagePath (Join-Path -Path $this.dvdDir -ChildPath "sources\install.wim") -Index 1 -ErrorAction Stop
            # Success
        } Catch {
            # Failure
            $this.Messages.Add("Failed to mount WIM")
            $Return = $false
        }
        # Return
        return $Return
    }
    # METHODS: CopyMediaAssets method
    Hidden [Boolean] CopyMediaAssets() {
        # Control variable
        [Boolean] $Return = $true
        # Determine if the answer file names any media files
        If ([String]::IsNullOrEmpty($this.logoFile) -eq $false -Or [String]::IsNullOrEmpty($this.iconFile) -eq $false -Or [String]::IsNullOrEmpty($this.wallpaperFile) -eq $false) {
            # Answer file names media files; try to create the OEM folder in the image
            Try {
                New-Item -ItemType Directory -Path (Join-Path -Path $this.mountDir -ChildPath "Windows\System32\OEM") -Force -ErrorAction Stop
                # OEM folder created; determine if the answer file names a logo
                If ([String]::IsNullOrEmpty($this.logoFile) -eq $false) {
                    # Answer file names a logo; determine if logoPath is set and the file exists
                    If ([String]::IsNullOrEmpty($this.Json.Files.logoPath) -eq $false -And (Test-Path -LiteralPath $this.Json.Files.logoPath -PathType Leaf) -eq $true) {
                        # logoPath is set and the file exists; try to copy it to the OEM folder under the name in the answer file
                        Try {
                            Copy-Item -LiteralPath $this.Json.Files.logoPath -Destination (Join-Path -Path $this.mountDir -ChildPath (Join-Path -Path "Windows\System32\OEM" -ChildPath $this.logoFile)) -ErrorAction Stop
                            # Success
                        } Catch {
                            # Failure
                            $this.Messages.Add("Failed to copy logo file.")
                            $Return = $false
                        }
                    } Else {
                        # logoPath is not set or the file does not exist; log the error
                        $this.Messages.Add("Logo is specified in the Autounattend XML but (a) not specified in the job configuration or (b) specified in the job configuration but the file is missing or not accessible.")
                        $Return = $false
                    }
                } Else {
                    # Answer file names no logo; log it
                    $this.Messages.Add("No logo path found in the Autounattend XML.")
                }
                # Determine if the answer file names an icon
                If ([String]::IsNullOrEmpty($this.iconFile) -eq $false) {
                    # Answer file names an icon; determine if iconPath is set and the file exists
                    If ([String]::IsNullOrEmpty($this.Json.Files.iconPath) -eq $false -And (Test-Path -LiteralPath $this.Json.Files.iconPath -PathType Leaf) -eq $true) {
                        # iconPath is set and the file exists; try to copy it to the OEM folder under the name in the answer file
                        Try {
                            Copy-Item -LiteralPath $this.Json.Files.iconPath -Destination (Join-Path -Path $this.mountDir -ChildPath (Join-Path -Path "Windows\System32\OEM" -ChildPath $this.iconFile)) -ErrorAction Stop
                            # Success
                        } Catch {
                            # Failure
                            $this.Messages.Add("Failed to copy icon file.")
                            $Return = $false
                        }
                    } Else {
                        # iconPath is not set or the file does not exist; log the error
                        $this.Messages.Add("Icon is specified in the Autounattend XML but (a) not specified in the job configuration or (b) specified in the job configuration but the file is missing or not accessible.")
                        $Return = $false
                    }
                } Else {
                    # Answer file names no icon; log it
                    $this.Messages.Add("No icon path found in the Autounattend XML.")
                }
                # Determine if the answer file names a wallpaper
                If ([String]::IsNullOrEmpty($this.wallpaperFile) -eq $false) {
                    # Answer file names a wallpaper; determine if wallpaperPath is set and the file exists
                    If ([String]::IsNullOrEmpty($this.Json.Files.wallpaperPath) -eq $false -And (Test-Path -LiteralPath $this.Json.Files.wallpaperPath -PathType Leaf) -eq $true) {
                        # wallpaperPath is set and the file exists; try to copy it to the OEM folder under the name in the answer file
                        Try {
                            Copy-Item -LiteralPath $this.Json.Files.wallpaperPath -Destination (Join-Path -Path $this.mountDir -ChildPath (Join-Path -Path "Windows\System32\OEM" -ChildPath $this.wallpaperFile)) -ErrorAction Stop
                            # Success
                        } Catch {
                            # Failure
                            $this.Messages.Add("Failed to copy wallpaper file.")
                            $Return = $false
                        }
                    } Else {
                        # wallpaperPath is not set or the file does not exist; log the error
                        $this.Messages.Add("Wallpaper is specified in the Autounattend XML but (a) not specified in the job configuration or (b) specified in the job configuration but the file is missing or not accessible.")
                        $Return = $false
                    }
                } Else {
                    # Answer file names no wallpaper; log it
                    $this.Messages.Add("No wallpaper path found in the Autounattend XML.")
                }
            } Catch {
                # Failure
                $this.Messages.Add("Unable to create OEM directory for media assets.")
                $Return = $false
            }
        } Else {
            # Answer file names no media files; log it
            $this.Messages.Add("No media files specified.")
        }
        # Return
        return $Return
    }
    # METHODS: AddDrivers method
    Hidden [Boolean] AddDrivers() {
        # Control variable
        [Boolean] $Return = $true
        # Iterate over the drivers folders in the job configuration
        ForEach ($Driver in [OWICJson]::List($this.Json.Drivers)) {
            # Try to add the drivers in this folder and its subfolders
            Try {
                Add-WindowsDriver -Path $this.mountDir -Driver $Driver -Recurse -ErrorAction Stop
                # Success
            } Catch {
                # Failure
                $this.Messages.Add(("Failed to add " + $Driver + " to image."))
                $Return = $false
            }
        }
        # Return
        return $Return
    }
    # METHODS: RemoveAppxPackages method
    Hidden [Boolean] RemoveAppxPackages() {
        # Control variable
        [Boolean] $Return = $true
        # Local variables
        [String[]] $removePackages = [OWICJson]::List($this.Json.removeAppxProvisionedPackages)
        [Object[]] $imagePackages  = @()
        # Determine if any packages are listed for removal
        If ($removePackages.Count -gt 0) {
            # Packages are listed; try to list the provisioned packages in the image
            Try {
                $imagePackages = @(Get-AppxProvisionedPackage -Path $this.mountDir -ErrorAction Stop)
                # Success
            } Catch {
                # Failure
                $this.Messages.Add("Unable to list the AppxPackages in the image.")
                # Return
                return $false
            }
            # Iterate over the packages in the image
            ForEach ($AppxPackage in $imagePackages) {
                # Determine if this package is listed for removal
                If ($removePackages -Contains $AppxPackage.DisplayName) {
                    # Package is listed for removal; try to remove it
                    Try {
                        Remove-AppXProvisionedPackage -Path $this.mountDir -PackageName $AppxPackage.PackageName -ErrorAction Stop
                        # Success
                    } Catch {
                        # Failure; log it without failing the job
                        $this.Messages.Add(("Unable to remove the " + $AppxPackage.DisplayName + " package from the image."))
                    }
                }
            }
        } Else {
            # No packages are listed; log it
            $this.Messages.Add("No AppxPackages to remove.")
        }
        # Return
        return $Return
    }
    # METHODS: DismountWIM method
    Hidden [Boolean] DismountWIM() {
        # Control variable
        [Boolean] $Return = $true
        # Try to dismount the image, saving the changes
        Try {
            Dismount-WindowsImage -Path $this.mountDir -Save -ErrorAction Stop
            # Success
        } Catch {
            # Failure
            $this.Messages.Add("Failed to dismount the WIM.")
            $Return = $false
        }
        # Return
        return $Return
    }
    # METHODS: CopyAnswerFile method
    Hidden [Boolean] CopyAnswerFile() {
        # Control variable
        [Boolean] $Return = $true
        # Try to copy the answer file to the DVD folder as Autounattend.xml
        Try {
            Copy-Item -LiteralPath $this.Json.Files.answerPath -Destination ($this.dvdDir + "\Autounattend.xml") -ErrorAction Stop
            # Success
        } Catch {
            # Failure
            $this.Messages.Add("Failed to copy Answer file.")
            $Return = $false
        }
        # Return
        return $Return
    }
    # METHODS: OscdimgArguments method; returns the oscdimg.exe arguments (TempDir and sourceISOPath cannot contain spaces, which validation enforces, but the target file name can, from editions such as "Pro N")
    [String] OscdimgArguments() {
        # Local variables; oscdimg does not allow spaces in the volume label, so they become underscores
        [String] $volumeLabel = ([System.IO.Path]::GetFileNameWithoutExtension($this.targetISOPath) -Replace(" ","_"))
        [String] $targetArg   = $this.targetISOPath
        # Determine if the target path contains a space
        If ($targetArg.Contains(" ") -eq $true) {
            # Path contains a space; quote it so that oscdimg reads it as one argument (it never ends with a backslash, so the closing quote is not escaped)
            $targetArg = ('"' + $targetArg + '"')
        }
        # Return
        return ('-u2 -udfver102 -t -l' + $volumeLabel + ' -b' + (Join-Path -Path $this.dvdDir -ChildPath "efi\microsoft\boot\efisys.bin") + ' ' + ($this.dvdDir + "\") + ' ' + $targetArg)
    }
    # METHODS: WriteISO method
    Hidden [Boolean] WriteISO() {
        # Control variable
        [Boolean] $Return = $true
        # Local variables
        [Object] $Process = $null
        # Try to write the ISO
        Try {
            $Process = Start-Process -NoNewWindow -PassThru -FilePath $this.Json.OscdimgPath -ArgumentList $this.OscdimgArguments() -ErrorAction Stop
            # Read the process handle while it runs, or Windows PowerShell 5.1 reports a null ExitCode; then wait for it to finish
            $null = $Process.Handle
            $Process.WaitForExit()
            # Determine if oscdimg.exe did not exit with 0; Start-Process does not fail on a non-zero exit code
            If ($null -eq $Process -Or $Process.ExitCode -ne 0) {
                # oscdimg.exe failed; throw to the Catch block
                throw "oscdimg.exe did not exit with 0."
            }
            # Success
        } Catch {
            # Failure
            $this.Messages.Add("Failed to write ISO.")
            $Return = $false
        }
        # Return
        return $Return
    }
    # METHODS: Cleanup method
    Hidden [Void] Cleanup() {
        # Control variable; the temporary directory is removed only when no image is left mounted in it
        [Boolean] $wimMounted = $false
        # Determine if mountDir is set
        If ([String]::IsNullOrEmpty($this.mountDir) -eq $false) {
            # mountDir is set; try to determine if an image is mounted there (compare the mounted images' paths, not the objects)
            Try {
                $wimMounted = (@(Get-WindowsImage -Mounted -ErrorAction Stop | Where-Object {([String]$_.Path).TrimEnd("\") -eq $this.mountDir.TrimEnd("\")}).Count -gt 0)
                # Success
            } Catch {
                # Failure; assume the image is still mounted, so that the temporary directory is kept
                $this.Messages.Add("Unable to list mounted images.")
                $wimMounted = $true
            }
        }
        # Determine if an image is mounted at mountDir
        If ($wimMounted -eq $true) {
            # Image is mounted; try to dismount it, discarding the changes
            Try {
                Dismount-WindowsImage -Path $this.mountDir -Discard -ErrorAction Stop
                # Success; the image is no longer mounted
                $wimMounted = $false
            } Catch {
                    # Failure
                $this.Messages.Add("Unable to unmount image.")
            }
        }
        # Try to dismount the source ISO if it is still attached
        Try {
            # Determine if the source ISO is still attached
            If (@(Get-DiskImage -ImagePath $this.Json.Files.sourceISOPath -ErrorAction Stop | Where-Object {$_.Attached -eq $true}).Count -gt 0) {
                # ISO is still attached; dismount it
                Dismount-DiskImage -ImagePath $this.Json.Files.sourceISOPath -ErrorAction Stop
            }
            # Success
        } Catch {
            # Failure
            $this.Messages.Add("Unable to unmount ISO.")
        }
        # Determine if the operator did not request NoCleanup and the job temporary directory exists
        If ([Boolean]$this.Json.noCleanup -eq $false -And [String]::IsNullOrEmpty($this.jobTempDir) -eq $false -And (Test-Path -LiteralPath $this.jobTempDir) -eq $true) {
            # NoCleanup is not requested and the directory exists; determine if an image is still mounted in it
            If ($wimMounted -eq $true) {
                # Image is still mounted; log it, since deleting the folder would delete files inside the live mount
                $this.Messages.Add(("An image is still mounted in " + $this.mountDir + ", so the job temporary directory " + $this.jobTempDir + " was not removed. Run Dismount-WindowsImage -Path " + $this.mountDir + " -Discard, then delete the directory manually."))
            } Else {
                # No image is mounted; try to remove jobTempDir
                Try {
                    Remove-Item -LiteralPath $this.jobTempDir -Recurse -Force -ErrorAction Stop
                    # Success
                } Catch {
                        # Failure
                    $this.Messages.Add(("Unable to remove job temporary directory " + $this.jobTempDir + ". Please delete manually."))
                }
            }
        }
    }
}

# MAIN
# Try to run the jobs; an exception that escapes the classes would otherwise end the script with exit code 0
Try {
    $OWICMain = [OWICMain]::new($Configuration,$NoCleanup,$PSCmdlet)
    # Success
} Catch {
    # Failure; set exit code 1 and rethrow the error
    $global:LASTEXITCODE = 1
    $PSCmdlet.ThrowTerminatingError($_)
}
# Exit with 0 when the configuration validates and no job failed, otherwise 1
exit $OWICMain.ExitCode()
