# Decisions

Append-only. Newest at the bottom. To change a decision, add a new entry that
supersedes the old one, and note that in the old entry.

## D1: Work on branch development for onboarding (2026-12-04)

- **Decision:** Onboarding work (agents-documentation and the CLAUDE.md
  pointer) is done on the existing `development` branch. Decided by the
  human, 2026-12-04.
- **Alternatives:** working on `main`; a new dedicated onboarding branch.
- **Why:** the human squash-merges feature work into `main`, and
  `development` is the project's existing working branch.
- **Revisit if:** the human merges `development` or asks for a different
  branch for the review and test work.

## D2: Keep UEFI-only boot media (2026-12-13)

- **Decision:** `oscdimg` keeps its v0.1.0 arguments (`-b...efisys.bin`, UEFI boot image only). No BIOS boot sector is added. Decided by Pshelly on the human's standing instruction to use best reasoning while they were asleep. For the human to review.
- **Alternatives:** a dual BIOS/UEFI boot catalog (`-bootdata:2#p0,e,b<etfsboot.com>#pEF,e,b<efisys.bin>`), opt-in behind a new switch.
- **Why:** changing the produced media is a change to what the script does for operators; Windows 11 requires UEFI anyway. A dual-boot option can be added later behind a switch.
- **Revisit if:** the human needs BIOS boot (Windows 10 or Server on legacy hardware). Ask Linny about the target hardware.

## D3: Treat v0.1.0 ISOs as possibly incomplete (2026-12-13)

- **Decision:** assume v0.1.0 may have been used. The CHANGELOG row for 0.2.0 says that drivers were never added and AppX packages never removed, so operators know to rebuild. For the human to review.
- **Alternatives:** say nothing (if unused, the note is harmless); contact users (no way to know who they are).
- **Why:** an ISO built with 0.1.0 lacks the configured drivers and still contains the packages meant for removal, and 0.1.0 reported success.
- **Revisit if:** the human confirms nobody used it.

## D4: Supported PowerShell versions stay 5.1 and 7 (2026-12-13)

- **Decision:** keep `#Requires -Version 5.1` (allowing 7). The unit suite runs and passes on both. For the human to review.
- **Alternatives:** `#Requires -PSEdition Desktop` (5.1 only), as in OZO Windows Event Log Provider Setup.
- **Why:** narrowing it would refuse callers who run it on 7 today. The DISM module imports on PowerShell 7.6.11 (Verified: `#Requires -Modules Dism,OZOLogger` loads there), but no real image build has run on either edition.
- **Revisit if:** a real build on 7 fails in DISM or Storage cmdlets (M5).

## D5: Exit codes 0 and 1 (2026-12-13)

- **Decision:** the script exits with 0 when the configuration and environment validate and no job failed, and with 1 otherwise, including when an exception escapes the classes. A job skipped because its target ISO already exists counts as failed, as v0.1.0's report already listed it under "The following jobs failed". Jobs skipped by `-WhatIf` or a No at `-Confirm` don't count as failed. 3010 isn't used (nothing needs a restart). For the human to review.
- **Alternatives:** keep always exiting 0 (v0.1.0); treat "target ISO exists" as success.
- **Why:** the house standard (0 success, 1 failure, 3010 restart); v0.1.0's constant 0 hid failures from callers. The change only affects callers that check the exit code, and the CHANGELOG says so.
- **Revisit if:** the human wants re-runs over existing ISOs to exit 0.

## D6: -WhatIf and -Confirm work per job (2026-12-13)

- **Decision:** `SupportsShouldProcess` (already declared) now asks `ShouldProcess(<target ISO>, "Build customized ISO")` once per valid job, after validation. A declined job is skipped whole and reported as skipped. `ConfirmImpact` stays at the default (Medium), so nothing prompts unless the operator passes `-Confirm`. For the human to review.
- **Alternatives:** a `ShouldProcess` per step (mount, export, write); High impact (prompting by default would change the flow for operators).
- **Why:** in v0.1.0, `-WhatIf` reached some compiled cmdlets but not `Start-Process` on 5.1, so a `-WhatIf` run did a confusing partial build. Skipping the whole job is the only safe and understandable meaning.
- **Revisit if:** the human wants a dry run that goes further (for example, mounting the ISO read-only to check the edition exists).

