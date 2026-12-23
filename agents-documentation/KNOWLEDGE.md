# Knowledge

Labels: **Verified** (observed or tested, with evidence) · **Inferred**
(reasoned, not tested) · **Hypothesis** (to be tested)

General PowerShell and Pester pitfalls live in
`~/Git/Orchestrator/claude/knowledge/powershell-pitfalls.md`; this file keeps
only what's specific to this project.

## Environment and commands

- **Unit tests** (from the repo root, unelevated; Pester 5.5+):
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1`
  and `pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1`. From an agent's
  Bash tool, start 5.1 with `env -u PSModulePath powershell.exe ...`.
  `-ScriptPath <copy>` runs the same tests against another copy of the
  script (for example v0.1.0, saved with `git show 6df20c1:ozo-windows-installer-customizer.ps1`) to show which
  bugs they catch. **Verified** 2026-12-13: 103 passed, 0 failed on 5.1 and
  on 7.6.11 (Pester 6.2.0). **Verified** 2026-12-16 after the consolidation
  switch: 121 passed, 0 failed on 5.1 and on 7 (Pester 6.2.0); against the
  pre-switch script 30 fail (every new-behaviour test).
- **The tests need the development OZO (1.10.0+) and OZOFiles (1.3.0+)
  modules** cloned beside this repo (`..\OZO-PowerShell-Module`,
  `..\OZOFiles-PowerShell-Module`, development branches);
  `OWICTestSupport.ps1` imports them (OZO first) and throws if they're
  missing, older, or another copy is already loaded. Never a Gallery copy.
- **Lint:** `Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1`
  (Error and Warning), plus `-Severity Information` separately. Both report
  nothing (PSScriptAnalyzer 1.25.0). **Verified** 2026-12-13
- `Test-ScriptFileInfo -LiteralPath .\ozo-windows-installer-customizer.ps1`
  passes (version 0.2.0). **Verified** 2026-12-13
- Run: `ozo-windows-installer-customizer -Configuration <path.json> [-NoCleanup] [-WhatIf] [-Confirm]`
  as administrator. Needs the ADK Deployment Tools (`oscdimg.exe`, DISM
  module) and OZOLogger. Exits 0 when the configuration validates and no job
  failed, otherwise 1. **Verified**: tests E1-E6
- The ADK is installed on this workstation (2026-12-16): its `oscdimg.exe` 2.56 is signed Valid by Microsoft Corporation and passes `Test-OZOMicrosoftSignature`. **Verified** by PaulBlart 2026-12-16.
- No real image build has been run with 0.2.0 (needs the ADK, a Windows ISO
  and an elevated lab machine; M5).

## Test design

- `Tests/Support/OWICTestSupport.ps1` builds a `.psm1` in TestDrive from the
  script text between the `Param` block and the `# MAIN` line (so
  `Set-StrictMode` and the classes), with a throwing `New-OZOLogger` stub,
  and imports it under a unique name. `Mock -ModuleName` then reaches the
  class methods (Verified on 5.1 and 7). The shared functions the classes
  call (`Get-OZOAclWriter`, `New-OZOAdminOnlyDirectorySecurity`,
  `Test-OZOMicrosoftSignature`) resolve to the dev modules imported into the
  session, so they can be mocked in the test module's scope too.
- `Set-OWICFailClosedMock` mocks every DISM, disk image and process command
  to throw and record; `New-Item`/`Remove-Item` pass through only inside
  TestDrive; `Copy-Item`/`Move-Item` record and do nothing. The runner
  refuses an elevated session.
- The real `Get-Volume` (whose parameters a mock keeps) binds pipeline input
  only from an `MSFT_DiskImage` CIM instance, so the `Get-DiskImage` fake is
  `New-CimInstance -ClientOnly`. A `PSCustomObject` fails binding and the
  mount step fails. **Verified** 2026-12-13
