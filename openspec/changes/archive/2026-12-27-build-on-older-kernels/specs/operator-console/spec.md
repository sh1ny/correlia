## ADDED Requirements

### Requirement: Identify the console without a development warning

The console SHALL omit the "Development only" label and describe Correlia in one sentence in the page and web app manifest. Other header controls, status and styling SHALL stay unchanged.

#### Scenario: BK3 Open a signed-in list

- **WHEN** a signed-in person opens the console at desktop or phone width, including enlarged text
- **THEN** the header shows Correlia and the connection state without a development warning or space reserved for one, and the account and sign-out controls remain accessible

#### Scenario: BK4 Read the packaged descriptions

- **WHEN** a browser loads the packaged page and its web app manifest
- **THEN** both descriptions say "Correlia collects monitoring alerts and groups related alerts into incidents."
