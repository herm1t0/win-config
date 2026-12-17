# win-config

The personal bootstrap that returns a freshly reinstalled Windows machine to its configured state.

## Language

**Setup run**:
A single execution of win-config that ensures the **Application list** and the **Git identity** on a machine.
_Avoid_: install, provisioning, deploy

**Pinned release**:
A tagged win-config revision that the documented launch command executes instead of the moving tip of the repository.
_Avoid_: latest, version

**Application**:
A program that the machine should have after a **Setup run**.
_Avoid_: app, package

**Application list**:
The complete set of **Applications** that a **Setup run** ensures.
_Avoid_: manifest, package list

**Git identity**:
The user name and email that a **Setup run** records in the machine's global Git configuration.
_Avoid_: Git user, credentials

**System tweak**:
A Windows configuration change beyond the **Application list** and the **Git identity**; a **Setup run** never performs one.
_Avoid_: debloat, optimization, tweak
