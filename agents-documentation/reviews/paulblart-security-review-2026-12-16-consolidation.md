# Security review: consolidation switch, OZO Windows Installer Customizer 0.2.0 (unreleased)

Reviewer: PaulBlart (security). Date: 2026-12-16. Branch `development`, commit `de36547` (Pshelly). Read-only review; no code changed.

## Scope

- Read in full: the diff of `de36547` for `ozo-windows-installer-customizer.ps1`; `CreateJobTempDirs` (`:583-623`); `DECISIONS.md` D10, D11, D15; `STATUS.md`; my earlier review `reviews/paulblart-security-review-2026-12-13.md`.
- Read in the sibling repos (development branches, not changed): `Get-OZOAclWriter`, `New-OZOAdminOnlyDirectorySecurity`, `New-OZODirectoryWithSecurity`, `Find-OZOFilesPathReparsePoint` (OZOFiles), `Test-OZOMicrosoftSignature` (OZO). The functions themselves were reviewed in those repos' `agents-documentation/plans/security-review-consolidation*.md`; this review covers how this script uses them.
- Sampled: the test support's fake ACL and the owner assertion in `Tests/Unit/Steps.Tests.ps1:165`.
- Checked on this workstation (unelevated, with the development modules): the Windows ADK 10 `oscdimg.exe` (version 2.56, amd64) at its default path. `Get-AuthenticodeSignature` is `Valid`, signer `CN=Microsoft Corporation, O=Microsoft Corporation`, issuer `Microsoft Windows Code Signing PCA 2024`; `Test-OZOMicrosoftSignature` returns Valid True; `Get-OZOAclWriter` (without the running account) returns nobody. So a default ADK install gives neither warning. The STATUS note "no ADK on this workstation" is out of date.
- Not checked: an elevated run (M5). I didn't demonstrate the race in M1; it's reasoned from documented Windows behaviour and the code (Inferred).

## Findings

### M1 (medium): the job folder is open between `New-Item` and `Set-Acl`, and `-Force` adopts subfolders planted in that window

