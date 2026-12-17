# OZO Windows Installer Customizer Usage Guide
## Overview
This guide explains how to prepare the folders, answer files and configuration file that `ozo-windows-installer-customizer` uses, and how to run a build. For prerequisites, installation and the script's parameters and exit codes, see [the OZO Windows Installer Customizer README](README.md).

The script reads a JSON configuration file containing one or more _jobs_. Each job is a combination of operating system, version, edition and feature update (for example, Windows 11 Pro 24H2), plus a _build_ number that you choose to tell apart builds of the same combination. For example:

* Windows 11 Pro 24H2 _with drivers for the Dell XPS 15 9530_ is build `000`.
* Windows 11 Pro 24H2 _with drivers for VMware 17 virtual machines_ is build `001`.

For each new combination (for example, Windows 11 Pro 22H2 or Windows 11 Home 24H2), you prepare a _catalog_, an _answer file_, a list of AppX packages to remove and, optionally, logo, icon and wallpaper image files. You can then reuse them for any number of builds of the same combination.

## Table of Contents
* [Overview](#overview)
* [Prerequisites](#prerequisites)
* [Configure Jobs](#configure-jobs)
* [Run the Automated Build](#run-the-automated-build)
* [Redistributing customized images](#redistributing-customized-images)

## Prerequisites
### Create an Imaging Directory Structure
This guide uses the folders below. You can use other paths, but the _ISO_ and _Temp_ folder paths can't contain spaces.

|Directory|Description|
|---------|-----------|
|`C:\Imaging\Answer Files`|Answer files.|
|`C:\Imaging\Configuration`|JSON configuration files.|
|`C:\Imaging\Drivers`|Third-party drivers.|
|`C:\Imaging\ISO`|Source and target ISOs. Because of a limitation of `oscdimg.exe`, this path can't contain spaces.|
|`C:\Imaging\Media`|Custom media (logos, icons and wallpapers).|
|`C:\Imaging\Mount`|Location for mounting WIM files while you prepare a combination.|
|`C:\Imaging\Temp`|Temporary files. This path can't contain spaces either.|
|`C:\Imaging\WIM`|WIM files and their catalog files.|

These folders hold everything the script trusts: whoever can change the configuration file, an answer file, a driver or `oscdimg.exe` controls what the script runs as Administrator and what goes into every computer installed from the ISO. A folder created directly under `C:\` lets every signed-in user change its contents, so allow only Administrators and SYSTEM into `C:\Imaging`. In an Administrator PowerShell session, run these commands to create `C:\Imaging`, remove the permissions it inherits from `C:\`, give full control to Administrators (`S-1-5-32-544`) and SYSTEM (`S-1-5-18`) only, and create the folders:

```powershell
New-Item -Force -ItemType Directory -Path "C:\Imaging"
icacls.exe "C:\Imaging" /inheritance:r /grant:r "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-18:(OI)(CI)F"
ForEach ($Item in @("Answer Files","Configuration","Drivers","ISO","Media","Mount","Temp","WIM")) { New-Item -Force -ItemType Directory -Path (Join-Path -Path "C:\Imaging" -ChildPath $Item) }
```

This is a one-time step. If `C:\Imaging` already exists, run the `icacls.exe` command on it: Windows passes the new permissions down to the folders and files already inside. If another account created `C:\Imaging`, also make Administrators its owner: `icacls.exe "C:\Imaging" /setowner "*S-1-5-32-544" /T /C`. To check, run `icacls.exe "C:\Imaging\Configuration"`; it should list only `BUILTIN\Administrators` and `NT AUTHORITY\SYSTEM`. After this step, open the folders from an Administrator session (or approve the access prompt in File Explorer).

### Obtain the Microsoft ADK, Windows 11 ISO, and Driver Packs
* Download and run the [Windows Assessment and Deployment Kit (ADK)](https://learn.microsoft.com/windows-hardware/get-started/adk-install) as _Administrator_. Select the _Deployment Tools_ feature during installation; it provides Windows System Image Manager (SIM), the DISM PowerShell module and `oscdimg.exe`.
* Download the [Windows 11 multi-edition ISO for x64 devices](https://www.microsoft.com/software-download/windows11) to `C:\Imaging\ISO\`.
* Download the third-party drivers you need, for example:
    * [Dell Command Deploy driver packs](https://www.dell.com/support/kbdoc/en-us/000124139/dell-command-deploy-driver-packs-for-enterprise-client-os-deployment)
    * [Lenovo drivers](https://support.lenovo.com/us/en/)
    * [VMware drivers](https://kb.vmware.com/s/article/2032184)
* Extract the drivers to separate folders under `C:\Imaging\Drivers\`. For example, extract the Dell XPS 15 9530 driver pack to `C:\Imaging\Drivers\Dell-XPS-15-9530` and the VMware 17 drivers to `C:\Imaging\Drivers\VMware-17`. Use drivers only from the hardware maker or another source you trust: every driver in these folders is added to the image and installed on every computer set up from the ISO.

### Create a Catalog and Answer File, and List the AppX Packages
For each new combination (for example, Windows 11 Pro 24H2), you create an _answer file_ by hand and list the provisioned _AppX packages_ in the image. You can reuse them for any number of _builds_ of the same combination.

#### Catalog and Answer File
* Double-click the Windows 11 24H2 multi-edition ISO in `C:\Imaging\ISO` to mount it. These steps assume Windows mounts it as drive `D`.
* Copy `D:\sources\install.wim` to `C:\Imaging\WIM\24H2\`.
* Right-click the `D` drive and select _Eject_.
* From _Start > Windows Kits_, open _Windows System Image Manager_ as _Administrator_.
* Select _File > Select Windows Image_, then `C:\Imaging\WIM\24H2\install.wim`.
* Choose your edition, for example _Windows 11 Pro_.
* Select _Yes_ to create a catalog.
* Select _File > New Answer File_ and save it as `C:\Imaging\Answer Files\Windows-11-Pro-24H2-000-Autounattend.xml`.
* Fill in the answer file for your needs. This guide doesn't cover answer files in detail; see the One Zero One article [Common elements for Windows answer files](https://onezeroone.dev/common-elements-for-windows-answer-files) and Microsoft's [Create or open an answer file](https://learn.microsoft.com/windows-hardware/manufacture/desktop/update-windows-settings-and-scripts-create-your-own-answer-file-sxs). The answer file is copied into the ISO unchanged, so anyone with the ISO can read it: leave out passwords and product keys you don't want to share.
* Save and close the answer file, the Windows image and Windows System Image Manager.

#### AppX Packages
* In an _Administrator_ PowerShell session, use `Get-WindowsImage` to find the _Index_ number of your edition:

    ```powershell
    Get-WindowsImage -ImagePath "C:\Imaging\WIM\24H2\install.wim"
    ```

    The output lists each edition. For example:

    ```output
    Index : 6
    Name : Windows 11 Pro
    Description : Windows 11 Pro
    Size : 16,479,089,353 bytes
    ```

* Use this _Index_ number to mount the image:

    ```powershell
    Mount-WindowsImage -Path "C:\Imaging\Mount" -ImagePath "C:\Imaging\WIM\24H2\install.wim" -Index 6
    ```

* List the provisioned AppX packages, and note the ones you want to remove. You list them in the configuration file in [Configure Jobs](#configure-jobs).

    ```powershell
    (Get-AppxProvisionedPackage -Path "C:\Imaging\Mount").DisplayName
    ```

* Dismount the image without saving:

    ```powershell
    Dismount-WindowsImage -Path "C:\Imaging\Mount" -Discard
    ```

## Configure Jobs
Save a copy of [`example-configuration.json`](example-configuration.json) as `C:\Imaging\Configuration\ozo-windows-installer-customizer.json` as a starting point. It's a JSON object with two keys, `Paths` and `Jobs`, in this form:

```json
{
    "Paths":{
        "TempDir":"",
        "OscdimgPath":""
    },
    "Jobs":[
        {
            "Enabled":true,
            "Name":"",
            "OSName":"",
            "Version":"",
            "Edition":"",
            "Feature":"",
            "Build":"",
            "Files":{
                "answerPath":"",
                "sourceISOPath":"",
                "logoPath":"",
                "iconPath":"",
                "wallpaperPath":""
            },
            "Drivers":[],
            "removeAppxProvisionedPackages":[]
        }
    ]
}
```

In JSON, backslashes must be doubled: write `C:\\Windows`, not `C:\Windows`.

### Paths
`Paths` is an object with these keys:

|Item|Example Value|Description|
|----|-------------|-----------|
|`TempDir`|`C:\\Imaging\\Temp`|The folder where jobs are processed. It must exist, be on a fixed drive with at least four times the source ISO's size free, and its path can't contain spaces.|
|`OscdimgPath`|`C:\\Program Files (x86)\\Windows Kits\\10\\Assessment and Deployment Kit\\Deployment Tools\\amd64\\Oscdimg\\oscdimg.exe`|The path to `oscdimg.exe`. Use the copy installed by the ADK.|

### Jobs
`Jobs` is a list of objects, one per job. The configuration file must contain at least one job, and can contain as many as you need.

|Item|Required|Example Value|Description|
|----|--------|-------------|-----------|
|`Enabled`|Yes|`true`|Whether the script processes this job, so that one configuration file can hold all your jobs. Allowed values are `true` and `false`, without quotes.|
|`Name`|Yes|`Microsoft Windows 11 Pro 24H2 Build 000 for the Dell XPS 15 9530`|A name you choose that identifies this job in the log.|
|`OSName`|Yes|`Windows`|The operating system name, usually `Windows` or `Windows Server`.|
|`Version`|Yes|`11`|The major version, such as `10` or `11`.|
|`Edition`|Yes|`Pro`|The edition, such as `Home`, `Education`, `Pro` or `Enterprise`. `OSName`, `Version` and `Edition`, separated by spaces, must match the image name that `Get-WindowsImage` lists (for example, `Windows 11 Pro`).*|
|`Feature`|Yes|`24H2`|The feature update.|
|`Build`|Yes|`000`|A build number you choose to tell apart builds of the same operating system, version, edition and feature update. Each build usually has its own answer file, and builds can differ by media or drivers.|
|`Files`|Yes|See [Jobs.Files](#jobsfiles)|An object with the paths to the job's files.|
|`Drivers`|No|`["C:\\Imaging\\Drivers\\VMware-17","C:\\Imaging\\Drivers\\Dell-XPS-15-9530"]`|A list of folders containing drivers to add to the image. Subfolders are included.|
|`removeAppxProvisionedPackages`|No|`["Microsoft.BingNews","Microsoft.BingWeather"]`|A list of provisioned AppX packages to remove from the image, by display name.|

\* The downloadable Windows 11 multi-edition ISO for x64 devices doesn't include the _Enterprise_ editions; they're valid if you have an Enterprise ISO from the Microsoft Volume Licensing Service Center. Windows Server editions are valid if you're customizing a server ISO.

The script names each new ISO `OZO-<OSName>-<Version>-<Edition>-<Feature>-<Build>.iso` and writes it to the same folder as the source ISO. If that file already exists, the job is skipped and counts as failed.

### Jobs.Files
`Jobs.Files` is an object with the paths to the answer file, the source ISO and, optionally, the logo, icon and wallpaper files.

|Item|Required|Example value|Description|
|----|--------|-------------|-----------|
|`answerPath`|Yes|`C:\\Imaging\\Answer Files\\Windows-11-Pro-24H2-000-Autounattend.xml`|The path to the answer file. This example is named for the operating system, version, edition, feature update and build. It's copied into the ISO as `Autounattend.xml`.|
|`sourceISOPath`|Yes|`C:\\Imaging\\ISO\\Win11_24H2_English_x64.iso`|The path to the source ISO. It can't contain spaces.|
|`logoPath`|No|`C:\\Imaging\\Media\\OZO-logo.png`|The path to the logo file. It's copied into the image under the file name given in the answer file.|
|`iconPath`|No|`C:\\Imaging\\Media\\OZO-icon.png`|The path to the icon file. It's copied into the image under the file name given in the answer file.|
|`wallpaperPath`|No|`C:\\Imaging\\Media\\OZO-wallpaper-1900x1200.png`|The path to the wallpaper file. It's copied into the image under the file name given in the answer file.|

When the answer file names a logo, icon or wallpaper, the matching path must be set and the file must exist, or the job fails.

## Run the Automated Build
For an overview of the steps the script performs, see the One Zero One article [Customizing the Windows Installer Media](https://onezeroone.dev/customizing-the-windows-installer-media). Once the configuration file is ready, open an _Administrator_ PowerShell session and check it first with `-WhatIf`, which validates the configuration and the jobs and lists the ISOs that would be built, without building them:

```powershell
ozo-windows-installer-customizer -Configuration "C:\Imaging\Configuration\ozo-windows-installer-customizer.json" -WhatIf
```

Then run the build:

```powershell
ozo-windows-installer-customizer -Configuration "C:\Imaging\Configuration\ozo-windows-installer-customizer.json"
```

While it runs, the script:

* Logs a warning, without stopping, when the configuration file, the `TempDir` folder, `oscdimg.exe`, a job's answer file or one of its drivers folders can be changed by any account other than Administrators, SYSTEM and the account running the script, or when their permissions can't be read. "Changed" means writing, deleting, changing attributes, changing permissions or taking ownership, either of the item itself or, for a folder, of the items inside it. Another account that owns the item counts too, because an owner can change the permissions. If you see one, apply the permissions in [Create an Imaging Directory Structure](#create-an-imaging-directory-structure). The check doesn't subtract deny entries, so a warning can occasionally be a false alarm.
* Logs a warning when `oscdimg.exe` doesn't have a valid Authenticode signature from Microsoft Corporation. Use the copy installed by the ADK.
* Creates a temporary folder for each job under `TempDir`, allows only Administrators and SYSTEM into it, makes Administrators its owner, and deletes it when the job ends. If the permissions can't be set, the job fails before anything is mounted. With `-NoCleanup`, the folder is kept, and only administrators can open it.

The script exits with `0` when the configuration validates and no enabled job failed, and with `1` otherwise; the [README](README.md#outputs) lists the exit codes. Messages also go to the Windows Event Log, as described in the README's [Notes](README.md#notes).

## Redistributing customized images
The ISOs this script builds contain Microsoft's Windows software, which stays under Microsoft's licence terms, not this script's licence. Using them inside your own organisation, under the licences your organisation holds for Windows, is generally fine. Giving them to anyone outside your organisation needs Microsoft's permission or licence rights that allow it, such as those of an OEM or other distribution agreement. This note is general information, not legal advice; check your own licence agreements.
