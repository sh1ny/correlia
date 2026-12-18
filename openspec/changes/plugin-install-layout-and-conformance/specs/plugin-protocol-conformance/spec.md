# Spec Delta

## Purpose

Defines the protocol conformance suite: the checks a plugin executable must pass to show that it speaks
the part of `correlia.plugin.v1` that 1.0 freezes, and how the suite is run against first-party plugins.

## ADDED Requirements

### Requirement: Conformance suite over the frozen protocol

The suite SHALL check one plugin executable against the handshake, `GetMetadata`, `Configure`,
`CheckHealth`, `Deliver` and the exit on stdin close, using a profile: the executable, its expected name
and version, a valid config with its secrets, a config to reject, events to deliver and one event to
reject. Each check SHALL report pass or fail with its rule, apply the production host's wire rules
before any sanitising, and never put a profile secret's bytes in a report.

#### Scenario: Conforming plugin passes
- **WHEN** the suite runs against a plugin that follows every checked rule
- **THEN** every check reports pass

#### Scenario: Non-conforming plugin fails the named check
- **WHEN** the suite runs against a plugin that omits one event's outcome from a batch answer
- **THEN** the `Deliver` per-event outcome check reports fail naming that rule, and the suite fails

### Requirement: Handshake and identification checks

The suite SHALL check that the plugin, started with Correlia's production cookie and application
protocol 1, writes exactly one handshake line for a Unix socket with AutoMTLS and serves the gRPC health
service `plugin`. It SHALL check that `GetMetadata` reports the profile's name and version, kind
`output`, and a config schema that is a JSON object, within the host's 64 KiB metadata bound.

#### Scenario: Metadata matches the installed version
- **WHEN** the suite runs against `output-nats` installed as version `1.0.0`
- **THEN** the identification check passes because `GetMetadata` reports name `output-nats` and version `1.0.0`

#### Scenario: Version drift
- **WHEN** the profile expects version `1.1.0` and the plugin reports `1.0.0`
- **THEN** the identification check fails and names both versions

#### Scenario: Second line on stdout
- **WHEN** a plugin writes another line to stdout after its handshake line, either straight to its stdout pipe or through the forwarded stdio stream
- **THEN** the handshake check fails with `extra stdout after handshake`

### Requirement: Wrong cookie check

Started with an environment that differs from a valid launch only in the cookie value, and with its
stdin kept open, the plugin SHALL exit on its own with a non-zero code and write no byte to stdout. The
suite SHALL observe stdout from its first byte and judge only after the exit and both pipes' end, under
a guard that starts with the process. An observed handshake fails first. This check does not use the
common shutdown.

#### Scenario: Wrong cookie
- **WHEN** the suite starts the plugin with a valid launch environment except for a wrong cookie value
- **THEN** the check passes only if the plugin exits on its own with a non-zero code and its stdout is empty

#### Scenario: Partial line on stdout
- **WHEN** a plugin started with a wrong cookie writes `bad` without a newline to stdout and exits with code 1
- **THEN** the wrong cookie check fails and names the stdout bytes' count, not their text

#### Scenario: Plugin closes stdout and stays alive
- **WHEN** a plugin started with a wrong cookie closes its stdout without a handshake and does not exit, and the check's guard ends
- **THEN** the wrong cookie check fails with `no exit on wrong cookie`, and the suite kills the process and observes its exit

#### Scenario: Plugin stays alive with stdout open
- **WHEN** a plugin started with a wrong cookie keeps its stdout open and does not exit, either writing nothing or writing a line without its newline, and the check's guard ends
- **THEN** the wrong cookie check fails, with `no exit on wrong cookie` when it wrote nothing and naming the stdout byte count otherwise, and the suite kills the process and observes its exit

#### Scenario: Plugin ignores the cookie
- **WHEN** a plugin started with a wrong cookie value completes its handshake anyway
- **THEN** the wrong cookie check fails with `handshake despite wrong cookie`, and the suite stops the process and observes its exit

### Requirement: Configuration checks

The suite SHALL check that the plugin accepts the valid config with non-zero delivery limits and
rejects the invalid config with field errors that name keys. It SHALL scan every raw answer field,
returned event ids included, and all received output, before any sanitising and across chunk
boundaries, for each profile secret's bytes. A report SHALL name places, never quote unchecked
plugin text.

