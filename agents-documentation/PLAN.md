# Plan

## Goal

Every configured job produces exactly the ISO it describes (edition, drivers,
AppX removals, OEM media, answer file), failures are detected and reported
per job, temporary mounts are always cleaned up, and the logic is covered by
an automated suite (unit tests with mocks anywhere; real image builds only
when asked). The JSON schema, parameters and script name stay compatible.

## Milestones

Legend: `[x]` done · `[~]` in progress · `[ ]` pending · `[-]` dropped

- [ ] **M1: Understand the project**: onboarding read done 2026-12-04; open
  questions in STATUS.md answered by the human. Plan: [plans/ozo-windows-installer-customizer-onboarding-plan-1.md](plans/ozo-windows-installer-customizer-onboarding-plan-1.md), section (a)
- [ ] **M2: Initial code review**: Pshelly's review, grouped must fix / should
  fix / consider. Plan section (b)
- [ ] **M3: Comments and documentation pass with Commela**: plan section (c)
- [ ] **M4: Automated test suite (CRITICAL, missing)**: plan section (d)

## Plan variants

| Plan file | Status | Notes |
|---|---|---|
| `plans/ozo-windows-installer-customizer-onboarding-plan-1.md` | Draft | Written by Pshelly 2026-12-04; awaiting the human's approval |
