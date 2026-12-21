# Spec Delta

## MODIFIED Requirements

### Requirement: Validated plugin output definitions

Bootstrap SHALL accept outputs of kind `webhook` or `plugin`. A plugin output SHALL name:
- in format 1 and 2, an executable in the plugin directory and its SHA-256; in format 3, an installed
  plugin name and version, with no SHA-256;
- a bounded JSON config object;
- secret references resolvable from the secret store or the import file, stored in the public definition only as commitments.

Publication of a format 3 plugin output SHALL copy every platform checksum of that name and version from
the lockfile into the stored definition, and SHALL fail when the lockfile has no entry with a checksum
for this machine's platform.

An invalid definition SHALL fail activation with a field error and leave the active snapshot unchanged.

#### Scenario: Plugin output activates
- **WHEN** bootstrap defines a plugin output with a valid name, digest, config and resolvable secret reference, and a source routes to it
- **THEN** the snapshot activates, its stored definition holds the secret commitment but no secret value, and new intents for that output pin the definition

#### Scenario: Invalid plugin output
- **WHEN** a plugin output has an unknown kind, a path outside the plugin directory, a malformed digest, a config above its size bound or an unresolvable secret reference
- **THEN** activation fails with a field error naming that output field, and the previously active snapshot and routes stay unchanged

#### Scenario: Versioned plugin output activates
- **WHEN** a format 3 config names `output-nats` version `1.0.0`, and the lockfile holds that version with `linux_amd64` and `linux_arm64` checksums on a `linux_amd64` host
- **THEN** the snapshot activates, and its stored definition holds the name, the version and both checksums

#### Scenario: Version not installed
- **WHEN** a format 3 config names a plugin version that has no lockfile entry, or whose entry has no checksum for this machine's platform
- **THEN** activation fails with a field error naming that output's `version`, and the previously active snapshot stays unchanged

#### Scenario: Format 3 output with a sha256
- **WHEN** a format 3 plugin output carries a `sha256` key
- **THEN** activation fails with the field error `unknown_field` naming that output, and the previously active snapshot stays unchanged

#### Scenario: Format 3 keeps every format 2 feature
- **WHEN** a format 3 config uses namespaces, mappings, a matcher, correlation rules, incident outputs and pipeline operations exactly as a valid format 2 config does
- **THEN** it activates with the same parsed sources, routes and rules, and a source naming an undeclared namespace fails with `namespace_undeclared` as in format 2

#### Scenario: Format 2 configuration unchanged
- **WHEN** a format 2 configuration that activated before this change is published again unchanged
- **THEN** it keeps the same snapshot ID and revision, and its plugin outputs still pin their own `sha256`
