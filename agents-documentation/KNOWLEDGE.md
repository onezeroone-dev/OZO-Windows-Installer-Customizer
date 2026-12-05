# Knowledge

Labels: **Verified** (observed or tested, with evidence) · **Inferred**
(reasoned, not tested) · **Hypothesis** (to be tested)

## Environment and commands

- **No automated test suite exists.** Planned command once it does:
  `Invoke-Pester -Path ./tests -Output Detailed` from the repo root.
  **Verified** (2026-12-04): repo file listing
- Lint: `Invoke-ScriptAnalyzer -Path . -Recurse` (no settings file).
  Baseline 2026-12-04 (PSScriptAnalyzer 1.25.0, PowerShell 7.6.10): 2
  Information `PSAvoidTrailingWhitespace` (lines 20, 343), nothing at
  Warning. The clean result does not mean the logic is sound (see Pitfalls).
  **Verified** (2026-12-04)
- Run: `ozo-windows-installer-customizer -Configuration <path.json> [-NoCleanup]`
  as administrator. Needs the ADK Deployment Tools (`oscdimg.exe`, DISM
  module) and OZOLogger. **Verified**: README, `#Requires` line 1
- Tooling on the human's workstation 2026-12-04: PowerShell 7.6.10 and 5.1,
  PSScriptAnalyzer 1.25.0, Pester 6.2.0, OZOLogger 1.1.0. ADK not checked.
  **Verified**

## Architecture and key facts

- Two classes: `OWICMain` (loads and validates the JSON and temp drive, runs
  enabled jobs, reports) and `OWICJob` (validates one job, then a chain of
  `Boolean` steps joined with `-And`: create temp dirs, mount ISO, copy,
  move WIM, export index, mount WIM, copy media, add drivers, remove AppX,
  dismount, copy answer file, write ISO; then `Cleanup`). **Verified**: code
- The edition is exported by name: `"<OSName> <Version> <Edition>"`, for
  example "Windows 11 Pro". **Verified**: line 517
- The OEM file names come from the answer file
  (`specialize` / `oobeSystem` passes, `Microsoft-Windows-Shell-Setup`), and
  the media files are copied to `Windows\System32\OEM` in the image under
  those names. **Verified**: lines 300-316, 545-623
- Output ISO: `<source ISO folder>\OZO-<OSName>-<Version>-<Edition>-<Feature>-<Build>.iso`;
  the job is skipped if it already exists. **Verified**: lines 347-353
- The temp drive must have at least 4 times the source ISO size free, be a
  fixed drive, and the temp and ISO paths must not contain spaces
  (`oscdimg` limitation). **Verified**: code and GUIDE
- Example answer files contain no passwords, product keys or autologon
  settings. **Verified** (2026-12-04): text search of both XML files
- The repo root holds an 8.6 MB Pexels photo (`pexels-photo-13884938.jpeg`)
  credited in the README under the Pexels License. **Verified**: file listing, README

## Pitfalls and fixes

- `AddDrivers` iterates `$this.Drivers` (line 629), which is not a property
  of `OWICJob`; the configured list is `$this.Json.Drivers`. So **no drivers
  are ever added** and the step returns success. **Verified** (2026-12-04)
  that reading an undefined property inside a class method returns `$null`
  without error on PS 7.6.10 and 5.1; consequence **Inferred**
- `RemoveAppxPackages` checks `$this.removeAppxProvisionedPackages`
  (line 652), also not a property (should be
  `$this.Json.removeAppxProvisionedPackages`), so **no AppX packages are
  removed**. Same evidence as above
- `Cleanup` tests `(Get-WindowsImage -Mounted) -Contains $this.mountDir`
  (line 719), comparing mounted-image objects with a string, so it never
  matches; after a failed job the WIM stays mounted and the next step
  `Remove-Item -Recurse -Force` (line 743) runs against a live mount folder.
  **Inferred**; compare with the objects' `Path` property instead
- `Test-Path` inside `Try` (lines 145, 162) returns `$false` rather than
  throwing, so a missing `oscdimg.exe` is never detected. **Verified**
  (2026-12-04): `Test-Path -ErrorAction Stop` on a missing path returned
  False without throwing
- `WriteISO` runs `oscdimg` with `Start-Process` and no exit-code check
  (line 706), so a failed ISO write is reported as success. **Inferred**
- A missing `sourceISOPath` adds a message but doesn't fail validation
  (lines 334-336). **Inferred**
- `SupportsShouldProcess` is declared but never used. **Verified**: code
- The wallpaper copy failure message says "logo" (line 603). **Verified**
- GUIDE's `Jobs.Files` table names keys `sourceIsoPath`, `logoFile`,
  `iconFile`, `wallpaperFile`; the schema, example JSON and script use
  `sourceISOPath`, `logoPath`, `iconPath`, `wallpaperPath`. **Verified**
- The `oscdimg` arguments use only `-b...efisys.bin`, so the ISO is likely
  UEFI-boot only. **Inferred**

## Developed expertise

- The `-And` chain in `CustomizeISO` short-circuits, so the first failing
  step stops the rest, and only `Cleanup` runs after. Making every step
  honest about failure matters more than usual here. **Inferred**: PowerShell
  `-And` short-circuits