- `ExitCode.Tests.ps1` and `Requires.Tests.ps1` run a sandbox copy with
  `-File` in a child process; line 1 keeps `#Requires -Modules` and loses
  only `-RunAsAdministrator`, and the child's `PSModulePath` is a fake
  OZOLogger, the dev OZO and OZOFiles (or fakes just below the minimums) and
  System32's module folder (Dism). Each external command is shadowed by a
  function that prints `CANARY <name>` and throws; the copy prints
  `STUB MODULE <name> <version> <base>` for the loaded OZO modules.
  `Requires.Tests.ps1` (RQ1-RQ4) runs a 5.1 and a 7 child whatever edition
  runs the suite. **Verified** 2026-12-16: with Dism, OZO 1.10.0, OZOFiles
  1.3.0 and a fake OZOLogger loaded by `#Requires`, `exit 1` stays 1 under
  `-File` on 5.1 and 7.
  RQ1 reads the expected OZO and OZOFiles versions from the development
  manifests and the minimums from the script's own `#Requires`, so it needs
  no edit when either module is released; only a change to the script's
  `#Requires` changes what the RQ3 refusal tests expect (Pshelly, 2026-12-22;
  the exact pins `OZO 1\.10\.0` and `OZOFiles 1\.3\.0` broke when OZO 1.11.0
  and OZOFiles 1.4.0 were released).