## D7: AppX removal failures stay non-fatal (2026-12-13)

- **Decision:** as in v0.1.0's code, a single package that can't be removed is reported but doesn't fail the job. A failure to list the image's packages does fail the job. For the human to review.
- **Alternatives:** fail the job on any removal failure.
- **Why:** keeps v0.1.0's evident design; a leftover app is a cosmetic problem, while an image that can't be read is not.
- **Revisit if:** the human wants strict removal.

## D8: StrictMode with normalised configuration keys (2026-12-13)

- **Decision:** the script sets `Set-StrictMode -Version Latest`. Missing optional keys (and missing `Paths`) are added as null before validation, so the same validation messages appear as in v0.1.0 instead of a StrictMode error. Paths from the configuration are read with `-LiteralPath`, and media, answer and ISO paths must be files (`-PathType Leaf`).
- **Alternatives:** no StrictMode (v0.1.0; it hid the two headline bugs).
- **Why:** StrictMode turns an undefined-property read into an error, which would have caught the driver and AppX bugs.
- **Revisit if:** a configuration that worked in 0.1.0 fails validation in 0.2.0.

## D9: Version 0.2.0 (2026-12-13)

- **Decision:** 0.1.0 becomes 0.2.0 (minor bump: backwards-compatible features, `-WhatIf` and exit codes, with fixes). It stays a 0.x testing release until a real build has been verified (M5). For the human to review.
- **Alternatives:** 0.1.1 (fixes only); 1.0.0.
- **Why:** releases-and-publishing.md: minor for backwards-compatible changes. Not published.

## D10: Job temporary folder restricted to Administrators and SYSTEM (2026-12-13)

- **Decision:** right after creating `<TempDir>\<GUID>-ozo-windows-installer-customizer`, the script sets its permissions to full control for Administrators and SYSTEM only, inherited by everything below and with inheritance from `TempDir` removed (PaulBlart H1, fix 2). The permissions are set before the DVD, WIM and Mount subfolders exist, so they inherit them. If the permissions can't be set, the job fails before anything is mounted, and cleanup removes the folder. For the human to review (visible: a new failure case, and folders kept with `-NoCleanup` are now readable only by administrators).
- **Alternatives:** warn and carry on when the permissions can't be set; a switch to turn the restriction off.
- **Why:** the folder holds the image contents during the build; a standard user who can write there can change what every installed computer runs. On NTFS or ReFS an elevated process can always set the permissions, so the failure case should only appear on a file system without permissions, where the build window can't be protected anyway. No switch: nothing the operator does needs other users in that folder.
- **Revisit if:** a real build (M5) shows DISM or oscdimg needing access the restricted folder doesn't give (not expected: both run as the elevated administrator).

## D11: Warnings for trusted inputs that non-admins can change (2026-12-13)

- **Decision:** a Warning, never a failure, when the configuration file, `OscdimgPath`, a job's answer file or one of its drivers folders has an allow entry that lets Users, Authenticated Users, Everyone or INTERACTIVE write data, append, change permissions or take ownership of the object itself (PaulBlart H1, fix 3). Entries that apply only to children are ignored, deny entries aren't subtracted (so a warning can be a false alarm), and a drivers folder is checked as a folder, not file by file. Principals are matched by SID, so the check doesn't depend on the system language. Permissions that can't be read give a warning too. For the human to review (visible: new warnings in the log for setups that followed the current GUIDE).
- **Alternatives:** fail validation (would stop setups that work today: backwards compatibility); an opt-in or opt-out switch; also checking the source ISO, media files and every file under the drivers folders.
- **Why:** the configuration and its inputs are the trust boundary (SECURITY.md). A warning tells operators without changing what the script does. No switch: a warning costs nothing to ignore, and a switch to silence a security warning invites misuse. The source ISO and media were left out to keep the warning list short; they can be added the same way.
- **Revisit if:** operators find the warnings noisy, or the human wants a strict mode that fails instead.

