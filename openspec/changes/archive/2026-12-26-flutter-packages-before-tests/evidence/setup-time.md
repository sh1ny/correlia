# Time the added command costs (task 3.1)

- **Change run:** https://github.com/sh1ny/correlia/actions/runs/51922515616, started by hand at `1035fc53c41690995de490cc2d77ac57b5160979`. All eight runners passed "Prepare the Flutter SDK", and the run was then cancelled as planned.
- **`main` run at the base commit:** https://github.com/sh1ny/correlia/actions/runs/51908294497 at `a3e81e36c220efbb1f1ab9ec26c73ead338568cb`, attempt 2.

Times are in seconds, from the log timestamps. The added command runs from the last line of `flutter --version` to the end of the step.

| Runner | Added command | Whole step, this change | Whole step, `main` | `flutter --version` part, this change |
|---|---|---|---|---|
| Plugin tests | 17.1 | 38.7 | 15.6 | 21.5 |
| Real Chrome demo | 16.9 | 39.1 | 17.4 | 22.2 |
| Check gate | 16.8 | 38.6 | 19.0 | 21.7 |
| Fast server tests | 16.8 | 38.4 | 19.9 | 21.6 |
| End-to-end tests (shard 1) | 15.3 | 36.1 | 22.2 | 20.8 |
| Database tests | 13.9 | 32.1 | 20.3 | 18.2 |
| End-to-end tests (shard 0) | 10.9 | 25.6 | 12.5 | 14.7 |
| Icinga2 sender tests | 10.2 | 26.2 | 17.9 | 16.0 |

The largest added time is 17.1 s, in the plugin tests. The smallest is 10.2 s.

This is one run of each version. The `flutter --version` part alone also differs between the two runs, so the difference between the whole-step columns is not the cost of the added command. How much time later steps save because the packages are already resolved was not measured.