#### Scenario: Valid and invalid config
- **WHEN** the suite configures the plugin with the profile's valid config, then a new instance with its invalid config
- **THEN** the first is accepted with non-zero delivery limits and the second is rejected with at least one field error naming a key

#### Scenario: Secret echoed in a rejection
- **WHEN** a plugin returns a secret's bytes as a field error's name and message
- **THEN** the secret check fails naming field error 1 by its position, and no part of the suite's report contains the secret bytes

#### Scenario: Secret in accepted information or a log line
- **WHEN** a plugin accepts its config with the secret as an information value, or writes the secret inside a valid JSON stderr line split across two writes
- **THEN** the secret check fails naming the information key or the line's position, and the report holds no secret bytes

### Requirement: Configure answer rules

Every `Configure` answer SHALL fit 64 KiB, checked first; only an oversized frame on that answer is a
64 KiB failure. An accepted answer SHALL carry no error class,
no field errors and positive delivery limits, and a rejected one no configuration information. An error class SHALL be empty or match
`^[a-z][a-z0-9_]{0,63}$`. Information SHALL have at most 8 entries, with keys matching that pattern and
values of at most 256 UTF-8 bytes.

#### Scenario: Invalid Configure answers
- **WHEN** the suite runs the configuration check against the fixture in each of the modes `accept-class`, `accept-fields`, `reject-info`, `reject-invalid-class`, `info-count`, `info-key`, `info-long-key`, `info-value` and `info-oversized`
- **THEN** the configuration check fails in each mode and names the rule that mode breaks, and for `info-oversized` that rule is the 64 KiB bound

#### Scenario: Malformed frame on another call
- **WHEN** the session's channel rejects a compressed or truncated frame while a `Deliver` call is open
- **THEN** the delivery check fails naming the `Deliver` call and the frame failure, not the 64 KiB bound

### Requirement: Health and delivery checks

The suite SHALL check that a configured plugin answers `CheckHealth` with serving and a reason of at
most 256 UTF-8 bytes before the profile's health deadline, and that the profile's must-reject event is rejected without changing its siblings'
outcomes. Each other event SHALL be acknowledged or retryable; which one is the plugin's choice.

#### Scenario: Mixed batch
- **WHEN** the suite delivers a batch holding the profile's events and one event it must reject
- **THEN** the must-reject event has a rejected outcome with a valid class, every other event is acknowledged or retryable, and the answer has the batch's sequence

#### Scenario: Plugin rejects the whole batch
- **WHEN** a plugin rejects every event of the batch with a valid class
- **THEN** the delivery check fails and names the first rejected event that the profile does not require to be rejected

#### Scenario: Health reason over the bound
- **WHEN** a plugin answers `CheckHealth` with serving and a reason of 100 three-byte characters
- **THEN** the health check fails and names the 256-byte reason bound

#### Scenario: Profile batch larger than the negotiated limits
- **WHEN** the plugin accepts its config with limits smaller than the profile's batch
- **THEN** the suite reports a profile error naming the limit, sends no batch, and does not report the plugin as non-conforming

#### Scenario: Health call left unanswered
- **WHEN** a plugin has received a `CheckHealth` call and does not answer it before the health deadline ends
- **THEN** the health check fails with `no health answer before the deadline`, and the suite stops the process and observes its exit

### Requirement: Delivery answer rules

The plugin SHALL answer each batch once, with a sequence the suite sent and one known outcome per event
id of that batch, and SHALL complete the `Deliver` call once the host half-closes it. The suite sends
batches within the negotiated limits, half-closes, and reads answers until the call completes, before
it closes stdin. An acknowledged outcome SHALL carry an empty error class, and a rejected or
retryable one a class matching `^[a-z][a-z0-9_]{0,63}$`.

#### Scenario: Outcome with an invalid class
- **WHEN** a plugin answers a rejected event with the class `Bad-Class`
- **THEN** the error class check fails and names the event

