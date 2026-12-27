# Runs after the fix

Run one after another on 2026-12-27 in WSL Ubuntu 24.04, with Chrome for Testing 159.0.8154.112 and an image built from this branch. The command is in `tasks.md`. The time covers the whole command.

Before the fix, 7 of 19 unforced runs hung at the first "Sign out" ([issue 183](https://github.com/sh1ny/correlia/issues/183)). With the 150 ms delay and without the wait for "Live", the test also hung in this build (`forced-hangs.md`).

After the fix, no run hung: 3 of 3 passed with the delay and 15 of 15 passed without it.

| Run | Result | Time |
|---|---|---|
| With the 150 ms delay, 1 | passed | 49 s |
| With the 150 ms delay, 2 | passed | 48 s |
| With the 150 ms delay, 3 | passed | 43 s |
| Without the delay, 1 | passed | 39 s |
| Without the delay, 2 | passed | 40 s |
| Without the delay, 3 | passed | 46 s |
| Without the delay, 4 | passed | 42 s |
| Without the delay, 5 | passed | 41 s |
| Without the delay, 6 | passed | 39 s |
| Without the delay, 7 | passed | 44 s |
| Without the delay, 8 | passed | 40 s |
| Without the delay, 9 | passed | 41 s |
| Without the delay, 10 | passed | 49 s |
| Without the delay, 11 | passed | 45 s |
| Without the delay, 12 | passed | 50 s |
| Without the delay, 13 | passed | 50 s |
| Without the delay, 14 | passed | 44 s |
| Without the delay, 15 | passed | 43 s |

After the last run, no helper and no Chrome process was left.