## D12: Spaces in the edition no longer break oscdimg (2026-12-13)

- **Decision:** when the target ISO path contains a space (editions such as "Pro N"), it's passed to oscdimg in double quotes, and spaces in the volume label (`-l`, the target file name) become underscores, since Microsoft's oscdimg documentation says the label can't contain spaces. Names without spaces get exactly the same arguments as before. The ISO file name itself is unchanged. For the human to review (visible: the volume label of "Pro N" and similar ISOs).
- **Alternatives:** replace spaces in the ISO file name too (changes documented file names); quote every argument (changes the arguments for every edition, and a quoted DVD folder ending in a backslash would escape the closing quote).
- **Why:** a space split the target path into two arguments, so every edition with a space failed at the last step. Quoting only when needed keeps working editions identical.
- **Revisit if:** a real build (M5) shows oscdimg not accepting a quoted target path (**Hypothesis**: it parses its command line the usual C runtime way, as the documentation's `b"C:\..."` boot data example suggests).

## D13: Unaltered Pexels photo removed from the repository (2026-12-13)

- **Decision:** `pexels-photo-13884938.jpeg` (the unaltered 8.6 MB Pexels photo at the repo root) is removed with `git rm`. The README now links the photo's Pexels page instead, keeps the courtesy credit to Marcin Jozwiak and the Pexels License link, and says the original isn't included. The derived `Example Media/OZO-wallpaper-1900x1200.png` stays. Decided by the consultant; for the human to review.
- **Alternatives:** keep the JPEG (as in 0.1.0); remove the derived PNG too.
- **Why:** Lawra: the Pexels License bars redistributing unaltered copies of a photo on wallpaper platforms, and nothing in the code, tests or docs uses the file. The derived wallpaper is an altered work, which the licence allows. Removal also drops the file's EXIF and XMP metadata from future checkouts (it stays in Git history).
- **Revisit if:** the human wants the original kept, or the photo needs to be rewritten out of history.

## D14: The human approved the onboarding plan (2026-12-13)

- **Decision:** 2026-12-13: the human approved the onboarding plan (all unapproved plans approved, said 2026-12-13); the consultant decided open questions on the human's behalf, entries marked 'For the human to review'.
- **Why:** the human asked for the work to go ahead on best reasoning; D2-D13 record each choice so the human can reverse any of them.

## D15: Shared OZO and OZOFiles functions for the permission and signature checks (2026-12-16)

- **Decision:** consolidation plan 1, Phase 2. The script's `OWICAcl` class is removed: `NonAdminWriters` becomes `Get-OZOAclWriter` (OZOFiles 1.3.0) with its **broad default** (the human's choice), `AdminOnlyDirectorySecurity` becomes `New-OZOAdminOnlyDirectorySecurity` (OZOFiles), and the oscdimg status check becomes `Test-OZOMicrosoftSignature` (OZO 1.10.0), still a warning. The `#Requires` line (line 1) now requires `OZO` 1.10.0 and `OZOFiles` 1.3.0 (OZO first, since OZOFiles requires OZO). Folded into 0.2.0 (unreleased), no version bump. Parameters, exit codes 0/1 and the other log messages are unchanged. This revises D10 (owner) and D11 (scope and wording).
- **Choices made by Pshelly within the human's decisions** (for the human and PaulBlart to review):
  - **Owner set to Administrators** on the job folder. The function always sets it (Customize-ISOs' version, adopted in Phase 1); keeping the old no-owner behaviour would need a local copy again. It also closes a gap: a folder an elevated admin creates is owned by that admin's own account (the default "Object creator" setting of the policy "System objects: Default owner for objects created by members of the Administrators group"; **Inferred**, not checked on a lab machine), so an unelevated process of the same account could rewrite its DACL during the build through the owner's implicit right; with Administrators as owner it can't. Cost: `Set-Acl` now needs elevation, which the script already requires.
  - **The account running the script is left out of the warning,** as Customize-ISOs does (its `GetOtherWriters` excludes the operator). Without that, nearly every real setup would warn about the operator, who owns the files they created, and a warning that always fires teaches people to ignore it. Trade-off: an unelevated process of the operator's own account that can change an input isn't reported (UAC isn't a security boundary, but PaulBlart should judge).
  - **No `-ExcludeInheritOnly`:** the broad default counts inherit-only entries, so a drivers folder whose files Users can change (an entry for the items inside it) now warns, which D11 missed.
  - **Signature warning text:** `The oscdimg.exe <path> is not trusted, because <reason> Use the copy installed by the Windows ADK Deployment Tools.` The function's reason covers a bad status, an unreadable signature and a non-Microsoft signer; `Unable to check the Authenticode signature of oscdimg.exe at <path>.` stays for a check that throws.
- **Alternatives:** reproduce D11 exactly with `-IdentityFilter`, `-ExcludeInheritOnly` and `-Right` (the human chose the broad default); keep the script's own copies.
- **Why:** one maintained, reviewed copy of each check across the OZO scripts (consolidation survey), with the broader check the human chose.
- **Revisit if:** operators find the broader warning noisy, PaulBlart wants the operator reported, or M5 shows `Set-Acl` with the owner failing elevated.
- **PaulBlart's review (2026-12-16):** all four choices above acceptable as built ([reviews/paulblart-security-review-2026-12-16-consolidation.md](reviews/paulblart-security-review-2026-12-16-consolidation.md)); his M1 and L1 are handled in D16.

## D16: The job folder's create-then-restrict window is an accepted risk, mitigated by a TempDir warning (2026-12-16)

- **Decision:** the human decided on 2026-12-16 to leave PaulBlart's M1 open as an accepted risk and only warn ([reviews/paulblart-security-review-2026-12-16-consolidation.md](reviews/paulblart-security-review-2026-12-16-consolidation.md)). `CreateJobTempDirs` still creates the job folder with `New-Item` and then applies `New-OZOAdminOnlyDirectorySecurity` with `Set-Acl` (D10, D15), and the subfolders still use `New-Item -Force`. Between the two calls the folder has the permissions it inherits from `TempDir`, so an account that can write `TempDir` could plant or change something in the job folder in that window. The mitigation is PaulBlart's L1: validation now warns (never fails) when `TempDir` can be changed by another account, using the same broad check as D15, with a message that names the risk and points to the GUIDE's `icacls` step. Recorded in SECURITY.md under "Risks accepted by design". Relates to H1 (fix 2 was meant to protect the job folder; this is what remains of it).
- **Alternatives:** create the folder with `New-OZODirectoryWithSecurity` and drop `-Force` (PaulBlart's fix direction); that refuses a `TempDir` on or under a junction, symbolic link or mounted-volume folder, a new failure for working setups.
- **Why:** the human balanced the real risk (needs a writable `TempDir` and a local user prepared to race), its likelihood with the documented setup (the GUIDE's `icacls` step closes it) and the friction of the fix for operators.
- **Revisit if:** operators ignore the `TempDir` warning in practice, a race is demonstrated, or a way to close the window that doesn't refuse junctions or mounted volumes appears.

## D17: Replaced by OZO-Customize-Windows-ISOs; docs-only deprecation (2026-12-22, the human)

- **Decision:** as above (plan P1, H8, H9). Converted jobs report an existing target as `Exists`, exit 0 (OWIC exits 1); stated in the new tool's CHANGELOG.
- **Alternatives:** release 0.2.0 with a deprecation notice (Pshelly's preference); keep OWIC alongside the new tool.
- **Why:** one Windows tool; no new release of code that will be merged elsewhere.
- **Revisit if:** the new tool slips so long that 0.1.0 users need 0.2.0's fixes.
- **Source:** `~/Git/Orchestrator/claude/plans/ozo-systems-automation-iso-customizers-plan-1.md`.
