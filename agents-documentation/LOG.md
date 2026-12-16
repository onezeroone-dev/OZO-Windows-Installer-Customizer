# Session log

Newest first. Use 3–6 lines per session.

## 2026-12-16 (after PaulBlart's review)

- Agents: Pshelly (called by the consultant)
- PaulBlart reviewed de36547: D15's choices acceptable. M1 (create-then-Set-Acl window) accepted by the human, warn only (D16, SECURITY.md). L1 done: validation warns when `TempDir` can be changed by another account, naming the risk and the GUIDE's icacls fix (`WarnIfWritable` overload with its own advice text; other messages unchanged). Test A15 fails on de36547.
- 122 passed on 5.1 and 7; PSScriptAnalyzer 0. STATUS: ADK now on this workstation (PaulBlart verified oscdimg 2.56).

## 2026-12-16

- Agents: Pshelly (consolidation plan 1, Phase 2, called by the consultant)
- Switched to `Get-OZOAclWriter` (broad default, running account left out), `New-OZOAdminOnlyDirectorySecurity` (job folder now owned by Administrators) and `Test-OZOMicrosoftSignature` (still a warning); removed `OWICAcl`; `#Requires` OZO 1.10.0 and OZOFiles 1.3.0. D15. Folded into 0.2.0's CHANGELOG; README, GUIDE updated.
- Tests load the dev modules from sibling repos; sandbox children keep `#Requires -Modules`; new `Requires.Tests.ps1` (RQ1-RQ4, 5.1 and 7 children) and A9b-A14, S16 owner check. 121 passed on 5.1 and 7; 30 fail against the pre-switch script; operator-exclusion mutant killed by A14. PSScriptAnalyzer 0 at every severity.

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
