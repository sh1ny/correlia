# plugin-protocol-conformance Specification

## Purpose

Defines the protocol conformance suite: the checks a plugin executable must pass to show that it speaks
the part of `correlia.plugin.v1` that 1.0 freezes, and how the suite is run against first-party plugins.

## Requirements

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
- **WHEN** a plugin writes another line to stdout after its handshake line, either straight to its stdout pipe or through the forwarded stdio stream while it stays alive until the suite has received that line
- **THEN** the handshake check fails with `extra stdout after handshake`

### Requirement: Wrong cookie check

Started with an environment that differs from a valid launch only in the cookie value, and with stdin
kept open, the plugin SHALL exit on its own, not by a signal, with a code other than 0, 97, 126 and 127
(reserved for launch failures), and write no byte to stdout. The suite SHALL observe stdout from its
first byte and judge after the exit and both pipes' end, under a guard started with the process. An
observed handshake fails first.

#### Scenario: Wrong cookie
- **WHEN** the suite starts the plugin with a valid launch environment except for a wrong cookie value
- **THEN** the check passes only if the plugin exits on its own with a non-zero code and its stdout is empty

#### Scenario: Partial line on stdout
- **WHEN** a plugin started with a wrong cookie writes `bad` without a newline to stdout and exits with code 1
- **THEN** the wrong cookie check fails and names the stdout bytes' count, not their text

#### Scenario: Wrong-cookie plugin exits at once
- **WHEN** a plugin exits at once on the wrong cookie, right after its launch gate opens
- **THEN** the check passes from the observed non-zero exit and drained pipes, and nothing is signalled

#### Scenario: Kill handle taken before the plugin runs
- **WHEN** the session launches a plugin
- **THEN** the session holds the plugin's kill handle before the plugin's executable starts, as the recorded order of the handle, the gate release and the plugin's first byte shows

#### Scenario: Kill handle cannot be taken
- **WHEN** opening the kill handle fails while the launch is held at its gate
- **THEN** the plugin never runs, the gate exits by itself, the session's setup fails with `kill handle not established`, and no process is signalled

#### Scenario: Executable that cannot be run
- **WHEN** the wrong cookie check runs a verified executable whose first line names an interpreter that does not exist
- **THEN** the check fails with `launch failed` and does not pass as a rejected cookie

#### Scenario: Launch gate closed without authorization
- **WHEN** the writer of a gated child's stdin is closed before it authorizes the launch
- **THEN** the child exits 97 without running its target

#### Scenario: Test process dies before a launch is authorized
- **WHEN** a launcher process starts a gated child and dies before authorizing it, under a probe that adopts and reaps the child
- **THEN** the probe reports that the child exited 97, and the target never ran

#### Scenario: Plugin crashes on stdin close
- **WHEN** a ready plugin kills itself with a signal when its stdin reaches end of file
- **THEN** the lifecycle check fails with `crashed after stdin close` after the plugin was reaped

#### Scenario: Uncooperative fixture outlives an authorized launch's parent
- **WHEN** a launcher authorizes a fixture that stalls before its handshake and ignores stdin, and the launcher dies, under a probe that adopts and reaps the fixture
- **THEN** the probe reports that the fixture exited 98 when its lease ended

#### Scenario: Launcher dies after authorizing an uncooperative fixture
- **WHEN** a launcher authorizes a fixture that ignores stdin and dies, once while the fixture is held at a probe-owned barrier before its lease connect, released only after the launcher's exit was observed, and once after the fixture's connection was accepted
- **THEN** the adopted fixture exits 98 in both cases, reporting a failed connect in the first and an ended lease in the second, and it never enters its uncooperative stage in the first

#### Scenario: Stream setup held when its launcher dies
- **WHEN** a launcher holds `natsdev stream` at its setup barrier and dies before releasing it
- **THEN** the stream child exits without creating the stream

#### Scenario: Plugin crashes on the wrong cookie
- **WHEN** a plugin kills itself with a signal on the wrong cookie before writing anything
- **THEN** the check fails with `crashed on wrong cookie`

#### Scenario: Plugin closes stdout and stays alive
- **WHEN** a plugin started with a wrong cookie closes its stdout without a handshake and does not exit, and the check's guard ends
- **THEN** the wrong cookie check fails with `no exit on wrong cookie`, and the suite kills the process and observes its exit

