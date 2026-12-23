# Session log

Newest first. Use 3–6 lines per session.

## 2026-12-23 (tests: no exact module version pins)

Agents: the consultant, Pshelly (fix), Contesta (audit and official run).
- `#Requires` tests pinned OZO 1.10.0 and OZOFiles 1.3.0 and went red when OZO 1.11.0 and OZOFiles 1.4.0 were released (28 failures across five callers). They now read the version from each dev manifest and the minimum from the script's `#Requires` (KNOWLEDGE.md note); the base-path check is kept. Test-only; the script is unchanged.
- Results (Contesta, unelevated, pwsh 7.6.11 and 5.1.26100): 121 passed, 2 skipped, exit 0 in both editions; PSSA 0 on the changed file. Skips: the by-design 5.1 refusal cases.
- Mutants: Pshelly on OZO-Lab-Create-VMs, all killed: #Requires minimum above dev; same-version copy ahead in PSModulePath; 1.99.0 copy ahead. Contesta: MC1 (Support-Doctor, bare `OZO` in #Requires) killed; MC2 (Installer-Customizer, dev OZO 1.12.0) survived as intended, a control; MC3 (Installer-Customizer, #Requires equal to dev) RQ1 passes, >= holds.
- Open, optional: the `#Requires` minimums are still hard-coded in a few tests by design (OZOFiles STATUS step 3).

## 2026-12-22 (ISO customizers plan approved)

Agents: the consultant, Linny (spike), with Pshelly, Snakey and PaulBlart's reviews.
- The human approved the ISO customizers plan; this repo's consequence is D17. No code changed here.

## 2026-12-19 (README credit: Claude only)

Agents: the consultant, Commela (README edit), Lawra (wording review).
- Acknowledgements in the root README now credits Claude (Anthropic) and Claude Code only,
  not individual agents (the human's decision; wording rules in Orchestrator
  `claude/agents/commela.md`). Contributors below stays the internal record.
- Documentation only; no tests run. Before a release, check the credit's versions
  ("Version N was" versus "and later") still match.

## 2026-12-18 (Pshelly: Gallery dependencies fixed for 0.2.0)

- Agents: Pshelly (the human approved the fix; only this change, the repo's pause still holds). The published 0.1.0 nupkg has **no** dependencies: its PSScriptInfo listed OZOLogger in `.EXTERNALMODULEDEPENDENCIES`, and PowerShellGet leaves external modules out of the package, so `Install-Script` never installed OZOLogger. 0.2.0 listed OZO, OZOFiles and OZOLogger there too.
- Fixed: `.EXTERNALMODULEDEPENDENCIES Dism`; a "Fixed" clause in the CHANGELOG 0.2.0 row.
- New test P10 in `Tests/Unit/Script.Tests.ps1`: failed on the old line ("Expected $null or empty, but got @('OZO', 'OZOFiles', 'OZOLogger')"), passes now.
- Suite, unelevated, Pester 6.2.0: **121 passed, 2 skipped on 7.6.11 and on 5.1**. The 2 are RQ3 in the 5.1 child: OZO 1.10.0 and OZOFiles 1.3.0 are now installed in `C:\Program Files\WindowsPowerShell\Modules`. PSScriptAnalyzer with the settings file: 0 findings.

## 2026-12-17 (Contesta: refusal run only, at `22805fb`; green)

- Agents: Contesta. Run only to exercise the `#Requires` refusals on a machine with only the published OZO 1.9.1 and OZOFiles 1.2.0; no audit (the repo's own pause still holds its other gaps). Code and tests not edited.
- Documented commands, unelevated, from the repo root: **122 passed on Windows PowerShell 5.1.26100.10248 and PowerShell 7.6.11** (Pester 6.2.0, Windows 11 10.0.26300), exit 0, none skipped; all 9 `Requires.Tests.ps1` tests ran (none skipped) and passed.

## 2026-12-16 (Contesta: first official audit of the suite, 0.2.0 at 6e936d8; green and sound, with missing tests)

- Agents: Contesta. Scope: the whole suite, with extra attention to the consolidation switch (de36547, e13d17f, 6e936d8). Code and tests not edited. Sibling dev modules: OZO 4a3d60d, OZOFiles 8ed31d2.
- Official run, unelevated, documented commands from the repo root: **122/122 on 5.1.26100 and 7.6.11** (Pester 6.2.0), exit 0, none skipped, none inconclusive. PSScriptAnalyzer 1.25.0: 0 with the settings file, 0 at Information.
- Mutants (copies outside the repo run through the runner's `-ScriptPath`, on 7; the RQ children ran 5.1 and 7; an unmutated control copy passed 122/122). **Consolidation: 7 of 7 killed:** M1 operator not excluded (A14), M2 no TempDir warning (A15), M3 signature never warns (A8 x3, A9b, A10), M13b no `Set-Acl` (S16, S17), M18 silent signature catch (A9), M19 `#Requires` OZO 1.9.0 (RQ3 on 5.1 and 7, P3), M20 no answer-file warning (A6). **Older code: 3 killed** (M9 `-Save` to `-Discard`: S1; M15 `Enabled` filter dropped: C10; M17 failed jobs' messages not logged: E6), **10 survived**, all build-step failure or argument paths: M4 ExportIndex failure swallowed, M5 CopyISO failure swallowed, M6 MoveWIM moves `boot.wim`, M7 `Mount-WindowsImage -Index 2`, M8 CopyAnswerFile failure swallowed, M10 success list not logged, M11 logo named in the answer file but not configured doesn't fail, M12 `WarnIfWritable` without its `Test-Path` guard, M14 CopyISO source `Q:\` not `Q:\*`, M16 OEM-folder failure swallowed. (M13 was an invalid mutant, a parse error; discarded and redone as M13b.)
- Missing (Pshelly): per-step failure tests for CopyISO, MoveWIM, ExportIndex, MountWIM, DismountWIM `-Save`, CopyAnswerFile and the OEM folder (`ozo-windows-installer-customizer.ps1`:662, 678, 696, 712, 874, 890, 795); argument checks for `Copy-Item -Path Q:\*`, `Move-Item`, `Mount-WindowsImage -Index 1`, `Mount-DiskImage`/`Dismount-DiskImage -ImagePath` (:637, 660, 676, 710, 970); a media file named in the answer file but not configured (:742, 764, 786); a successful job through OWICMain and its report (:302-311); cleanup's "Unable to unmount ISO." and "Unable to remove job temporary directory" (:973, 988); a missing input gets no permission warning (:280).
- Hollow (minor, Pshelly): `Tests/Unit/Configuration.Tests.ps1:141` C12's title says the example "fails validation without errors", but it asserts only no "Invalid JSON" and two jobs. Notes: the old typo "does not exists" is asserted at `Configuration.Tests.ps1:67,73`, `ExitCode.Tests.ps1:29`, `Requires.Tests.ps1:114` (fixing it, STATUS step 2, must change those four); A8, A9b and A10 assert OZO's reason text exactly, so a wording change in the OZO dev branch turns this suite red.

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
