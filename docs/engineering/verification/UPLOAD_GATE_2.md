# Gate 1/2 upload

Date: 2026-10-04. User requested pushing current state, then explicitly confirmed destination/refs after the approval check rejected the first attempt. The rejected attempt did not upload anything. The subsequent atomic push exited 0, without force/history rewrite.

Destination: `git@github.com:Sking56/cfmoto-ios.git`. Previous remote main: `cd5d9a47aada71f211b0d8f73eff180dd89f87e5`. Command: `git push --atomic -u origin main codex/architecture-protocol-core codex/synthetic-projection refs/tags/mvp-gate-1 refs/tags/mvp-gate-2`.

`git ls-remote origin` read-back matched local refs:

| Ref | Verified remote revision |
|---|---|
| main | 817e8e7a3e0a1d533617625bab84345a9189caa8 |
| codex/architecture-protocol-core | 155dc22c466c9673f882c7576679e8c907c03647 |
| codex/synthetic-projection | d9135e1b339401d125d5b8301f7f7d7eab002932 |
| mvp-gate-1 tag object | 90ad17a50c47a31d477e32d34504c1f662061bb6 |
| mvp-gate-1 commit | 9aeb3f4000c4443d94a7361352809bbdf8028b91 |
| mvp-gate-2 tag object | 40800d215b94ea009c183d0912f38b6c88537173 |
| mvp-gate-2 commit | 817e8e7a3e0a1d533617625bab84345a9189caa8 |

Tracking was configured for main/two reviewed branches. Gate 0/research refs are unchanged. Only committed source/tests/docs were uploaded; ignored downloads/build results, credentials, untracked Xcode workspace and new capture work were not included. This record follows the uploaded revision. Hosted CI results remain unverified; upload does not expand [Gate 2](GATE_2_HOST.md) synthetic-only claims. The new `codex/capture-feasibility` branch remains local pending review/publication authorization.