#### Scenario: Deliver call not completed
- **WHEN** a plugin keeps its `Deliver` call open after the suite half-closes it, and the check's wait ends
- **THEN** the delivery check fails with `no Deliver completion after half-close`, separately from the lifecycle check

#### Scenario: Broken batch answers
- **WHEN** the suite runs the delivery check against the fixture in each of the modes `missing`, `unknown`, `duplicate` and `repeated-sequence`, where `duplicate` keeps the answer's result count and repeats one event id in place of another
- **THEN** the delivery check fails in each mode and names the rule that mode breaks, and for `duplicate` that rule is the repeated event id

### Requirement: Lifecycle checks

The suite SHALL check that a ready plugin exits on its own after its stdin reaches end of file, with no
shutdown request and no signal from the suite, and that each non-empty stderr line written after the
handshake, on the stderr pipe or the forwarded stdio stream, is one JSON object.

#### Scenario: Exit on stdin close
- **WHEN** the suite closes a ready plugin's stdin and sends nothing else
- **THEN** the lifecycle check passes once the process's own exit is observed, and records its exit code

#### Scenario: Plugin ignores stdin close
- **WHEN** a plugin that does not watch stdin has its stdin closed, and the check's wait for its exit ends
- **THEN** the lifecycle check fails with `no exit after stdin close`, and the suite kills the process and observes its exit

#### Scenario: Exit before stdin close
- **WHEN** a ready plugin answers its health call and exits before the suite closes its stdin
- **THEN** the lifecycle check fails with `exit before stdin close`, even though the exit is already observed when the suite closes stdin

#### Scenario: Plain text on stderr
- **WHEN** a plugin writes a line that is not a JSON object to stderr after its handshake
- **THEN** the log format check fails and names the line's position, not its text

### Requirement: Complete output observation

A check that reads output SHALL decide only after a stdin-only close, the plugin's own exit and the end
of both pipes and the forwarded stdio stream, with nothing closed or cancelled before. A forwarded
stream that ends with an error after the stdin close counts as ended, whichever of that error and the
exit the suite sees first; one before the stdin close fails. Forwarded bytes the plugin wrote but
never sent before it exited are outside the check.

#### Scenario: Violation written just before exit
- **WHEN** a plugin writes a plain text stderr line to its stderr pipe and exits at once when its stdin closes
- **THEN** the log format check fails and names the pipe and the line's position

#### Scenario: Forwarded violation
- **WHEN** a plugin writes a plain text line through the forwarded stdio stream, and the suite has received it before it closes stdin
- **THEN** the log format check fails and names the forwarded stream and the line's position

#### Scenario: Stream error and exit in either order
- **WHEN** a conforming plugin exits on stdin close, and the suite sees its forwarded stream's error before its exit in one run and after it in another
- **THEN** every check that reads output gives the same result in both runs


### Requirement: Output bound

A session SHALL keep at most 1 MiB of stdout and 1 MiB of stderr, each counted across both transports,
and a check that reads output SHALL fail with `output over bound` past that.

#### Scenario: Output past the bound
- **WHEN** a plugin writes more than 1 MiB to stderr after its handshake
- **THEN** the log format check fails with `output over bound`, and the suite keeps no more than 1 MiB of it

### Requirement: First-party plugins pass in CI

CI SHALL run the suite against every first-party external plugin, installed through `correlia-plugins
install` and read from the lockfile, in the `plugin` test tier. `mise run plugin:conformance` SHALL run
it against a given plugin directory, name and version.

#### Scenario: output-nats in CI
- **WHEN** the `plugin` tier runs in CI after `mise run plugins:build`
- **THEN** the suite runs against `output-nats` at the version its entry in `build/plugin-layout/` names, with a local JetStream that requires the profile's long canary token, and every check passes, including the rejection of an event whose tenant is not a valid subject token and of a config with an unknown key

#### Scenario: Plugin missing from the lockfile
- **WHEN** `mise run plugin:conformance` names a plugin version that has no lockfile entry for the host platform
- **THEN** the task exits non-zero naming that plugin and version, and runs no check

#### Scenario: Tampered plugin before conformance
- **WHEN** `mise run plugin:conformance` names a plugin version whose installed executable fails the lockfile check
- **THEN** the task exits non-zero naming the entry and its result, and starts no process
