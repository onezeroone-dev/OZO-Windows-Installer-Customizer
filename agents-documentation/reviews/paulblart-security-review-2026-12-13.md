# Security review: OZO Windows Installer Customizer 0.2.0 (uncommitted, branch development)

Reviewer: PaulBlart (security). Date: 2026-12-13. Read-only review; no code changed.

## Scope

- Read in full: `ozo-windows-installer-customizer.ps1`, `SECURITY.md`, `Tests/Support/OWICTestSupport.ps1`, `Tests/Invoke-UnitTests.ps1`, `example-configuration.json`, the README diff.
- Sampled: `GUIDE.md` (folder layout, configuration, usage), `README.md`, `Tests/Unit/Script.Tests.ps1`, `Tests/Unit/Configuration.Tests.ps1`, `agents-documentation/DECISIONS.md` headings.
- Not checked: the answer files' contents line by line; OZOLogger module internals; the PowerShellGet default `-Scope` from its documentation (stated from memory below).

## Threat model (short)

Assets: the imaging workstation (the script runs as Administrator) and every computer later installed from the built ISO. Attackers worth considering: a standard (non-admin) local or domain user on the imaging workstation; a tampered driver or ISO source. The configuration and its input files are the trust boundary: whoever can write them controls what an Administrator process runs and what goes into every deployed image.

## Findings

### H1 (high): the documented folder layout is writable by every authenticated user

