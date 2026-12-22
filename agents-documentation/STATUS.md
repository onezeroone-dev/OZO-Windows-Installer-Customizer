# Status: resume here

**ISO customizers plan approved (the human, 2026-12-22):** This repo is replaced by a new public OZO-Customize-Windows-ISOs (step 4a), which takes in 0.2.0's code and the lab's Windows code behind `build.json`, with a converter for OWIC configurations. OWIC's last release is docs-only (a deprecation notice naming the successor and the `icacls` step for 0.1.0 users; 0.2.0 is never released), then the repo is archived. H1 (HIGH) moves into the new tool and stays open until the human closes it. Plan: `~/Git/Orchestrator/claude/plans/ozo-systems-automation-iso-customizers-plan-1.md` ("The human's answers" and "Revised order of work"); progress in `claude/global-projects/ozo-systems-automation/STATUS.md`, step 5. This repo's own next steps below wait on that plan.

**Paused on 2026-12-13 by the human:** this repo, OZO-Lab-Customize-ISOs and OZO-Customize-Linux-ISOs share a purpose, and the human wants to discuss consolidating them in a future session. Don't start the next steps below until that's decided. (Pshelly's small fixes in step 2 were started and discarded, not committed.)

Last handoff: 2026-12-13 (consultant, with Pshelly, PaulBlart, Lawra and Commela)

Version 0.2.0 (not published) is on `development`, brought to the house standard on 2026-12-13 while the human slept; the human approved the onboarding plan the same day (DECISIONS D14). Drivers are now added and AppX packages removed (both silently did nothing in 0.1.0), oscdimg failures and a missing `oscdimg.exe` or `sourceISOPath` fail the job, cleanup discards a WIM left mounted and never deletes a folder holding a live mount, the script exits 0/1, `-WhatIf`/`-Confirm` skip whole jobs, and StrictMode is on. The Pester suite (**103 tests**) passes on 5.1 and 7; PSScriptAnalyzer is clean with `PSScriptAnalyzerSettings.psd1`. Open questions were decided on the human's behalf in [DECISIONS.md](DECISIONS.md) D2-D13, each marked **For the human to review**.

**Done 2026-12-18 (Pshelly, approved by the human; the pause still holds for everything else):** the PowerShell Gallery dependencies are fixed for 0.2.0. `.EXTERNALMODULEDEPENDENCIES` is now `Dism` only, so the package will list OZO, OZOFiles and OZOLogger and `Install-Script` will install them (the published 0.1.0 package lists none). Test P10 guards it; the suite is now **123 tests** (see LOG.md). Before publishing 0.2.0, check that its nupkg lists all three.

## Consolidation (2026-12-16, Pshelly; the pause above still holds for the next steps below)

Consolidation plan 1, Phase 2 is done on `development`: the permission and signature checks use the shared `Get-OZOAclWriter`, `New-OZOAdminOnlyDirectorySecurity` (OZOFiles 1.3.0) and `Test-OZOMicrosoftSignature` (OZO 1.10.0), and the script requires both modules (D15). The writable-input warning is now broader (any account but Administrators, SYSTEM and the running account; a non-admin owner; inherit-only entries; Delete and attribute rights), the oscdimg warning also fires for a non-Microsoft signer, and the job folder is owned by Administrators. **Suite: 122 tests** pass on 5.1 and 7 (they need the dev OZO and OZOFiles cloned beside this repo). **Before release:** OZO 1.10.0 and OZOFiles 1.3.0 must be on the Gallery first. **M5 adds:** check an elevated `Set-Acl` with the Administrators owner works (Inferred).

PaulBlart reviewed the switch the same day ([reviews/paulblart-security-review-2026-12-16-consolidation.md](reviews/paulblart-security-review-2026-12-16-consolidation.md)): D15's choices acceptable as built. **M1** (medium: the job folder is open between `New-Item` and `Set-Acl`) is an **accepted risk**, the human's decision (D16, SECURITY.md); its mitigation, his **L1**, is done: validation now warns when `TempDir` can be changed by another account.

## Security: PaulBlart H1 (HIGH), open until the human confirms it closed

PaulBlart's review: [reviews/paulblart-security-review-2026-12-13.md](reviews/paulblart-security-review-2026-12-13.md). **H1:** the guide's setup left the input folders writable by Authenticated Users, so a non-admin could change what an elevated build injects. Fixed in the script (job temp folder restricted to Administrators and SYSTEM; warnings for a writable configuration file, `oscdimg.exe`, answer file or drivers folder; warning when oscdimg's signature isn't Valid, L1) and in GUIDE.md (an `icacls` step on `C:\Imaging`). D10, D11. It stays open until the human confirms it's closed. PaulBlart's view (2026-12-16): once M5 passes, H1 can be put to the human for closing, with M1 accepted (D16).

## Also done on 2026-12-13

- Editions with spaces (for example "Pro N") broke oscdimg's arguments: target now quoted, label uses underscores (D12).
- Lawra: licence and copyright wording, redistribution and trademark notes. Commela: GUIDE (H1 step, redistribution section) and README pass (M3). Commela removed the unaltered `pexels-photo-13884938.jpeg` on Lawra's advice (D13, for the human to review); the derived wallpaper stays.

## Blocker

None.

## Next steps

1. **Pshelly: the missing tests from Contesta's audit** (2026-12-16, [LOG.md](LOG.md)). Her first official run at 6e936d8: **green and sound**, 122/122 on 5.1 and 7, PSScriptAnalyzer 0, and all 7 consolidation mutants killed. But 10 mutants in the older build steps survived: per-step failures (CopyISO, MoveWIM, ExportIndex, MountWIM, DismountWIM `-Save`, CopyAnswerFile, OEM folder), the step commands' arguments (`Q:\*`, `install.wim`, `-Index 1`, `-ImagePath`), a media file named in the answer file but not configured, a successful job's report, and two cleanup messages. One minor hollow title, C12. After those tests are added, Contesta reruns.
2. **Pshelly (small):** log text "Configuration file does not exists" at `ozo-windows-installer-customizer.ps1` line 202 (should be "does not exist"); the unused `$Editions` list at line 103 (remove, or explain why it stays). The text is asserted by C1, C2, E1 and RQ2 (`Configuration.Tests.ps1:67,73`, `ExitCode.Tests.ps1:29`, `Requires.Tests.ps1:114`): change them with the fix.
3. **Lawra:** check GUIDE.md "Redistributing customized images" and the README's Pexels wording.
4. **M5, a real build on a lab machine with real drivers** (the human's request), including a "Pro N" job: confirm oscdimg accepts the quoted target path (D12, Hypothesis) and that an elevated `Set-Acl` with Administrators as owner works on the job folder (D15, Inferred). The ADK is now installed on this workstation: PaulBlart verified on 2026-12-16 that its `oscdimg.exe` (2.56) is signed Valid by Microsoft Corporation and passes `Test-OZOMicrosoftSignature`.
5. **The human reviews:** D2-D13 and D15; the copyright start year 2025 (the repo was created 2024-12-14, so 2024 is also defensible); and whether H1 is closed (after M5, with M1 accepted, D16).

## Done but unverified

- No real image build has been run with 0.2.0. Every DISM, disk image and oscdimg behaviour is tested only against fakes.
- `-WhatIf` was tested in a sandbox copy with stubs (E5), not in an elevated run with the real modules.

## Open questions

- D2-D13 and D15, start year, H1 (step 5).
