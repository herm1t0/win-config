# Reproducible by composition, not by version

A **Setup run** is idempotent: it installs only **Applications** that are missing and never re-installs, upgrades, or downgrades one that is already present. **Applications** carry no version — winget supplies the latest stable version at run time — and an existing **Git identity** is preserved unless explicitly overridden. Reproducibility means the same **Application list** on a **Pinned release** of the setup logic, not identical package versions; version pinning was rejected because it goes stale quickly and blocks security fixes.

## Considered Options

- **Pin application versions in the list.** Rejected: bit-for-bit reproducibility matters less than receiving fixes on a personal machine, and pinned versions eventually disappear from winget.
- **Reinstall every application on every run.** Rejected: slow and needlessly destructive; reruns must be safe.
