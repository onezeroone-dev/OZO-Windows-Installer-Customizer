# OZO Windows Installer Customizer: onboarding plan (variant 1)

Status: **In progress** 2026-12-21. Approved by the human 2026-12-13 (DECISIONS.md D14); sections (a) to (d) done. M5 (the real driver build) and the 0.2.0 release are paused until the ISO-repo consolidation talk (STATUS.md).

Written by Pshelly on 2026-12-04.

## Scope

`ozo-windows-installer-customizer.ps1` (752 lines, v0.1.0 testing release,
published to the PowerShell Gallery), the JSON schema and
`example-configuration.json`, the example answer files and media, README and
GUIDE. The JSON key names, `-Configuration`, `-NoCleanup` and the script name
must keep working for existing configurations.

## (a) Read and understand

Done on 2026-12-04 at onboarding depth; see [../KNOWLEDGE.md](../KNOWLEDGE.md).
To settle with the human:
1. BIOS and UEFI boot, or UEFI only (the current `oscdimg` arguments).
2. Whether v0.1.0 has been used for real builds (the driver and AppX
   findings would mean those ISOs are incomplete).
3. Supported PowerShell targets. `#Requires -Version 5.1` allows 7, but the
   DISM module under PowerShell 7 should be checked before promising it.

## (b) Initial code review (Pshelly)

**Tooling:** `Invoke-ScriptAnalyzer -Path . -Recurse` (baseline: 2
Information only); propose a `PSScriptAnalyzerSettings.psd1`. Parse check on
`pwsh` and `powershell.exe`. JSON validation of `example-configuration.json`
against the schema in GUIDE.md.

**What I'll check:** every step of the `CustomizeISO` chain returns `$false`
on real failure (external tool exit codes, non-terminating errors); cleanup
always dismounts the WIM (with `-Discard`) and the ISO, even after an
exception, ideally in `Finally`; nothing deletes a folder that still holds a
mounted image; validation catches every missing required key; class
properties actually exist (consider `Set-StrictMode -Version Latest`, which
turns an undefined-property read into an error and would have caught the two
headline bugs); `-WhatIf` via `ShouldProcess`; JSON key case handling;
paths with spaces; `Report()` output; 5.1/7 behaviour of the DISM and
Storage cmdlets.

**Preliminary observations** (from reading; confirm with mocked repros in M2):

| Severity | Location | Observation |
|---|---|---|
| Must fix | `ozo-windows-installer-customizer.ps1:629` | `$this.Drivers` doesn't exist; no drivers are ever injected, step reports success. |
| Must fix | `:652` | `$this.removeAppxProvisionedPackages` doesn't exist; no AppX packages are removed. |
| Must fix | `:719`, `:743` | Mounted-WIM check compares objects to a string, never matches; cleanup can `Remove-Item -Recurse -Force` a live mount folder. |
| Must fix | `:706` | `oscdimg` exit code unchecked; failed ISO reported as success. |
| Must fix | `:145`, `:162` | `Test-Path` in `Try` never throws (verified); missing `oscdimg.exe` undetected. |
| Should fix | `:334-336` | Missing `sourceISOPath` doesn't fail validation. |
| Should fix | `:37` | `SupportsShouldProcess` without `ShouldProcess`. |
| Should fix | `:603` | Wallpaper failure message says "logo". |
| Consider | `:706` | UEFI-only boot image (see question 1). |
| Consider | `:51` | `New-OZOLogger` in a property initialiser runs per object; hard to mock. |

**Output:** a review grouped **must fix / should fix / consider** with
`path:line`, what, why and the fix as code. No code changes until the human
picks which findings to act on; each bug fix gets a test that fails first.

## (c) Comments and documentation pass (with Commela)

After M2. Commela checks the OZO house comment style, the help block
(`.SYNOPSIS` "See description"), and the docs: GUIDE's `Jobs.Files` table
uses key names that differ from the schema and script; "Window" for
"Windows" in the README links; the `Version` row's "...`12`?" wording; and
README credits from the Contributors list. Lawra's input on image credits
(below) feeds this pass. Documentation-only changes need a parse check, not
a test run.

## (d) Automated tests (CRITICAL: none exist)

**Testability first:** the script runs on load, requires elevation and the
DISM module, and keeps its logic in class methods. Run a short spike to see
whether Pester mocks reach commands called from class methods (Hypothesis
that they may not). Then either move each step into a plain function the
classes call (preferred; same CLI and single file), or inject the external
operations so tests can replace them.

**Unit tests (run anywhere, unelevated, no ADK):** stub or mock
`Mount-DiskImage`, `Get-DiskImage`, `Get-Volume`, `Dismount-DiskImage`,
`Copy-Item`, `Move-Item`, `Export-WindowsImage`, `Mount-WindowsImage`,
`Dismount-WindowsImage`, `Get-WindowsImage`, `Add-WindowsDriver`,
`Get-AppxProvisionedPackage`, `Remove-AppxProvisionedPackage`,
`Start-Process` (oscdimg) and `New-OZOLogger`. Cases:
- JSON validation: missing file, invalid JSON, each missing required key,
  spaces in paths, not enough free space, target ISO already exists.
- Answer-file parsing: logo, icon and wallpaper names found or absent.
- Drivers: each configured folder is passed to `Add-WindowsDriver`
  (fails on the current code).
- AppX: only listed packages are removed (fails on the current code).
- Cleanup: a mounted WIM is discarded before the temp folder is deleted
  (fails on the current code); `-NoCleanup` keeps the folder.
- `oscdimg` non-zero exit marks the job failed.
- `Report()` lists successes and failures correctly.
- The example configuration parses and validates against the schema.

**Integration tests (tagged `Integration`, only when asked):** a real build
needs the ADK, a Windows ISO (several GB) and tens of GB of scratch space,
and mounts images machine-wide. Run it on the lab **client VM**
(`~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`; Windows 11 Enterprise
Evaluation, expires 2026-12-27) after checking its free disk, or on a
disposable VM, not the human's workstation. Then boot the produced ISO in a
throwaway Hyper-V VM and check drivers, removed apps and OEM branding. Not
started for this task.

**Command:** `Invoke-Pester -Path ./tests -Output Detailed`; add it to the
README and KNOWLEDGE.md. Contesta audits once the suite is meant to be
complete.

## Teammates

- **Lawra (matters here):** the tool's output is a modified Microsoft
  Windows installation image; check what the human may redistribute (Windows
  licence terms, Microsoft trademarks in file and ISO names such as
  `OZO-Windows-11-Pro-...iso`). Also the bundled assets: the 8.6 MB Pexels
  photo and whether the wallpaper PNG derives from it, and the Atkinson
  Hyperlegible font in the logo and icon.
- **Linny:** image servicing practice (DISM, driver injection, answer-file
  settings), whether UEFI-only media is acceptable for the target hardware,
  and whether exporting a single edition is the right default.
- **PaulBlart:** runs elevated; paths from the JSON drive recursive forced
  deletes and driver injection (unsigned drivers would be baked into every
  install). Worth a short review of the trust placed in the config file.

## Done when

M2 to M4 are marked done in PLAN.md with evidence, PSScriptAnalyzer is clean
at Warning and above, Lawra's redistribution answer is recorded in
DECISIONS.md, and Contesta's run is recorded.
