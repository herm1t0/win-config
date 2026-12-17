# Scope and trust boundary

A **Setup run** executes only its own setup code: it ensures the **Application list** via winget and records the **Git identity**, and it performs no **System tweaks**. Applications themselves still come from their publishers through winget. Windows activation, Defender state, and the system tuning previously delegated to Microsoft Activation Scripts, defender-control, and WinUtil are out of scope — those steps ran unpinned third-party code with administrator rights and carried security and legal risks of their own. The documented launch command executes a **Pinned release** rather than the tip of `main`, so what runs is what was reviewed.

## Considered Options

- **Keep the tools, pinned by version and hash.** Rejected: pinning still means delegating administrator-level decisions to external code, and activation and Defender state were unwanted in the default flow regardless.
- **Keep them as separate opt-in scripts.** Not done now; they can return later as explicit, standalone actions without changing the default **Setup run**.
