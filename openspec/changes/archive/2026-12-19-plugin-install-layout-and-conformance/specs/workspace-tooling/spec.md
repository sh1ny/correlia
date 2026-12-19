## ADDED Requirements

### Requirement: Demo plugin directory trust

The enrichment demo SHALL keep the plugins it builds inside its own run directory. Before it reserves
a run or sweeps earlier runs, it SHALL check that every existing directory from `/` through the
checkout and the demo catalog is owned by root or the developer's user and not writable by group or
others, and stop naming the first unsafe directory, changing nothing.

#### Scenario: Group-writable runtime directory beside a retained run
- **WHEN** `.serverpod` is group-writable and the catalog holds a retained earlier run
- **THEN** the demo stops naming `.serverpod` and saying to remove its group and other write bits, and the catalog, its locks and the retained run are unchanged

#### Scenario: Demo plugins removed with their run
- **WHEN** a demo run completes, or a killed run is later swept
- **THEN** the plugins it built are removed with its run directory
