# Plan

## Goal

Every configured job produces exactly the ISO it describes (edition, drivers,
AppX removals, OEM media, answer file), failures are detected and reported
per job, temporary mounts are always cleaned up, and the logic is covered by
an automated suite (unit tests with mocks anywhere; real image builds only
when asked). The JSON schema, parameters and script name stay compatible.

## Milestones

Legend: `[x]` done · `[~]` in progress · `[ ]` pending · `[-]` dropped

- [x] **M1: Understand the project**: onboarding read done 2026-12-04; plan
  approved by the human 2026-12-13 (DECISIONS D14), open questions decided in
  D2-D13 for the human to review. Plan: [plans/ozo-windows-installer-customizer-onboarding-plan-1.md](plans/ozo-windows-installer-customizer-onboarding-plan-1.md), section (a)
- [x] **M2: Initial code review**: Pshelly's review and fixes, 2026-12-13
  (0.2.0, uncommitted; findings in LOG.md and KNOWLEDGE.md "Pitfalls"). Plan section (b)
- [x] **M3: Comments and documentation pass with Commela**: done 2026-12-13
  (README, GUIDE incl. the H1 `icacls` step, Lawra's licence wording); Lawra
  still to check the GUIDE redistribution note. Plan section (c)
- [~] **M4: Automated test suite**: unit suite written 2026-12-13 (103 tests
  after PaulBlart's fixes, passing on 5.1 and 7); awaiting Contesta's audit. Integration tests not
  started. Plan section (d)
- [ ] **M5: First development cycle: test driver injection with real
  drivers** (the mix-ups noted below were fixed in 0.2.0 on 2026-12-13; the
  real build should also run a "Pro N" job, see STATUS.md): the human will put drivers in the location the job JSON expects,
  so the build can be tested end to end. Note for that test: `AddDrivers()`
  loops over `$this.Drivers`, which isn't a class property (validation reads
  `$this.Json.Drivers`), so Pshelly expects no drivers to be injected even
  when they're present. `RemoveAppxPackages()` has the same mix-up with
  `$this.removeAppxProvisionedPackages`. The test will confirm or rule this
  out. Asked for by the human 2026-12-04.

## Plan variants

| Plan file | Status | Notes |
|---|---|---|
| `plans/ozo-windows-installer-customizer-onboarding-plan-1.md` | In progress 2026-12-21 | Written by Pshelly 2026-12-04; approved by the human 2026-12-13 (DECISIONS D14); M2-M4 carried out 2026-12-13; M5 paused until the ISO-repo consolidation talk |
