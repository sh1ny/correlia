# Workspace tooling

## ADDED Requirements

### Requirement: Hosted systemd proof
`Linux verification` SHALL require the native folder from the checked source to run under the host service manager on Ubuntu 24.04 x86-64 and arm64. Keep the existing image and Compose proofs. Each job MUST use only its own dependencies and private files. No job may export a compiled server to another job or run systemd in a container.

#### Scenario: SD13 Two host runs
- **WHEN** both hosted jobs build and install from the extracted archive
- **THEN** each reports a separate successful systemd result only after startup, local socket and restriction checks, mailed sign-in, delivery, stop and restart pass on its own CPU

#### Scenario: SD14 Missing host proof
- **WHEN** either host proof fails, skips, is cancelled or lacks a successful receipt
- **THEN** the gate names the missing or failed proof and fails even if the image and Compose proofs passed
