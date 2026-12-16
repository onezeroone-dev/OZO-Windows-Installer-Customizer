# Agent documentation: OZO Windows Installer Customizer

A PowerShell script, published to the PowerShell Gallery as
`ozo-windows-installer-customizer` (v0.1.0, a testing release), that builds
customised Windows installer ISOs from a JSON configuration of jobs: it
extracts one edition from the source ISO's `install.wim`, adds drivers,
removes provisioned AppX packages, copies OEM logo, icon and wallpaper files,
adds an `Autounattend.xml` answer file, and writes a new ISO with
`oscdimg.exe`.

These files carry project state between sessions. They're written for an
agent, but they're readable by the operator. They're maintained by the
`handoff` skill.

## Reading order for a new session

1. [STATUS.md](STATUS.md): where things stand and what to do next. Start here.
2. [PLAN.md](PLAN.md): goals and milestones, done and pending.
3. [KNOWLEDGE.md](KNOWLEDGE.md): facts, commands, pitfalls and expertise.
4. [DECISIONS.md](DECISIONS.md): why things are the way they are.
5. [SOURCES.md](SOURCES.md): research references.
6. [LOG.md](LOG.md): session history, if you need more context.

Approved plans are kept in [plans/](plans/), named
`<project>-<subject>-plan-<variant>.md`.

## Other project docs

- [../README.md](../README.md): prerequisites (ADK Deployment Tools; Dism, OZO, OZOFiles and OZOLogger modules), installation, parameters, logging, image credits.
- [../GUIDE.md](../GUIDE.md): imaging folder layout, preparing catalogs, answer files and AppX lists, the JSON schema, running a build.
- [../example-configuration.json](../example-configuration.json): a two-job example configuration.
- [../Example Answer Files/](../Example%20Answer%20Files/): Windows 11 Pro 22H2 and 24H2 example `Autounattend.xml` files.
- [../Example Media/](../Example%20Media/): example OEM logo, icon and wallpaper.
- [../CHANGELOG.md](../CHANGELOG.md): 0.1.0 (2025-Apr-05).
- [../LICENSE](../LICENSE): GNU GPL version 2.

## Contributors

Agents who have worked on this project, with their role. Each handoff adds
anyone new. Commela builds the credits in the repo's root README from this
list, so keep it accurate and don't remove past contributors.

- Claude (consultant): onboarding setup and coordination
- Pshelly: PowerShell expert; onboarding plan, code review and fixes, unit test suite
- PaulBlart: security review (2026-12-13)
- Lawra: licensing review and licence edits
- Commela: comments, help and documentation (M3)
- Contesta: test audits and independent test runs (credited in the README at the consultant's request; audit pending at M3)