#### Scenario: Plugin stays alive with stdout open
- **WHEN** a plugin started with a wrong cookie keeps its stdout open and does not exit, either writing nothing or writing a line without its newline, and the check's guard ends
- **THEN** the wrong cookie check fails, with `no exit on wrong cookie` when it wrote nothing and naming the stdout byte count otherwise, and the suite kills the process and observes its exit

#### Scenario: Plugin ignores the cookie
- **WHEN** a plugin started with a wrong cookie value completes its handshake anyway
- **THEN** the suite closes the plugin's stdin as soon as it sees the handshake line, without waiting for the check's guard, and the wrong cookie check fails with `handshake despite wrong cookie` once the exit is observed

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

#### Scenario: Secret in an overwritten answer field
- **WHEN** a `CheckHealth` answer encodes `reason` twice with the canary in the first occurrence, or a `Configure` answer encodes a `configuration_info` key twice with the canary in the earlier value
- **THEN** the secret check fails naming the call and `encoded answer`, without quoting the value

#### Scenario: Secret in the handshake line
- **WHEN** a plugin writes the profile secret inside its handshake line
- **THEN** the secret check fails naming the handshake line, and the report holds no secret bytes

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

#### Scenario: Oversized forwarded frame while configuring
- **WHEN** the session's channel rejects an oversized frame on the forwarded stdio stream while the `Configure` answer is awaited
- **THEN** the output check fails naming the forwarded stdio stream, and the configuration check does not report the 64 KiB bound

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

The plugin SHALL answer each batch once, while the request stream is still open, with a sequence the
suite sent and one known outcome per event id of that batch, and SHALL complete the `Deliver` call once
the host half-closes it, with every batch answered. The suite awaits each answer with the stream
open, then half-closes and reads until the call completes. An acknowledged outcome SHALL carry an empty error class, and a rejected or
retryable one a class matching `^[a-z][a-z0-9_]{0,63}$`.

#### Scenario: Outcome with an invalid class
- **WHEN** a plugin answers a rejected event with the class `Bad-Class`
- **THEN** the error class check fails and names the event

#### Scenario: Deliver call not completed
- **WHEN** a plugin keeps its `Deliver` call open after the suite half-closes it, and the check's wait is ended only after the plugin has reported seeing the half-close
- **THEN** the delivery check fails with `no Deliver completion after half-close`, separately from the lifecycle check

#### Scenario: Answers held until the stream ends
- **WHEN** the fixture in mode `answer-on-eof` receives the batch, writes its marker file and withholds the answer until its request stream ends, and the answer wait is ended only after that marker appears
- **THEN** the delivery check fails with `no answer while the stream is open`, before the session half-closes the stream

#### Scenario: Deliver completed with a batch unanswered
- **WHEN** the fixture in mode `end-without-answer` completes its answer stream right after receiving the first batch, without answering it
- **THEN** the delivery check fails with `Deliver completed before half-close`, naming the unanswered sequence

#### Scenario: Deliver completed after one answer
- **WHEN** the fixture in mode `end-after-answer` answers the first batch correctly and then completes the call
- **THEN** the delivery check fails with `Deliver completed before half-close`, whether the end arrives before or after the session sends the second batch

#### Scenario: Frame failures on two streams
- **WHEN** the session's channel rejects a frame on the `Deliver` stream and then on the forwarded stdio stream, or in the other order
- **THEN** in both orders the delivery check names the `Deliver` failure and the output check names the forwarded stdio failure, each with its own reason

#### Scenario: Broken batch answers
- **WHEN** the suite runs the delivery check against the fixture in each of the modes `missing`, `unknown`, `duplicate` and `repeated-sequence`, where `duplicate` keeps the answer's result count and repeats one event id in place of another
- **THEN** the delivery check fails in each mode and names the rule that mode breaks, and for `duplicate` that rule is the repeated event id

### Requirement: Lifecycle checks

The suite SHALL check that a ready plugin exits on its own with code 0 after its stdin reaches end of
file, not by a signal, with no shutdown request and no signal from the suite, and that each non-empty stderr line, on the stderr pipe,
including lines before the handshake, or the forwarded stdio stream, is one JSON object.

#### Scenario: Exit on stdin close
- **WHEN** the suite closes a ready plugin's stdin and sends nothing else
- **THEN** the lifecycle check passes once the process's own exit is observed, and records its exit code

