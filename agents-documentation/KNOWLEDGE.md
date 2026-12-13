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
  on 7.6.11 (Pester 6.2.0).
- **Lint:** `Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1`
  (Error and Warning), plus `-Severity Information` separately. Both report
  nothing (PSScriptAnalyzer 1.25.0). **Verified** 2026-12-13
- `Test-ScriptFileInfo -LiteralPath .\ozo-windows-installer-customizer.ps1`
  passes (version 0.2.0). **Verified** 2026-12-13
- Run: `ozo-windows-installer-customizer -Configuration <path.json> [-NoCleanup] [-WhatIf] [-Confirm]`
  as administrator. Needs the ADK Deployment Tools (`oscdimg.exe`, DISM
  module) and OZOLogger. Exits 0 when the configuration validates and no job
  failed, otherwise 1. **Verified**: tests E1-E6
- No real image build has been run with 0.2.0 (needs the ADK, a Windows ISO
  and an elevated lab machine; M5).

## Test design

- `Tests/Support/OWICTestSupport.ps1` builds a `.psm1` in TestDrive from the
  script text between the `Param` block and the `# MAIN` line (so
  `Set-StrictMode` and the classes), with a throwing `New-OZOLogger` stub,
  and imports it under a unique name. `Mock -ModuleName` then reaches the
  class methods (Verified on 5.1 and 7).
- `Set-OWICFailClosedMock` mocks every DISM, disk image and process command
  to throw and record; `New-Item`/`Remove-Item` pass through only inside
  TestDrive; `Copy-Item`/`Move-Item` record and do nothing. The runner
  refuses an elevated session.
- The real `Get-Volume` (whose parameters a mock keeps) binds pipeline input
  only from an `MSFT_DiskImage` CIM instance, so the `Get-DiskImage` fake is
  `New-CimInstance -ClientOnly`. A `PSCustomObject` fails binding and the
  mount step fails. **Verified** 2026-12-13
- `ExitCode.Tests.ps1` runs a sandbox copy (no `#Requires` line) with `-File`
  in a child process; each external command is shadowed by a function that
  prints `CANARY <name>` and throws.
- `Set-Acl` is fail-closed and recorded; `Get-Acl` and
  `Get-AuthenticodeSignature` are mocked by default to an admin-only ACL
  (`New-OWICFakeAcl`) and a `Valid` signature. The sandbox copy stubs
  `Set-Acl` as a no-op (prints `STUB Set-Acl`), but runs the real read-only
  `Get-Acl` and `Get-AuthenticodeSignature` on TestDrive files.
- Test IDs: C (configuration), J (job validation), S (build steps), K
  (cleanup), E (exit codes), P (script file), A (permission and signature
  warnings).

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
  control, OI/CI) via `Set-Acl` with a fresh `DirectorySecurity` before its
  subfolders are made (D10). `Set-Acl` with that object changes only the
  DACL, and an unelevated owner can set it on 5.1 and 7. **Verified**
  2026-12-13 in a throwaway `%TEMP%` folder (icacls showed only SYSTEM and
  Administrators).
- `WarnIfWritable` matches allow entries by SID, ignores inherit-only and
  deny entries, and checks WriteData, AppendData, ChangePermissions and
  TakeOwnership (D11). **Verified**: tests A1-A7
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
