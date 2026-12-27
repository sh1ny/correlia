# Forced hangs

Run on 2026-12-27 in WSL Ubuntu 24.04 with Chrome for Testing 159.0.8154.112 and an image built from this branch. The code had D2, D3 and D4 but not yet the wait for "Live". Each run used one temporary edit, which was undone afterwards. The command is in `tasks.md`.

| Forced hang | Error | Test failed at | Run ended at | Helper or Chrome left |
|---|---|---|---|---|
| 150 ms between measuring and clicking | `No reply within two minutes: press Sign out /rpc/serverpod_auth_core.status/signOutDevice` | 2:23 | 2:32 | none |
| The setup token typed into a field that does not exist | `No reply within two minutes: type No such field` | 2:38 | 2:41 | none |
| The same, with a `close` listener that never exits | `No reply within two minutes: type No such field` | 2:38 | 2:51 | none |

- In every run this error was the first and only one. The teardown added none.
- The third run took 10 seconds longer to end after its failure than the second. A process watch showed the helper and 14 Chrome processes until then, and none after the session kill.
- A search of the two logs with the token found no 43-character token and no six-digit code.
- `pgrep` ran two seconds after each run and found no helper and no Chrome.
