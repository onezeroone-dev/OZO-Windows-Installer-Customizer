# Security policy

## Supported versions
Only the latest release of OZO Windows Installer Customizer on the PowerShell Gallery gets security fixes. A fix comes as a new release there; to get it, run `Update-Script -Name ozo-windows-installer-customizer` in an Administrator PowerShell session.

## Reporting a vulnerability
Please report security problems privately, not in a public issue:

- **Preferred:** use GitHub's private vulnerability reporting: on this repository's **Security** tab, select **Report a vulnerability**.
- **Or by email:** alievertz@onezeroone.dev.

Say which release you used, what you found and how to reproduce it. Remove user names, computer names, product keys, passwords and anything else that identifies people or computers from the logs, configuration files, answer files and screenshots you send. This is a one-person project maintained in spare time: reports are read and answered as soon as possible, but there's no guaranteed response time, and fixes come with no warranty (see [LICENSE](LICENSE)).

## Risks accepted by design
Reports about these alone aren't treated as vulnerabilities. The [README](README.md) and the [usage guide](GUIDE.md) say more about the configuration.

- **The script runs as Administrator and trusts its JSON configuration file.** The paths in it decide which files are copied into the image, which folder is used (and deleted afterwards) for temporary files, and which `oscdimg.exe` is run. Keep the configuration file, and the folders it names, writable only by Administrators and SYSTEM, as the usage guide's [Create an Imaging Directory Structure](GUIDE.md#create-an-imaging-directory-structure) step sets up. The script warns when some of these can be changed by other accounts, and restricts each job's temporary folder, which holds the image contents during the build, to Administrators and SYSTEM.
- **Each job's temporary folder is restricted a moment after it is created.** The script creates the job folder in `TempDir` and then sets its permissions, so for that moment the folder has the permissions it inherits from `TempDir`. If other accounts can change `TempDir`, one of them could get into the job folder in that window and change what goes into the image. The script warns when `TempDir` can be changed by other accounts. Restricting `TempDir` to Administrators and SYSTEM, as the usage guide's [Create an Imaging Directory Structure](GUIDE.md#create-an-imaging-directory-structure) step does for `C:\Imaging\Temp`, closes this window to every account except Administrators and SYSTEM; when it's done, the script no longer warns about `TempDir`. Closing the window in the script itself would mean refusing a `TempDir` on a junction or a mounted-volume folder, which some working setups use.
- **Drivers are added to the image as they are found.** Every driver in the configured folders is added with `Add-WindowsDriver -Recurse`, and is then installed on every computer set up from the ISO. Use drivers only from the hardware maker or another source you trust.
- **The answer file is copied into the ISO unchanged.** Anything in it, such as product keys, passwords or autologon settings, can be read by anyone who has the ISO. The example answer files contain none.
- **Messages go to the Windows event log** through the OZOLogger module, which any local user can read. They contain job names, paths and step results, not file contents.

A way around one of these safeguards is still worth reporting: for example, a way to make the script delete or change files outside its own temporary job folder, or a change that the script makes to the system when run with `-WhatIf`.