#### Scenario: Plugin ignores stdin close
- **WHEN** a plugin that does not watch stdin has its stdin closed, and the check's wait for its exit ends
- **THEN** the lifecycle check fails with `no exit after stdin close`, and the suite kills the process with SIGKILL, without asking its controller to shut down, and observes that exit before the test ends

#### Scenario: Exit before stdin close
- **WHEN** a ready plugin answers its health call and, only after the suite has received that answer, exits before the suite closes its stdin
- **THEN** the lifecycle check fails with `exit before stdin close`, and the negative test holds the stdin close until the exit has been observed, so the result does not depend on scheduling

#### Scenario: Plain text on stderr
- **WHEN** a plugin writes a line that is not a JSON object to stderr after its handshake
- **THEN** the log format check fails and names the line's position, not its text

#### Scenario: Plain text on stderr before the handshake
- **WHEN** a plugin writes a line that is not a JSON object to stderr before its handshake line and then completes the handshake
- **THEN** the log format check fails and names the line's position, and the line is also scanned for secret bytes

### Requirement: Complete output observation

A check that reads output SHALL decide only after the session's shutdown boundary (the stdin close, or
the controller request in the controller session), the plugin's own exit and the end of both pipes and
the forwarded stream, with nothing closed or cancelled before. A forwarded stream error after the
boundary counts as its end, in either order with the exit; one before it fails. Forwarded bytes the plugin wrote but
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


### Requirement: Forwarded stdio decoding

The suite SHALL decode each forwarded stdio message as the stock envelope of a channel and a payload,
judge only the payload as stdout or stderr by its channel, and fail every check that reads output on a
malformed message or an unknown channel.

#### Scenario: Forwarded stdout and stderr told apart
- **WHEN** a plugin writes one JSON log line through the forwarded stderr channel and one line through the forwarded stdout channel
- **THEN** the log format rule accepts the stderr line, the no-stdout rule fails naming the forwarded stream, and no envelope bytes are counted as output

#### Scenario: Truncated frame before a transport error
- **WHEN** the forwarded stream delivers part of a frame and then fails with a transport error after the shutdown boundary
- **THEN** every check that reads output fails with `truncated frame` naming the forwarded stream, while a complete frame followed by the same error passes

#### Scenario: Malformed or unknown forwarded message
- **WHEN** a forwarded stdio message is truncated, or names channel 0 or a channel above 2
- **THEN** every check that reads output fails with `malformed forwarded stdio message` or `unknown forwarded stdio channel` naming the forwarded stream

### Requirement: Controller shutdown check

The suite SHALL send a ready plugin one controller shutdown request with its stdin still open, accept
an OK answer or a lost one (`UNAVAILABLE` or a closed connection), and pass only when the plugin then
exits on its own with code 0, not by a signal, before its stdin is closed.

#### Scenario: Exit on controller shutdown
- **WHEN** a stock plugin receives the controller shutdown request with its stdin open
- **THEN** the controller check passes once its exit with code 0 is observed, whether or not the answer arrived

#### Scenario: Exit before the controller request
- **WHEN** a plugin answers its health call and exits with code 0, and the suite holds the controller request until that exit has been observed
- **THEN** the controller check fails with `exit before controller shutdown`, and no controller request is sent

#### Scenario: Controller missing
- **WHEN** a plugin answers the controller shutdown request with `UNIMPLEMENTED` and keeps serving until its stdin closes
- **THEN** the controller check fails with `controller shutdown refused` naming the code, the suite closes stdin at once, observes the exit and drains the output, and the plugin received exactly one controller request

#### Scenario: Controller shutdown ends the forwarded stream first or last
- **WHEN** a stock plugin's controller session runs once with the forwarded stream's error held until the exit is observed, and once with the exit held until that error is observed
- **THEN** both runs give the same passing result, and the stream error counts as its end because it came after the controller request

#### Scenario: Controller ignored
- **WHEN** a plugin answers the controller shutdown request with OK and keeps running, and the check's wait for its exit ends
- **THEN** the controller check fails with `no exit after controller shutdown`, the suite kills the plugin with SIGKILL through its verified kill handle and observes that exit, and the plugin received exactly one controller request

### Requirement: Output held open after exit

A check that reads output SHALL fail with `output not drained after exit` when a pipe or the forwarded
stream is still open once its drain guard fires after the plugin's exit, and SHALL never count a
cancelled stream as observed.

