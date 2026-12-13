# Session log

Newest first. Use 3–6 lines per session.

## 2026-12-13 (handoff)

- Agents: consultant, Pshelly, PaulBlart, Lawra, Commela
- PaulBlart H1 HIGH (input folders writable by Authenticated Users via the guide's setup) fixed in the script and GUIDE (`icacls` step); open until the human confirms. Space-in-edition bug fixed (D12). 103 tests pass on 5.1 and 7.
- Commela: docs pass (M3); removed the unaltered Pexels JPEG on Lawra's advice (D13). The human approved the onboarding plan (D14).
- Next: Contesta audit; Pshelly small fixes; Lawra checks GUIDE redistribution and Pexels wording; M5 real build incl. "Pro N"; the human reviews D2-D13, start year, H1.
## 2026-12-13

- Agents: Pshelly (after PaulBlart's security review and Lawra's licence edits)
- H1 script part: job temp folder set to Administrators and SYSTEM only (Set-Acl, inheritance removed; the job fails if it can't); Warnings for a configuration file, oscdimg.exe, answer file or drivers folder writable by Users, Authenticated Users, Everyone or INTERACTIVE. L1: Warning when oscdimg's Authenticode status isn't Valid. Bug: editions with spaces now quote the oscdimg target and use underscores in the label. D10-D12, for the human to review.
- Suite: 103 passed on 5.1 and 7 (S16-S18, A1-A9 new; all but A3 fail against 0.1.0). PSScriptAnalyzer clean. Nothing committed.

- Agents: Pshelly (called by the consultant; the human asleep)
- M2 and M4: fixed the driver, AppX, cleanup, oscdimg exit code, missing oscdimg, missing sourceISOPath and wallpaper-message defects; added StrictMode, exit codes 0/1, per-job -WhatIf/-Confirm, PSScriptAnalyzerSettings.psd1, SECURITY.md; version 0.2.0 with a CHANGELOG row; nothing committed.
- Pester suite (Tests/Unit, Tests/Invoke-UnitTests.ps1): 86 passed on 5.1 and 7; 46 fail against 0.1.0. PSScriptAnalyzer clean.
- Decided the onboarding questions by best reasoning (DECISIONS D2-D9, for the human to review). For the human: the unused 8.5 MB Pexels JPEG at the root (only credited; the wallpaper PNG derives from it; its EXIF has a GPS IFD).

## 2026-12-04

- Agents: consultant, Pshelly
- Onboarded the project: created agents-documentation/ and the CLAUDE.md pointer; no code or project docs changed.
- Pshelly ran PSScriptAnalyzer (2 Information only) and found by reading that driver injection and AppX removal reference non-existent class properties, so both silently do nothing; cleanup never detects a mounted WIM.
- Recorded the missing test suite as critical and wrote the onboarding plan; left awaiting the human's approval.
