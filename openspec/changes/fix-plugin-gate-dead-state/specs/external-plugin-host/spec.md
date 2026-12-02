## MODIFIED Requirements

### Requirement: Child lifetime and shutdown
The host SHALL keep child stdin open and write no bytes to it. Normal stop SHALL request the stock shutdown controller and force termination after a bounded grace period. For a first-party fixture wrapping stock serving with a stdin watcher, host SIGKILL SHALL cause child exit within a bounded deadline. This orphan guarantee SHALL NOT be claimed for plain stock plugins without the watcher.

#### Scenario: Host is killed
- **WHEN** a separate Dart host process is killed with SIGKILL after its stdin-watched Go plugin reports ready
- **THEN** an independent observer confirms beforehand that the plugin's parent is the directly launched host and confirms exit on that exact child's pidfd by the deadline
- **AND** the child's `/proc` entry is absent or reports the same identity in state `Z` (zombie) or `X` (dead)
- **AND** the observer finds a flushed stdin-EOF exit-cause marker and has not sent a teardown signal before the assertion

#### Scenario: Exit evidence does not confirm the exact child
- **WHEN** the observer evaluates the final exit evidence without a pidfd exit signal, or the final `/proc` entry reports a different identity or a state other than `Z` or `X`
- **THEN** the observer fails the host-death proof and reports the poll result, state and identity
- **AND** the observer sends no teardown signal to the child before detecting the failure

#### Scenario: Shutdown does not cooperate
- **WHEN** a child ignores or cannot receive the shutdown RPC
- **THEN** the host terminates its own child after the grace period, reports the forced stop, and reaps it without touching unrelated processes