- Where: `GUIDE.md:39` (folder creation command), `GUIDE.md:29` and `GUIDE.md:98` (configuration kept in `C:\Imaging\Configuration`), `example-configuration.json:3-4`; consumed at `ozo-windows-installer-customizer.ps1:169`, `:813`, `:721`, `:790`, `:577`.
- Weakness: CWE-732 (incorrect permission assignment for critical resource), leading to CWE-427/CWE-829 style execution of attacker-controlled content.
- Evidence: the default ACL of `C:\` on this workstation includes `NT AUTHORITY\Authenticated Users:(OI)(CI)(IO)(M)` (checked with `icacls C:\`). Folders an Administrator creates directly under `C:\`, as the GUIDE command does, inherit Modify for every authenticated user.
- Attack path: a standard user on the imaging workstation edits `C:\Imaging\Configuration\ozo-windows-installer-customizer.json` and points `OscdimgPath` at their own executable, which the next Administrator run starts elevated (local privilege escalation). Or, without touching the configuration, they add a `FirstLogonCommands` entry to the answer file, swap the source ISO, add a signed but malicious driver package, or replace files under `C:\Imaging\Temp\<guid>\DVD` during a build: every computer installed from the ISO then runs their code.
- Why high: SECURITY.md (line 17) correctly makes "folders writable only by administrators" the condition of trust, but the project's own setup instructions produce the opposite. Likelihood depends on the workstation being shared; on a single-user admin box the risk is low, on a shared imaging server or domain-joined workstation it's realistic. Impact is admin on the workstation plus code on every deployed machine.
- Fix direction (no ongoing operator friction):
  1. GUIDE: after creating `C:\Imaging`, remove inheritance and grant only Administrators and SYSTEM, e.g. `icacls C:\Imaging /inheritance:r /grant:r "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-18:(OI)(CI)F"`, and add `Configuration` to the folder list (it's missing from the command). One-time step.
  2. Script (optional, cheap): when creating `jobTempDir` (`:526`), set a protected ACL (Administrators and SYSTEM only), which closes the build-time tampering window whatever `TempDir`'s ACL is.
  3. Script (optional): warn (not fail) if the configuration file, `OscdimgPath`, answer file or driver folders grant write to non-admin principals. A warning keeps existing setups working (backwards compatibility).
- Owner: Pshelly (script), Commela (GUIDE wording). Test: a unit test that the created job folder's ACL has no non-admin write entries; it fails on the current code.

### L1 (low): `oscdimg.exe` is run from a configured path without a signature check

- Where: `ozo-windows-installer-customizer.ps1:219`, `:813`.
- CWE-494 adjacent. Covered by SECURITY.md's accepted risk once H1 is fixed. Optional hardening: `Get-AuthenticodeSignature` must be `Valid` with a Microsoft signer, else fail the environment check. The real ADK binary passes, so no friction. Owner: Pshelly. Fine to skip.

### Info

- I1, recursive delete (`:868-879`): sound. Target is a fresh `<tempDir>\<GUID>-ozo-windows-installer-customizer` created by the script (`:305`, `:526` without `-Force`, so it can't adopt an existing folder), deleted with `-LiteralPath`, and skipped while a WIM is mounted or when mount state can't be read (fail-safe). I tested junction handling locally in a throwaway `%TEMP%` folder: `Remove-Item -Recurse -Force` removed a junction without deleting its target in both Windows PowerShell 5.1 and PowerShell 7 on this machine. No finding.
- I2, driver injection (`:721`): `Add-WindowsDriver` without `-ForceUnsigned` rejects unsigned drivers on x64 images; signed-but-malicious drivers remain the operator's trust decision, correctly in SECURITY.md line 18. Keep `-ForceUnsigned` out.
- I3, answer file XML (`:373`): `[Xml]` on .NET Framework 4.5.2+ and .NET has no external resolver by default, so no XXE (from memory, unverified for this exact runtime). Trusted input anyway.
- I4, `oscdimg` arguments (`:803`): `Start-Process` uses no shell, so no command injection; configured values can only add oscdimg switches, and the configuration is trusted.
- I5, EXIF in `pexels-photo-13884938.jpeg` (tracked since v0.1.0, `9c51af8`): no location. The GPS block holds only tag 0x0006 (altitude) = 0; no latitude or longitude, in EXIF or XMP. Other metadata: GIMP 2.10.32, date 2023-03-31, XMP `dc:creator`/`dc:description` (the Pexels photographer, already credited in `README.md:61`). No action needed; stripping metadata is optional.
- I6, SECURITY.md accepted risks: accurate and well scoped (configuration trust, drivers, plaintext answer file, event log). The last paragraph rightly invites reports of deletion outside the job folder and `-WhatIf` side effects. Gap: it doesn't say that the built ISO contents pass through `TempDir`, which is the H1 tampering window; covered if H1 fix 2 lands.
- I7, test harness: safe. Runner refuses elevated sessions (`Tests/Invoke-UnitTests.ps1`), every DISM/disk/process command has a fail-closed mock, file cmdlets that change things are confined to TestDrive (`OWICTestSupport.ps1:35-41`, `:98-117`), and the sandbox child process shadows external commands with canaries. Residual: calling `Invoke-Pester` directly skips the elevation check, but the TestDrive guards still apply. No finding.
- I8, cross-repo pattern (`-Scope AllUsers` in an Administrator session): doesn't apply. `README.md:24` and `:15-16` use `Install-Script`/`Install-Module` with no `-Scope`. From memory, unverified: PowerShellGet 2.x defaults to CurrentUser, so the script lands in the admin's own profile, which other standard users can't write. If Documents is redirected to OneDrive, the elevated script and its default configuration (`:42`, `$PSScriptRoot`) sync from the cloud; possible but unlikely, no action.

## Outside scope (for Pshelly)

- `:424` builds `targetISOPath` from `Edition`, and many allowed editions contain spaces ("Pro N", ...). `:803` then splits the oscdimg arguments on that space. Validation checks spaces only in `sourceISOPath` and `TempDir`. That's a functional bug, not a security one.

## For Commela

- `GUIDE.md:39`: add the ACL step from H1 and the missing `Configuration` folder.

## For Lawra

- SECURITY.md wording is fine from a security view. Please confirm the "no warranty, no guaranteed response time" line and whether the EU Cyber Resilience Act applies to a free, non-monetised Gallery script.
