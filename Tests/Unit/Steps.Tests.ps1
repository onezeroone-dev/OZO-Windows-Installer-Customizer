# Build step tests: OWICJob.CustomizeISO and its steps (mount, copy, export, drivers, AppX removal, OEM media, oscdimg, cleanup) with every DISM, disk image and process command mocked.
# New-Item and Remove-Item pass through only inside TestDrive; Copy-Item and Move-Item are recorded and do nothing.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Mock bodies record calls in globals (powershell-pitfalls.md).')]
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

    Function Set-OWICHappyMock {
        # Mocks for a build in which every step succeeds; the fake image is mounted at the job's Mount folder until it is dismounted
        $global:OWICMounted = [System.Collections.Generic.List[String]]::new()
        $global:OWICIsoAttached = $false
        $global:OWICExit = 0
        Mock -ModuleName $script:M -CommandName Mount-DiskImage -MockWith { $global:OWICCalls.Add([PSCustomObject]@{ Command = 'Mount-DiskImage'; Parameters = $PesterBoundParameters }); $global:OWICIsoAttached = $true }
        Mock -ModuleName $script:M -CommandName Get-DiskImage -MockWith { New-OWICFakeDiskImage -ImagePath ([String]@($PesterBoundParameters.ImagePath)[0]) -Attached $global:OWICIsoAttached }
        Mock -ModuleName $script:M -CommandName Get-Volume -MockWith { [PSCustomObject]@{ DriveLetter = [Char]"Q" } }
        Mock -ModuleName $script:M -CommandName Dismount-DiskImage -MockWith { $global:OWICCalls.Add([PSCustomObject]@{ Command = 'Dismount-DiskImage'; Parameters = $PesterBoundParameters }); $global:OWICIsoAttached = $false }
        Mock -ModuleName $script:M -CommandName Export-WindowsImage -MockWith { $global:OWICCalls.Add([PSCustomObject]@{ Command = 'Export-WindowsImage'; Parameters = $PesterBoundParameters }) }
        Mock -ModuleName $script:M -CommandName Mount-WindowsImage -MockWith { $global:OWICCalls.Add([PSCustomObject]@{ Command = 'Mount-WindowsImage'; Parameters = $PesterBoundParameters }); $global:OWICMounted.Add([String]$PesterBoundParameters.Path) }
        Mock -ModuleName $script:M -CommandName Get-WindowsImage -MockWith { @($global:OWICMounted | ForEach-Object { [PSCustomObject]@{ Path = $_; ImagePath = "install.wim"; ImageIndex = 1 } }) }
        Mock -ModuleName $script:M -CommandName Dismount-WindowsImage -MockWith {
            $global:OWICCalls.Add([PSCustomObject]@{ Command = 'Dismount-WindowsImage'; Parameters = $PesterBoundParameters })
            $Path = [String]$PesterBoundParameters.Path
            $null = $global:OWICMounted.Remove($Path)
        }
        Mock -ModuleName $script:M -CommandName Add-WindowsDriver -MockWith { $global:OWICCalls.Add([PSCustomObject]@{ Command = 'Add-WindowsDriver'; Parameters = $PesterBoundParameters }) }
        Mock -ModuleName $script:M -CommandName Get-AppxProvisionedPackage -MockWith {
            @(
                [PSCustomObject]@{ DisplayName = "Microsoft.BingNews"; PackageName = "Microsoft.BingNews_1.0_neutral" },
                [PSCustomObject]@{ DisplayName = "Microsoft.WindowsCalculator"; PackageName = "Microsoft.WindowsCalculator_1.0_neutral" },
                [PSCustomObject]@{ DisplayName = "Microsoft.ZuneMusic"; PackageName = "Microsoft.ZuneMusic_1.0_neutral" }
            )
        }
        Mock -ModuleName $script:M -CommandName Remove-AppxProvisionedPackage -MockWith { $global:OWICCalls.Add([PSCustomObject]@{ Command = 'Remove-AppxProvisionedPackage'; Parameters = $PesterBoundParameters }) }
        Mock -ModuleName $script:M -CommandName Start-Process -MockWith { $global:OWICCalls.Add([PSCustomObject]@{ Command = 'Start-Process'; Parameters = $PesterBoundParameters }); New-OWICFakeProcess -ExitCode $global:OWICExit }
        Mock -ModuleName $script:M -CommandName Set-Acl -MockWith { $global:OWICCalls.Add([PSCustomObject]@{ Command = 'Set-Acl'; Parameters = $PesterBoundParameters }) }
    }
    Function Invoke-OWICBuild {
        # Validates a job from the fixture and runs CustomizeISO; returns the job
        Param ([Object] $Json = (New-OWICJobFixture))
        $Job = New-OWICJob -ModuleName $script:M -Json $Json
        $Job.CustomizeISO()
        return $Job
    }
}

