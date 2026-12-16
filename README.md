# OZO Windows Installer Customizer
Builds customized Windows installer ISOs from a JSON configuration file.

## Description
The `ozo-windows-installer-customizer` script builds customized Windows installer ISOs from the jobs in a JSON configuration file. For each enabled job, it exports one edition from the source ISO's `install.wim`, adds drivers, removes provisioned AppX packages, copies OEM logo, icon and wallpaper files, adds an `Autounattend.xml` answer file, and writes a new ISO with `oscdimg.exe`. It's for administrators who build their own Windows installation media, for example one ISO per hardware model.

For setting up the imaging folders, preparing answer files and writing the configuration file, see [the OZO Windows Installer Customizer usage guide](GUIDE.md).

## Prerequisites
- Windows, with Windows PowerShell 5.1 or PowerShell 7, run as Administrator.
- The [Windows Assessment and Deployment Kit](https://learn.microsoft.com/windows-hardware/get-started/adk-install) (ADK), installed with the _Deployment Tools_ feature. It provides Windows System Image Manager, the DISM PowerShell module and `oscdimg.exe`.
- The `Dism` module, from the ADK.
- From the PowerShell Gallery, the [OZO](https://github.com/onezeroone-dev/OZO-PowerShell-Module) module (version 1.10.0 or later), the [OZOFiles](https://github.com/onezeroone-dev/OZOFiles-PowerShell-Module) module (version 1.3.0 or later) and the [OZOLogger](https://github.com/onezeroone-dev/OZOLogger-PowerShell-Module) module. The script declares all of these modules with `#Requires`, so it won't start without them.

To install the modules from the PowerShell Gallery, run this in an Administrator PowerShell session:

```powershell
Install-Module -Name OZO, OZOFiles, OZOLogger
```

Optionally, the [OZO Windows Event Log Provider Setup](https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/blob/main/README.md) script registers the _One Zero One_ event log provider that OZOLogger writes to. To set it up, run these in an Administrator PowerShell session:

```powershell
Install-Script -Name ozo-windows-event-log-provider-setup
ozo-windows-event-log-provider-setup.ps1
```

## Installation
This script is published to the [PowerShell Gallery](https://learn.microsoft.com/powershell/gallery/overview). To install it, run this in an Administrator PowerShell session:

```powershell
Install-Script -Name ozo-windows-installer-customizer
```

## Syntax
```powershell
ozo-windows-installer-customizer
    [-Configuration <String>]
    [-NoCleanup]
    [-WhatIf]
    [-Confirm]
    [<CommonParameters>]
```

## Parameters
|Parameter|Description|Required|
|---------|-----------|--------|
|`Configuration`|Specifies the path to the JSON configuration file. The default is `ozo-windows-installer-customizer.json` in the folder that holds this script. The [usage guide](GUIDE.md#configure-jobs) describes the file.|No|
|`NoCleanup`|Keeps each job's temporary folder instead of deleting it, for testing and debugging.|No|
|`WhatIf`|Shows which ISOs the script would build, after validating the configuration and the jobs, without building them.|No|
|`Confirm`|Prompts you for confirmation before building each ISO.|No|

## Examples
### Example 1: Build the enabled jobs
```powershell
ozo-windows-installer-customizer -Configuration "C:\Imaging\Configuration\ozo-windows-installer-customizer.json"
```

This command builds an ISO for each enabled job in the configuration file, next to the job's source ISO.

### Example 2: Check the configuration without building anything
```powershell
ozo-windows-installer-customizer -Configuration "C:\Imaging\Configuration\ozo-windows-installer-customizer.json" -WhatIf
```

This command validates the configuration and the jobs, and shows which ISOs would be built, without building them.

## Outputs
The script writes its progress to the console and the Windows Event Log, and doesn't write objects to the pipeline. It sets these exit codes:

|Code|Meaning|
|----|-------|
|`0`|Success: the configuration validates and no enabled job failed. Jobs skipped with `-WhatIf` or at the `-Confirm` prompt don't count as failed.|
|`1`|Failure: the configuration or the environment doesn't validate, or a job failed. A job whose target ISO already exists is skipped and counts as failed. Version 0.1.0 always exited with `0`.|

## Notes
- Run the script in an Administrator PowerShell session. It declares `#Requires -RunAsAdministrator`, so it won't start in a session that isn't elevated.
- The script trusts its configuration file and the files and folders it names: they decide what runs as Administrator and what goes into every computer installed from the ISO. Allow only Administrators and SYSTEM to change them; the [usage guide](GUIDE.md#create-an-imaging-directory-structure) shows how. The script logs a warning when the configuration file, the `TempDir` folder, `oscdimg.exe`, an answer file or a drivers folder can be changed by any account other than Administrators, SYSTEM and the account running the script (including another account that owns it), and when `oscdimg.exe` doesn't have a valid Authenticode signature from Microsoft Corporation.
- Each job's temporary folder allows only Administrators and SYSTEM, and is owned by Administrators. If the script can't set those permissions, the job fails before anything is mounted.
- Messages go to the _One Zero One_ event log provider when [OZO Windows Event Log Provider Setup](https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/blob/main/README.md) has been run, and otherwise to the _Microsoft-Windows-PowerShell_ provider, under event ID 4100.

## Running the tests
The unit tests are in the `Tests` folder and use [Pester](https://pester.dev) 5.5 or later. Every command that mounts, changes or builds an image is faked, so the tests need no ADK, no Windows ISO and no Administrator rights, and they refuse to run in an elevated session. From the repository root, in a session that isn't elevated, run them in both Windows PowerShell 5.1 and PowerShell 7:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1
pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1
```

To check the code with [PSScriptAnalyzer](https://learn.microsoft.com/powershell/utility-modules/psscriptanalyzer/overview), run:

```powershell
Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1
```

## Changelog
See [the OZO Windows Installer Customizer change log](CHANGELOG.md). To report a security problem, see [the security policy](SECURITY.md).

## License
Copyright (C) 2025-2026 Andy Lievertz.

This script is free software, released under the [GNU General Public License, version 2 only (GPL-2.0-only)](LICENSE). It comes with no warranty, to the extent permitted by law; see sections 11 and 12 of the licence.

The ISOs the script builds contain Microsoft's software, which stays under Microsoft's licence terms; see [Redistributing customized images](GUIDE.md#redistributing-customized-images) in the usage guide.

## Trademarks
Microsoft, PowerShell and Windows are trademarks of the Microsoft group of companies. Claude and Claude Code are trademarks of Anthropic. This project isn't affiliated with, sponsored by or endorsed by any of these organisations; their names are used only to identify the software that the script works with or was built with.

## Acknowledgements
Special thanks to my employer, [Sonic Healthcare USA](https://sonichealthcareusa.com), who supports the growth of my PowerShell skillset and enables me to contribute portions of my work product to the PowerShell community.

The example wallpaper, `Example Media/OZO-wallpaper-1900x1200.png`, is derived from [an abstract wallpaper photo by Marcin Jozwiak on Pexels](https://www.pexels.com/photo/abstract-wallpaper-13884938/), used under the [Pexels License](https://www.pexels.com/license/). The original photo isn't included in this repository.

The One Zero One logo and icon use the [Atkinson Hyperlegible](https://github.com/googlefonts/atkinson-hyperlegible) font by the Braille Institute, released under the [SIL Open Font License](https://github.com/googlefonts/atkinson-hyperlegible/blob/main/OFL.txt). It can also be downloaded from [the Braille Institute's Atkinson Hyperlegible page](https://brailleinstitute.org/freefont), and Linus Boman explains why it matters in [a YouTube video about the font](https://www.youtube.com/watch?v=wjE5eHLICzc).

This project was developed with Claude (Anthropic) through Claude Code, working as a consultant alongside the agents Pshelly (PowerShell code and tests), PaulBlart (security review), Commela (comments and documentation), Contesta (test audits and independent test runs) and Lawra (licensing review). The consultant and the agents are all Claude, run through Claude Code with different instructions. The maintainer, Andy Lievertz, directed and reviewed all of this work and remains responsible for it.