- `Set-Acl` is fail-closed and recorded; `Get-Acl` is mocked by default to
  an admin-only ACL (`New-OWICFakeAcl`, which can also set `-Owner` and
  `-WriterRights`) and `Get-OZOAclWriter` runs for real on it;
  `Test-OZOMicrosoftSignature` is mocked by default to Valid. Signature tests
  that need the real function re-mock it as
  `OZO\Test-OZOMicrosoftSignature @PesterBoundParameters` (module-qualified,
  so it doesn't call the mock) and mock `Get-AuthenticodeSignature
  -ModuleName OZO`. The sandbox copy stubs `Set-Acl` as a no-op (prints
  `STUB Set-Acl`), but runs the real read-only `Get-Acl`,
  `Get-OZOAclWriter` and `Test-OZOMicrosoftSignature` on TestDrive files.
- Test IDs: C (configuration), J (job validation), S (build steps), K
  (cleanup), E (exit codes), P (script file), A (permission and signature
  warnings), RQ (module prerequisites in a child process).

## Architecture and key facts

- Classes: `OWICJson` (static `Normalize` and `List` helpers), `OWICMain`
  (loads and validates the JSON and temp drive, runs enabled jobs, asks
  `ShouldProcess` per job, reports, `ExitCode()`) and `OWICJob` (validates
  one job, then a chain of `Boolean` steps joined with `-And`: create temp
  dirs, mount ISO, copy, move WIM, export index, mount WIM, copy media, add
  drivers, remove AppX, dismount, copy answer file, write ISO; `Cleanup`
  runs in `Finally`). **Verified**: code
- The edition is exported by name: `"<OSName> <Version> <Edition>"`, for
  example "Windows 11 Pro". **Verified**: test S2
- The OEM file names come from the answer file
  (`specialize` / `oobeSystem` passes, `Microsoft-Windows-Shell-Setup`), and
  the media files are copied to `Windows\System32\OEM` in the image under
  those names. **Verified**: tests J2, S8
- Output ISO: `<source ISO folder>\OZO-<OSName>-<Version>-<Edition>-<Feature>-<Build>.iso`;
  the job is skipped (and counted as failed) if it already exists.
  **Verified**: tests J1, J11
- The temp drive must have at least 4 times the source ISO size free, be a
  fixed drive, and the temp and ISO paths must not contain spaces
  (`oscdimg` limitation). **Verified**: tests C7, C8, J9, J12, J13
- Example answer files contain no passwords, product keys or autologon
  settings. **Verified** (2026-12-04): text search of both XML files
- Until D13 (2026-12-13, removed with `git rm`), the repo root held an 8.6 MB Pexels photo (`pexels-photo-13884938.jpeg`).
  Nothing in the code, tests or docs uses the file itself; the README credits
  the photo, and `Example Media/OZO-wallpaper-1900x1200.png` derives from it
  (its XMP `xmpRights:WebStatement` is the Pexels page). The JPEG's EXIF has
  a GPS IFD (seen with `file`; contents not inspected). **Verified** 2026-12-13
- Each job folder gets a protected ACL (Administrators and SYSTEM full
  control, OI/CI, owner Administrators) via `Set-Acl` with
  `New-OZOAdminOnlyDirectorySecurity` (OZOFiles) before its subfolders are
  made (D10, D15). Before D15 the object named no owner, so `Set-Acl`
  changed only the DACL and worked unelevated (**Verified** 2026-12-13).
  Now it also writes the owner, which needs an elevated session (OZOFiles
  notes, Verified there that unelevated fails atomically); the script is
  `-RunAsAdministrator`. That an elevated `Set-Acl` with this object sets
  the owner is **Inferred** (from the module's help; not run here, no
  elevation allowed in tests): check in M5.
- `WarnIfWritable` uses `Get-OZOAclWriter -AclObject (Get-Acl ...)` with the
  module's broad default and drops the account running the script (D15):
  any allow entry (inherit-only included) for an account other than
  Administrators, SYSTEM, CREATOR OWNER or OWNER RIGHTS that grants a
  write-type right (WriteData, AppendData, WriteExtendedAttributes,
  DeleteSubdirectoriesAndFiles, WriteAttributes, Delete, ChangePermissions,
  TakeOwnership, generic all or write), plus a non-admin owner; deny entries
  not subtracted. Names are Windows' account names (localised) or the SID.
  **Verified**: tests A1-A7, A11-A14. `TempDir` is checked too (D16), with its
  own advice text through the three-argument `WarnIfWritable` overload.
  **Verified**: test A15
- The oscdimg signature check is `Test-OZOMicrosoftSignature` (OZO): Valid
  status, CN Microsoft Corporation, O and issuer O Microsoft Corporation;
  the ADK's `oscdimg.exe` passes the default (OZO consolidation notes,
  Verified there 2026-12-15). Still a warning only (D15). **Verified**:
  tests A8-A10
- A target path with a space is quoted for oscdimg; spaces in the `-l` label
  become `_` (D12). Whether oscdimg accepts the quotes is a **Hypothesis**
  until M5.
- `oscdimg` arguments use only `-b...efisys.bin`, so the ISO is UEFI-boot
  only (D2). **Inferred**

## Pitfalls and fixes

Fixed in 0.2.0 (each has a test that fails on v0.1.0):

- `AddDrivers` iterated `$this.Drivers`, not a property, so no drivers were
  added. Now `$this.Json.Drivers`. Test S3.
- `RemoveAppxPackages` checked `$this.removeAppxProvisionedPackages`, so no
  packages were removed. Test S5. Its unprotected `Get-AppxProvisionedPackage`
  could also throw out of `CustomizeISO`, skipping cleanup. Tests S7, K6.
- `Cleanup` compared mounted-image objects to a string with `-Contains`, so a
  WIM left mounted after a failure was never discarded and `Remove-Item
  -Recurse -Force` ran against the live mount folder. Now compares `.Path`
  and keeps the folder if the dismount fails. Tests K1, K2, K3.
- `Test-Path` inside `Try` never throws, so a missing `oscdimg.exe` went
  unnoticed. Test C5.
- `WriteISO` ignored oscdimg's exit code. Now `-PassThru`, reads `.Handle`
  (5.1 null `ExitCode`), checks for 0. Tests S12, S13.
- A missing `sourceISOPath` didn't fail validation. Test J4.
- The script always exited 0. Tests E1, E3, E4.
- The wallpaper copy failure said "logo". Test S9.
- `SupportsShouldProcess` was declared but unused. Test W1, E5.

Still open or by design:

- With StrictMode, `.Count` on `$null` or a scalar throws (on 5.1 even on a
  single `PSCustomObject`), so every count in the script uses `@(...)`.
  **Verified** 2026-12-13 on 5.1 and 7.
- Cleanup dismounts the source ISO whenever it's attached, even if the
  operator had mounted it before the run (v0.1.0 behaviour, kept).
  **Inferred**
- The oscdimg volume label (`-l`) is the target file name; oscdimg limits
  labels to 32 characters, so long Windows Server names may fail. **Hypothesis**
- GUIDE's `Jobs.Files` table names keys `sourceIsoPath`, `logoFile`,
  `iconFile`, `wallpaperFile`; the script uses `sourceISOPath`, `logoPath`,
  `iconPath`, `wallpaperPath` (JSON property access is case-insensitive, so
  only the `*File` names are actually wrong). For Commela (M3). **Verified**

## Developed expertise

- The `-And` chain in `CustomizeISO` short-circuits, so the first failing
  step stops the rest, and only `Cleanup` runs after. **Verified**: tests
  S4, S14