- Where: `ozo-windows-installer-customizer.ps1:589` (create), `:592` (restrict), `:606-608` (`New-Item ... -Force` for DVD, WIM, Mount).
- Weakness: CWE-367 (time-of-check to time-of-use race), leading to CWE-732. Not new in this commit (the window was there before D10's fix), but it is the remaining gap in H1 fix 2.
- Attack path: the job folder starts with the permissions it inherits from `TempDir`. If `TempDir` lets standard users write (the old GUIDE layout, or any operator who skipped the `icacls` step; the script doesn't warn about `TempDir`), a standard user can watch `TempDir` with a FileSystemWatcher and, in the moment between `:589` and `:592`, create `DVD`, `WIM` or `Mount` inside the new folder, owned by them and with their own protected permissions. `Set-Acl` on the parent doesn't change a child with protected permissions (the OZOFiles help for `New-OZOAdminOnlyDirectorySecurity` says so too), and `New-Item -Force` at `:606-608` then uses the planted folder without complaint. The user can then change the ISO contents in `DVD`, or the offline Windows image itself while it's mounted in `Mount`.
- Impact: code of the user's choice in every computer installed from the ISO. Likelihood: needs a writable `TempDir` and a local standard user prepared to race; the race is short but a watcher makes it practical. Medium, not high, because the documented setup (GUIDE's `icacls` step) closes the precondition.
- Fix direction (Pshelly): create the job folder with `New-OZODirectoryWithSecurity -LiteralPath $this.jobTempDir -Security (New-OZOAdminOnlyDirectorySecurity)`, so it is protected from the moment it exists and the function refuses a path where something already exists. Drop `-Force` from `:606-608` (the folder is new and empty, so it isn't needed, and an unexpected existing subfolder should be an error). Pass `-Confirm:$false` (and `-WhatIf:$false` if a path through WhatIf ever reaches it) so `ShouldProcess` in the module never prompts inside a job. Test: a unit test that the job folder is created through `New-OZODirectoryWithSecurity` with the admin-only security, and that `CreateJobTempDirs` fails if a `DVD` folder already exists; both fail on the current code.
- Friction to put to the human (backwards compatibility): `New-OZODirectoryWithSecurity` refuses to create a folder if `TempDir` or any folder above it is a junction, symbolic link or other reparse point. A volume mounted into a folder (for example a data disk mounted at `C:\Imaging\Temp`) is a reparse point too, so such a setup would start failing jobs. That is a new failure case. Suggest a clear message naming the reparse point and suggesting the volume's own drive path, checked during validation, not mid-job. The human should approve the new failure case before it ships.

### L1 (low): the writable-input warning doesn't check `TempDir`

- Where: `:214-240` (TempDir validation), no `WarnIfWritable` call for it.
- Weakness: CWE-732. `TempDir` is where the build happens; if standard users can write it, M1 applies, and after M1 is fixed they still can't touch the job folder unless they own `TempDir` or have `DeleteSubdirectoriesAndFiles` on it (then they could move the job folder away and put their own in its place, as `New-OZODirectoryWithSecurity`'s notes say).
- Fix direction (Pshelly): call `$this.WarnIfWritable($this.Json.Paths.TempDir,"temporary folder")` during validation. Warning only, so existing setups keep working. Test: a writable `TempDir` fake ACL produces the warning.

### Info

- I1, broad default in `WarnIfWritable` (`:277`): used correctly. `Get-Acl -LiteralPath`, then `-AclObject`, so no wildcard surprises; the read failure path still warns. The broad default now catches what D11 missed: inherit-only entries on a drivers folder (the files inside are what DISM injects), `Delete`, attribute rights and a non-admin owner. A drivers folder is still checked as a folder, not file by file; files with their own explicit entries aren't seen. Acceptable for a warning.
- I2, signature check (`:252`): correct use, warning only, as decided. The check is made at validation and oscdimg runs later in the job, so a file swapped in between isn't caught; with the `oscdimg.exe` folder writable only by administrators (true for the default ADK path, checked above) that's not reachable by a standard user. No change asked.
- I3, account names: domain SIDs are translated to names, which can pause when no domain controller answers (the function's own note). Cosmetic; no action.

## Pshelly's questions

1. **Running account left out of the warning: acceptable.** The only actor it hides is code already running as the operator, unelevated. That actor can already change what the elevated session runs in simpler ways: the operator's PowerShell profile, and the script itself if it was installed with `Install-Script` in CurrentUser scope, are both writable without elevation, and Microsoft doesn't treat UAC as a security boundary. Reporting the operator would fire on nearly every setup and train people to ignore the warning, which costs more than it gains. Other administrators' accounts and other users are still reported, which is what matters on a shared imaging machine.
2. **Administrators as the job folder's owner: right.** In an elevated token the Administrators group can be set as owner without extra privileges, so it costs nothing in a script that already requires elevation, and it removes the owner's implicit right to change permissions from the operator's unelevated processes. That's cheap hardening against the same actor as in question 1, so it isn't inconsistent: we accept that actor where blocking costs friction and block it where it's free. One side effect to note for the human: a folder kept with `-NoCleanup` can be removed only from an elevated session (D10 already says it's admin-only). M5 should confirm the elevated `Set-Acl` (or `New-OZODirectoryWithSecurity`, after M1) works; the unit test at `Steps.Tests.ps1:165` already checks the owner in the security object.
3. **Deny entries not subtracted: acceptable for a warning.** Deny entries on imaging inputs are rare, and a false alarm here costs only a log line; working out effective access properly is complicated and easy to get wrong in the direction that matters (a missed writer). It would not be acceptable for a check that blocks or a check that grants trust; it is fine for one that only warns. Keep the wording in D11 that says a warning can be a false alarm.
4. **Switch the job folder to `New-OZODirectoryWithSecurity` now: yes** (M1), together with dropping `-Force` from the subfolders. Ask the human about the new failure case for a `TempDir` on or under a junction or mounted volume before it ships.

## H1 standing

H1 (HIGH) stays **open until the human confirms it closed**; only the human can do that. This switch helps but doesn't close it on its own:

- It strengthens fix 3: the warning now catches more ways a standard user can change an input (owner, inherit-only entries, delete and attribute rights, any named account).
- It strengthens fix 2 slightly (Administrators as owner).
- L1 from 2026-12-13 is verified on this workstation for the default ADK install: the real `oscdimg.exe` passes, with no warning.
- What still stands between H1 and closure: M1 above (the window that fix 2 was meant to close), and M5 confirming the elevated build works with the restricted folder. With M1 fixed and M5 passing, my recommendation to the human would be to close H1; the GUIDE's `icacls` step covers the root cause.

## For Pshelly

M1 and L1 above, each with a test that fails on the current code.

## For Commela

If M1's fix ships with the reparse-point refusal, the GUIDE's `TempDir` section needs a line saying `TempDir` must not be, or be under, a junction, symbolic link or mounted-volume folder, and what to use instead.