Describe "OWICJob.CustomizeISO" {
    BeforeEach {
        Set-OWICFailClosedMock -ModuleName $script:M
        Set-OWICHappyMock
    }
    It "S1: a build in which every step succeeds is a success, runs the steps in order and removes the temporary folder" {
        $Job = Invoke-OWICBuild
        $Job.Success | Should -BeTrue -Because ($Job.Messages -join "; ")
        $Order = @($global:OWICCalls | Where-Object { $_.Command -in @("Mount-DiskImage", "Export-WindowsImage", "Mount-WindowsImage", "Add-WindowsDriver", "Remove-AppxProvisionedPackage", "Dismount-WindowsImage", "Start-Process", "Dismount-DiskImage") } | ForEach-Object { $_.Command } | Select-Object -Unique)
        $Order | Should -Be @("Mount-DiskImage", "Export-WindowsImage", "Mount-WindowsImage", "Add-WindowsDriver", "Remove-AppxProvisionedPackage", "Dismount-WindowsImage", "Start-Process", "Dismount-DiskImage")
        (Get-OWICCall -Command "Dismount-WindowsImage")[0].Parameters.Save | Should -BeTrue
        Test-Path -LiteralPath $Job.jobTempDir | Should -BeFalse
    }
    It "S2: the edition is exported by name from the copied install.wim" {
        $Job = Invoke-OWICBuild
        $Export = @(Get-OWICCall -Command "Export-WindowsImage")
        $Export.Count | Should -Be 1
        $Export[0].Parameters.SourceName | Should -Be "Windows 11 Pro"
        $Export[0].Parameters.SourceImagePath | Should -Be (Join-Path -Path $Job.wimDir -ChildPath "install.wim")
        $Export[0].Parameters.DestinationImagePath | Should -Be (Join-Path -Path $Job.dvdDir -ChildPath "sources\install.wim")
    }
    It "S3: every configured drivers folder is added to the mounted image (v0.1.0 added none)" {
        $Json = New-OWICJobFixture
        $Second = Join-Path -Path (Split-Path -Path $Json.Drivers[0] -Parent) -ChildPath "Drivers2"
        $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $Second
        $Json.Drivers = @($Json.Drivers[0], $Second)
        $Job = Invoke-OWICBuild -Json $Json
        $Drivers = @(Get-OWICCall -Command "Add-WindowsDriver")
        @($Drivers | ForEach-Object { [String]$_.Parameters.Driver }) | Should -Be @($Json.Drivers)
        @($Drivers | ForEach-Object { [String]$_.Parameters.Path } | Select-Object -Unique) | Should -Be @($Job.mountDir)
        $Drivers[0].Parameters.Recurse | Should -BeTrue
    }
    It "S4: a driver that fails to add fails the job" {
        Mock -ModuleName $script:M -CommandName Add-WindowsDriver -MockWith { throw "driver failure" }
        $Job = Invoke-OWICBuild
        $Job.Success | Should -BeFalse
        ($Job.Messages -join "`n") | Should -Match "Failed to add .* to image\."
        @(Get-OWICCall -Command "Start-Process").Count | Should -Be 0
    }
    It "S5: only the listed AppX packages are removed (v0.1.0 removed none)" {
        $null = Invoke-OWICBuild
        @(Get-OWICCall -Command "Remove-AppxProvisionedPackage" | ForEach-Object { $_.Parameters.PackageName }) | Should -Be @("Microsoft.BingNews_1.0_neutral", "Microsoft.ZuneMusic_1.0_neutral")
    }
    It "S6: a package that can't be removed is reported, and the build carries on as in v0.1.0" {
        Mock -ModuleName $script:M -CommandName Remove-AppxProvisionedPackage -MockWith { throw "removal failure" }
        $Job = Invoke-OWICBuild
        $Job.Messages | Should -Contain "Unable to remove the Microsoft.BingNews package from the image."
        $Job.Success | Should -BeTrue
    }
    It "S7: when the image's packages can't be listed, the job fails and the image is still discarded" {
        Mock -ModuleName $script:M -CommandName Get-AppxProvisionedPackage -MockWith { throw "listing failure" }
        $Job = Invoke-OWICBuild
        $Job.Success | Should -BeFalse
        $Job.Messages | Should -Contain "Unable to list the AppxPackages in the image."
        (Get-OWICCall -Command "Dismount-WindowsImage")[0].Parameters.Discard | Should -BeTrue
        $global:OWICMounted.Count | Should -Be 0
    }
    It "S8: OEM media are copied into the image under the names in the answer file" {
        $Job = Invoke-OWICBuild
        $Copies = @(Get-OWICCall -Command "Copy-Item" | ForEach-Object { [String]$_.Parameters.Destination })
        $Oem = Join-Path -Path $Job.mountDir -ChildPath "Windows\System32\OEM"
        $Copies | Should -Contain (Join-Path -Path $Oem -ChildPath "OZO-logo.png")
        $Copies | Should -Contain (Join-Path -Path $Oem -ChildPath "OZO-icon.png")
        $Copies | Should -Contain (Join-Path -Path $Oem -ChildPath "OZO-wallpaper-1900x1200.png")
    }
    It "S9: a failed wallpaper copy says wallpaper, not logo" {
        Mock -ModuleName $script:M -CommandName Copy-Item -MockWith { If ([String]$PesterBoundParameters.Destination -like "*wallpaper*") { throw "copy failure" } } -ParameterFilter { [String]$PesterBoundParameters.Destination -like "*wallpaper*" }
        $Job = Invoke-OWICBuild
        $Job.Messages | Should -Contain "Failed to copy wallpaper file."
        $Job.Messages | Should -Not -Contain "Failed to copy logo file."
        $Job.Success | Should -BeFalse
    }
    It "S10: the answer file is copied to the root of the DVD folder as Autounattend.xml" {
        $Job = Invoke-OWICBuild
        @(Get-OWICCall -Command "Copy-Item" | ForEach-Object { [String]$_.Parameters.Destination }) | Should -Contain ($Job.dvdDir + "\Autounattend.xml")
    }
    It "S11: oscdimg.exe gets the documented arguments" {
        $Job = Invoke-OWICBuild
        $Start = @(Get-OWICCall -Command "Start-Process")
        $Start.Count | Should -Be 1
        $Start[0].Parameters.FilePath | Should -Be $Job.Json.OscdimgPath
        [String]$Start[0].Parameters.ArgumentList | Should -Be ("-u2 -udfver102 -t -lOZO-Windows-11-Pro-24H2-000 -b" + $Job.dvdDir + "\efi\microsoft\boot\efisys.bin " + $Job.dvdDir + "\ " + $Job.targetISOPath)
    }
    It "S12: a non-zero exit code from oscdimg.exe fails the job (v0.1.0 reported success)" {
        $global:OWICExit = 5
        $Job = Invoke-OWICBuild
        $Job.Success | Should -BeFalse
        $Job.Messages | Should -Contain "Failed to write ISO."
    }
    It "S13: a null exit code (as Windows PowerShell 5.1 can report) fails the job" {
        $global:OWICExit = $null
        $Job = Invoke-OWICBuild
        $Job.Success | Should -BeFalse
    }
    It "S14: a failed mount stops the build, and cleanup still runs" {
        Mock -ModuleName $script:M -CommandName Mount-DiskImage -MockWith { throw "mount failure" }
        $Job = Invoke-OWICBuild
        $Job.Success | Should -BeFalse
        $Job.Messages | Should -Contain "Failed to mount source ISO"
        @(Get-OWICCall -Command "Copy-Item").Count | Should -Be 0
        Test-Path -LiteralPath $Job.jobTempDir | Should -BeFalse
    }
    It "S16: the job temporary folder allows only Administrators and SYSTEM, without inheritance, and is owned by Administrators, before anything else is created in it (PaulBlart H1)" {
        $Job = Invoke-OWICBuild
        $Job.Success | Should -BeTrue -Because ($Job.Messages -join "; ")
        $Acl = @(Get-OWICCall -Command "Set-Acl")
        $Acl.Count | Should -Be 1
        [String]$Acl[0].Parameters.LiteralPath | Should -Be $Job.jobTempDir
        $Object = $Acl[0].Parameters.AclObject
        $Object.AreAccessRulesProtected | Should -BeTrue
        # Consolidation: New-OZOAdminOnlyDirectorySecurity also makes Administrators the owner (the class it replaced set no owner)
        $Object.GetOwner([System.Security.Principal.SecurityIdentifier]).Value | Should -Be "S-1-5-32-544"
        $Rules = @($Object.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))
        @($Rules | ForEach-Object { $_.IdentityReference.Value } | Sort-Object) | Should -Be @("S-1-5-18", "S-1-5-32-544")
        ForEach ($Rule in $Rules) {
            [String]$Rule.AccessControlType | Should -Be "Allow"
            $Rule.FileSystemRights | Should -Be ([System.Security.AccessControl.FileSystemRights]::FullControl)
            $Rule.InheritanceFlags | Should -Be ([System.Security.AccessControl.InheritanceFlags]"ContainerInherit, ObjectInherit")
            $Rule.PropagationFlags | Should -Be ([System.Security.AccessControl.PropagationFlags]::None)
            $Rule.IsInherited | Should -BeFalse
        }
        # The permissions are set before the DVD, WIM and Mount subfolders are created, so they inherit them
        $Commands = @($global:OWICCalls | ForEach-Object { $_.Command })
        [Array]::IndexOf($Commands, "Set-Acl") | Should -Be 1
        $Commands[0] | Should -Be "New-Item"
    }
    It "S17: when the job folder's permissions can't be restricted, the job fails before mounting anything and the folder is removed" {
        Mock -ModuleName $script:M -CommandName Set-Acl -MockWith { throw "acl failure" }
        $Job = Invoke-OWICBuild
        $Job.Success | Should -BeFalse
        ($Job.Messages -join "`n") | Should -Match "Unable to restrict the permissions of the job temporary directory"
        @(Get-OWICCall -Command "Mount-DiskImage").Count | Should -Be 0
        Test-Path -LiteralPath $Job.jobTempDir | Should -BeFalse
    }
    It "S18: an edition with spaces (Pro N) gives oscdimg.exe a quoted target path and a label without spaces" {
        $Json = New-OWICJobFixture
        $Json.Edition = "Pro N"
        $Job = Invoke-OWICBuild -Json $Json
        $Job.targetISOPath | Should -BeLike "*\OZO-Windows-11-Pro N-24H2-000.iso"
        $Start = @(Get-OWICCall -Command "Start-Process")
        $Start.Count | Should -Be 1
        [String]$Start[0].Parameters.ArgumentList | Should -Be ("-u2 -udfver102 -t -lOZO-Windows-11-Pro_N-24H2-000 -b" + $Job.dvdDir + "\efi\microsoft\boot\efisys.bin " + $Job.dvdDir + "\ `"" + $Job.targetISOPath + "`"")
    }
    It "S15: an ISO mounted without a drive letter fails the mount step" {
        Mock -ModuleName $script:M -CommandName Get-Volume -MockWith { [PSCustomObject]@{ DriveLetter = $null } }
        $Job = Invoke-OWICBuild
        $Job.Success | Should -BeFalse
        $Job.Messages | Should -Contain "Failed to mount source ISO"
        @(Get-OWICCall -Command "Dismount-DiskImage").Count | Should -Be 1
    }
}

Describe "OWICJob.Cleanup" {
    BeforeEach {
        Set-OWICFailClosedMock -ModuleName $script:M
        Set-OWICHappyMock
    }
    It "K1: after a failure with the image mounted, the image is discarded before the temporary folder is removed (v0.1.0 never matched the mount)" {
        # The logo copy fails while the image is mounted; v0.1.0 has the same step, so this shows its cleanup bug alone
        Mock -ModuleName $script:M -CommandName Copy-Item -MockWith { throw "copy failure" } -ParameterFilter { [String]$PesterBoundParameters.Destination -like "*OZO-logo.png" }
        $Job = Invoke-OWICBuild
        $Dismount = @(Get-OWICCall -Command "Dismount-WindowsImage")
        $Dismount.Count | Should -Be 1
        $Dismount[0].Parameters.Discard | Should -BeTrue
        [String]$Dismount[0].Parameters.Path | Should -Be $Job.mountDir
        $Commands = @($global:OWICCalls | ForEach-Object { $_.Command })
        [Array]::IndexOf($Commands, "Dismount-WindowsImage") | Should -BeLessThan ([Array]::LastIndexOf($Commands, "Remove-Item"))
        Test-Path -LiteralPath $Job.jobTempDir | Should -BeFalse
    }
    It "K2: when the image can't be dismounted, the temporary folder is kept and the operator is told how to finish" {
        Mock -ModuleName $script:M -CommandName Add-WindowsDriver -MockWith { throw "driver failure" }
        Mock -ModuleName $script:M -CommandName Dismount-WindowsImage -MockWith { throw "dismount failure" }
        $Job = Invoke-OWICBuild
        $Job.Messages | Should -Contain "Unable to unmount image."
        ($Job.Messages -join "`n") | Should -Match "was not removed"
        @(Get-OWICCall -Command "Remove-Item").Count | Should -Be 0
        Test-Path -LiteralPath $Job.jobTempDir | Should -BeTrue
    }
    It "K3: when the mounted images can't be listed, the image is assumed mounted: a dismount is tried, and the folder is kept unless it succeeds" {
        Mock -ModuleName $script:M -CommandName Get-WindowsImage -MockWith { throw "listing failure" }
        Mock -ModuleName $script:M -CommandName Add-WindowsDriver -MockWith { throw "driver failure" }
        Mock -ModuleName $script:M -CommandName Dismount-WindowsImage -MockWith { throw "dismount failure" }
        $Job = Invoke-OWICBuild
        $Job.Messages | Should -Contain "Unable to list mounted images."
        $Job.Messages | Should -Contain "Unable to unmount image."
        @(Get-OWICCall -Command "Remove-Item").Count | Should -Be 0
        Test-Path -LiteralPath $Job.jobTempDir | Should -BeTrue
    }
    It "K4: -NoCleanup keeps the temporary folder" {
        $Json = New-OWICJobFixture
        $Json.noCleanup = $true
        $Job = Invoke-OWICBuild -Json $Json
        $Job.Success | Should -BeTrue
        @(Get-OWICCall -Command "Remove-Item").Count | Should -Be 0
        Test-Path -LiteralPath $Job.jobTempDir | Should -BeTrue
    }
    It "K5: an ISO that is still attached is dismounted; one that isn't is left alone" {
        $null = Invoke-OWICBuild
        @(Get-OWICCall -Command "Dismount-DiskImage").Count | Should -Be 1
        $global:OWICCalls.Clear()
        Mock -ModuleName $script:M -CommandName Mount-DiskImage -MockWith { throw "mount failure" }
        $null = Invoke-OWICBuild
        @(Get-OWICCall -Command "Dismount-DiskImage").Count | Should -Be 0
    }
    It "K6: a step's command that throws doesn't escape CustomizeISO, and the image is still discarded (v0.1.0 let Get-AppxProvisionedPackage's error escape, skipping cleanup)" {
        Mock -ModuleName $script:M -CommandName Get-AppxProvisionedPackage -MockWith { throw "listing failure" }
        { $script:Built = Invoke-OWICBuild } | Should -Not -Throw
        $script:Built.Success | Should -BeFalse
        (Get-OWICCall -Command "Dismount-WindowsImage")[0].Parameters.Discard | Should -BeTrue
    }
    It "K7: an unexpected error outside any step's Try (here a StrictMode error on a package without DisplayName) fails the job, and cleanup still runs" {
        Mock -ModuleName $script:M -CommandName Get-AppxProvisionedPackage -MockWith { [PSCustomObject]@{ PackageName = "x" } }
        { $script:Built = Invoke-OWICBuild } | Should -Not -Throw
        $script:Built.Success | Should -BeFalse
        ($script:Built.Messages -join "`n") | Should -Match "Unexpected error"
        (Get-OWICCall -Command "Dismount-WindowsImage")[0].Parameters.Discard | Should -BeTrue
        Test-Path -LiteralPath $script:Built.jobTempDir | Should -BeFalse
    }
}
