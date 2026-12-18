# Static tests of the script file: PSScriptInfo, comment-based help, the parameters and #Requires line that callers depend on, StrictMode and -WhatIf support.
# Nothing is run; the script is only parsed.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSReviewUnusedParameter", "ScriptPath", Justification = "Pester container data; read in BeforeAll.")]
Param (
    [Parameter(Mandatory = $false)][String] $ScriptPath = ""
)

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OWICTestSupport.ps1")
    $script:Target = $script:OWICScriptPath
    If ([String]::IsNullOrEmpty($ScriptPath) -eq $false) { $script:Target = $ScriptPath }
    $script:Ast = Get-OWICScriptAst -Path $script:Target
    $script:Text = [System.IO.File]::ReadAllText($script:Target)
}

Describe "Script file" {
    It "P1: Test-ScriptFileInfo accepts the PSScriptInfo block" {
        $Info = Test-ScriptFileInfo -LiteralPath $script:Target -ErrorAction Stop
        $Info.Guid | Should -Be ([Guid]"798c9379-3b13-41c0-a2d9-04c7957dff49")
        $Info.Version | Should -Not -BeNullOrEmpty
    }
    It "P2: the version matches the newest change log row" {
        $Info = Test-ScriptFileInfo -LiteralPath $script:Target -ErrorAction Stop
        $Row = @(Get-Content -LiteralPath (Join-Path -Path $script:OWICRepoRoot -ChildPath "CHANGELOG.md") | Where-Object { $_ -match '^\|\d{4}-[A-Z][a-z]{2}-\d{2}\|' })[0]
        $Row | Should -Not -BeNullOrEmpty
        ($Row -split '\|')[2] | Should -Be ([String]$Info.Version)
    }
    It "P3: line 1 still requires Dism, OZOLogger, version 5.1 and Administrator, and now OZO 1.10.0 and OZOFiles 1.3.0 (OZO before OZOFiles, which requires it)" {
        @(Get-Content -LiteralPath $script:Target -TotalCount 1)[0] | Should -BeExactly '#Requires -Modules Dism,@{ModuleName="OZO";ModuleVersion="1.10.0"},@{ModuleName="OZOFiles";ModuleVersion="1.3.0"},OZOLogger -Version 5.1 -RunAsAdministrator'
    }
    It "P4: the parameters callers use are unchanged: -Configuration with its default, and -NoCleanup" {
        $Parameters = @($script:Ast.ParamBlock.Parameters)
        @($Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }) | Should -Be @("Configuration", "NoCleanup")
        $Parameters[0].StaticType | Should -Be ([String])
        $Parameters[0].DefaultValue.Extent.Text | Should -BeExactly '(Join-Path -Path $PSScriptRoot -ChildPath "ozo-windows-installer-customizer.json")'
        $Parameters[1].StaticType | Should -Be ([System.Management.Automation.SwitchParameter])
    }
    It "P5: every parameter has .PARAMETER help, and its HelpMessage matches that help" {
        $Help = $script:Ast.GetHelpContent()
        $Help | Should -Not -BeNullOrEmpty
        $Parameters = @($script:Ast.ParamBlock.Parameters)
        $Parameters.Count | Should -BeGreaterThan 0
        ForEach ($Parameter in $Parameters) {
            $Name = $Parameter.Name.VariablePath.UserPath
            $Help.Parameters.Keys | Should -Contain $Name.ToUpperInvariant()
            $Text = $Help.Parameters[$Name.ToUpperInvariant()].Trim()
            $Attribute = @($Parameter.Attributes | Where-Object { $_.TypeName.Name -eq "Parameter" })[0]
            $Message = @($Attribute.NamedArguments | Where-Object { $_.ArgumentName -eq "HelpMessage" })[0].Argument.Value
            $Message | Should -BeExactly $Text -Because ("the HelpMessage of -" + $Name + " should match its .PARAMETER help")
        }
    }
    It "P6: the .PARAMETER names match the parameters' case" {
        $script:Text | Should -MatchExactly '\.PARAMETER NoCleanup\r?\n'
        $script:Text | Should -MatchExactly '\.PARAMETER Configuration\r?\n'
    }
    It "P7: the script sets StrictMode Latest at script level" {
        $Strict = @($script:Ast.EndBlock.Statements | Where-Object { $_.Extent.Text -eq "Set-StrictMode -Version Latest" })
        $Strict.Count | Should -Be 1
    }
    It "P8: SupportsShouldProcess is declared and ShouldProcess is called" {
        $Binding = @($script:Ast.ParamBlock.Attributes | Where-Object { $_.TypeName.Name -eq "CmdletBinding" })[0]
        @($Binding.NamedArguments | Where-Object { $_.ArgumentName -eq "SupportsShouldProcess" }).Count | Should -Be 1
        $Calls = $script:Ast.FindAll({ Param ($Node) $Node -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and $Node.Member.Extent.Text -eq "ShouldProcess" }, $true)
        @($Calls).Count | Should -BeGreaterThan 0
    }
    It "P9: the script ends by exiting with the exit code from OWICMain" {
        $Exits = $script:Ast.FindAll({ Param ($Node) $Node -is [System.Management.Automation.Language.ExitStatementAst] }, $false)
        @($Exits).Count | Should -BeGreaterThan 0
        $script:Text | Should -Match 'exit \$OWICMain\.ExitCode\(\)'
    }
    It "P10: lists as external only the modules that aren't on the PowerShell Gallery, so installing the script installs OZO, OZOFiles and OZOLogger (0.1.0 listed OZOLogger)" {
        # PowerShellGet leaves every module named in .EXTERNALMODULEDEPENDENCIES out of the package's dependencies, so Install-Script never installs it
        $NotOnGallery = @("ActiveDirectory", "DFSN", "DFSR", "Dism", "GroupPolicy")
        $Line = [Regex]::Match($script:Text, '(?m)^[ \t]*\.EXTERNALMODULEDEPENDENCIES[ \t]*(.*?)[ \t]*\r?$')
        $Line.Success | Should -BeTrue
        $External = @($Line.Groups[1].Value -split "," | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
        $Required = @($script:Ast.ScriptRequirements.RequiredModules | ForEach-Object { $_.Name })
        # Every external module is a required module that isn't on the PowerShell Gallery, and every required module that isn't on the Gallery is external
        @($External | Where-Object { $NotOnGallery -notcontains $_ -or $Required -notcontains $_ }) | Should -BeNullOrEmpty
        @($Required | Where-Object { $NotOnGallery -contains $_ -and $External -notcontains $_ }) | Should -BeNullOrEmpty
        # The required modules that aren't external become the package's dependencies
        @($Required | Where-Object { $External -notcontains $_ }) | Should -Be @("OZO", "OZOFiles", "OZOLogger")
    }
}
