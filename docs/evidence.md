# Evidence

A task is done when its evidence is in the pull request, not when its steps are finished.

| Change | Evidence | Usable from |
| --- | --- | --- |
| Any | The end of the `sh tools/gate.sh` output | Now |
| Bug fix | A test that fails before the fix and passes after it | Now |
| Event decoding | A new recorded payload in `fixtures/`, and the property test | Step 3 |
| Connection or reconnect | The scripted session test, plus `chatlog` output from a real channel across a cut connection | Step 3 |
| Login or tokens | The restart and refresh tests. Never paste a token, even an expired one. | Step 1 |
| Helix or EventSub | Output from a run against the twitch-cli mock server | Steps 2 and 3 |

Three rules go with it:

- **The verifier is not the writer.** CI always runs the gate from a clean clone. For steps 1, 3 and 4 of the build order, a second agent repeats the live check from the pull request text alone.
- **Corrections go down a layer.** Said twice means it becomes a type, a test or a line in the gate.
- **You review evidence and design.** An agent may merge under policy only after step 3 has shipped and the gate has proved reliable.