#### Scenario: Output pipe held open after the plugin exits
- **WHEN** a plugin starts a descendant that inherits its stdout and stderr and then exits on stdin close, and the descendant keeps both pipes open
- **THEN** every check that reads output fails with `output not drained after exit`, the session releases its resources and reports, and it signals no process

### Requirement: Plugins without forwarded stdio

An `UNIMPLEMENTED` answer to the forwarded stdio call SHALL mean the plugin has no forwarded output,
not a failure; the output checks then judge its pipes alone.

#### Scenario: Plugin without forwarded stdio
- **WHEN** a plugin answers the forwarded stdio call with `UNIMPLEMENTED`, and another plugin's forwarded stream fails with a transport error before the stdin close
- **THEN** the first plugin's output checks judge its pipes alone and can pass, and the second plugin's checks that read output fail naming the forwarded stream

### Requirement: Output rules in every session

The output rules (no stdout after the handshake, one JSON object per stderr line, no secret bytes and
the output bound) SHALL apply to every session that completed a handshake, and a failure SHALL name the
check whose session saw it and the transport.

#### Scenario: Plain text written only while delivering
- **WHEN** a plugin writes a plain text stderr line only while answering a `Deliver` batch, and behaves in every other session
- **THEN** the log format rule fails naming the delivery check's session and the stderr pipe

#### Scenario: Violation before a failed start
- **WHEN** a plugin prints a handshake line naming a socket that does not exist and then writes a plain text stderr line
- **THEN** the check reports the failed start and also fails the log format rule naming that line's position, after the suite has closed stdin, observed the exit and both pipes' end

#### Scenario: Stalled handshake after a failed start
- **WHEN** a plugin stops itself before its handshake line, the handshake deadline is fired, and the session has closed stdin
- **THEN** the session kills the plugin through its verified kill handle when its exit guard is fired, and the check reports the failed start only after the SIGKILL exit and both pipes' end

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
- **THEN** the suite runs against `output-nats` at the version its entry names in a private layout the suite installs from `build/plugins/output-nats` for that run, with a local JetStream that requires the profile's long canary token, and every check passes, including the rejection of an event whose tenant is not a valid subject token and of a config with an unknown key

#### Scenario: Stream setup with a wrong token
- **WHEN** the suite's stream setup runs with a token the local JetStream does not accept
- **THEN** setup fails naming the setup step after the setup process's exit is observed, no plugin check runs, and no output of the suite contains the token

#### Scenario: Broker token kept out of process arguments
- **WHEN** the suite starts the local JetStream and its stream setup for a conformance run
- **THEN** while each child is held alive, its `/proc/<pid>/cmdline` is non-empty, names its subcommand and does not contain the profile's token

#### Scenario: Oversized request frame
- **WHEN** the suite's own `Configure` request is over the channel's request bound
- **THEN** the suite reports a profile error naming the request, and the configuration check does not report the 64 KiB answer bound

#### Scenario: Connection completed after the start deadline
- **WHEN** a plugin that writes a plain-text stderr line through the forwarded stream and stays alive until stdin closes has its connection attempt held until the start deadline has been fired, then released, once before and once after the session learns of the failed start, and the session closes stdin only after receiving that line
- **THEN** in both orders the log format check reports the plain-text stderr line the plugin wrote through that connection, and the session closes the connection only after the process exited and the forwarded stream ended

#### Scenario: Process start after its deadline
- **WHEN** the process start is held until after its acquisition deadline has been fired, then released
- **THEN** the check reports the start failure only after the late child's exit and both pipes' end are observed

#### Scenario: Plugin missing from the lockfile
- **WHEN** `mise run plugin:conformance` names a plugin version that has no lockfile entry for the host platform
- **THEN** the task exits non-zero naming that plugin and version, and runs no check

#### Scenario: Tampered plugin before conformance
- **WHEN** `mise run plugin:conformance` names a plugin version whose installed executable fails the lockfile check
- **THEN** the task exits non-zero naming the entry and its result, and starts no process

#### Scenario: Directory mode with a bind-mounted executable
- **WHEN** `mise run plugin:conformance` names a version whose platform directory is a bind mount of a leftover staging directory
- **THEN** the lockfile check fails naming the mount rule and that directory, and no session or process starts
