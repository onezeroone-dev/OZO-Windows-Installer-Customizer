# Status: resume here

Last handoff: 2026-12-04

Onboarding. Pshelly read the script, guide and examples, ran
PSScriptAnalyzer, and wrote the onboarding plan
([plans/ozo-windows-installer-customizer-onboarding-plan-1.md](plans/ozo-windows-installer-customizer-onboarding-plan-1.md)).
No code or project docs were changed. There is **no automated test suite**
(critical). The read found that two headline features look silently broken:
driver injection and AppX removal both read class properties that don't
exist, so they do nothing while the job still reports success. See
KNOWLEDGE.md "Pitfalls".

## Blocker

None. The plan is a draft awaiting the human's approval.

## Next steps

1. Ask the human to approve (or amend) the onboarding plan. Mention the two
   silent no-op findings at the same time: they affect anyone using v0.1.0.
2. M2, initial code review (Pshelly), plan section (b). Start by confirming
   the must-fix candidates in KNOWLEDGE.md with mocked repros.
3. Ask Lawra about redistributing customised Windows images and the bundled
   image assets (plan, Teammates) before any further Gallery release.
4. M4, tests (plan section (d)), then M3 with Commela.

## Done but unverified

- Nothing changed. Findings labelled Inferred or Hypothesis are untested.

## Open questions

- Should the produced ISO boot on BIOS as well as UEFI? Today it is built
  with a UEFI boot image only (Inferred from the `oscdimg` arguments).
- Is anyone using v0.1.0 for real builds? If so, ISOs built so far lack the
  configured drivers and still contain the AppX packages meant for removal.
