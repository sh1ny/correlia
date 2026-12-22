# Spec Delta

## ADDED Requirements

### Requirement: Private mail settings
Correlia SHALL use only installer settings for sign-in mail. Setting any of `CORRELIA_SMTP_HOST`, `CORRELIA_SMTP_USERNAME` or `CORRELIA_SMTP_PASSWORD_FILE` SHALL require all three plus `CORRELIA_SMTP_PORT` and `CORRELIA_SMTP_SENDER`. Correlia SHALL read the password only from the private file at startup. Invalid settings SHALL disable only mail, never select another destination.

#### Scenario: E12 Local catcher
- **WHEN** only the port and sender are set and the development or demo catcher accepts plain mail
- **THEN** the code reaches that port on `127.0.0.1` without a login, including with sender `correlia@localhost`
- **AND** if the catcher advertises STARTTLS, Correlia refuses delivery as before

#### Scenario: E13 Private password
- **WHEN** the server starts with all five settings and a readable regular file owned by the process user with mode 0600 or stricter
- **THEN** it uses the one nonempty password line, excluding an optional final line ending, and picks up a replacement only after restart

#### Scenario: E14 Invalid settings
- **WHEN** a required value is missing, empty or invalid, or the password file is unreadable, a final symlink, not regular, wrongly owned, too permissive, over 4096 bytes including the line ending, empty or multiline
- **THEN** the server starts without sending mail even if a catcher is listening, and one startup diagnostic names the faulty setting without its value

### Requirement: Authenticated submission
For both ordinary sign-in and first-admin codes, Correlia SHALL connect directly to the configured host. It SHALL use TLS from the start on port 465 and require STARTTLS on every other port. It SHALL verify the certificate chain and configured host name before sending credentials, and require successful authentication before sending the envelope or message. No failure SHALL trigger a plaintext or local retry.

#### Scenario: E15 Submit a code
- **WHEN** the configured server accepts a login over verified TLS on 465 or after STARTTLS on 587 or a custom port
- **THEN** it receives one message from the configured sender for the admitted address with the matching six-digit code, only after login succeeds

#### Scenario: E16 No trusted channel
- **WHEN** the server omits or rejects STARTTLS, fails the handshake, presents an untrusted certificate or presents one for another host
- **THEN** Correlia sends no credentials, envelope or message

#### Scenario: E17 No successful login
- **WHEN** the encrypted server omits supported password authentication or refuses the login
- **THEN** Correlia sends neither an envelope nor a message even if that server would accept anonymous mail

### Requirement: Delivery wait and privacy
Correlia SHALL stop waiting for a remote send after 15 seconds. Mail failures SHALL produce only a fixed diagnostic category and preserve the ordinary request reply. Correlia SHALL keep addresses, codes, login details, message text and server replies out of its delivery logs and errors, including after the wait ends.

#### Scenario: E18 Timely delivery
- **WHEN** the mail server accepts the message within the wait and the request commits
- **THEN** the matching code can sign the person in under the existing code limits and no delivery failure appears

#### Scenario: E19 Timeout and late completion
- **WHEN** a remote send is still pending at the limit
- **THEN** the request stops waiting, reports the existing timeout category to the operator and rolls back the new code request
- **AND** a later success cannot commit that request or extend a code's life, and a later error causes no unhandled exception or second diagnostic

#### Scenario: E20 Private failure
- **WHEN** a server refuses mail and echoes private values in its reply
- **THEN** the ordinary caller gets the same status and body as an unknown address, no session starts, and the operator sees the failure category without the echoed values
