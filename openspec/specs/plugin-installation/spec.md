# plugin-installation Specification

## Purpose

Defines how external plugins are installed on a Correlia host: the directory layout, the lockfile that
records each installed version's checksums, the commands that write and check them, and the checks the
server makes at startup.

## Requirements

### Requirement: Plugin install layout

An installed executable SHALL live at `<plugin dir>/_installed/<name>/<version>/<platform>/<name>`,
`<platform>` being `linux_amd64` or `linux_arm64`, beside any format 2 file at `<plugin dir>/<name>`.
Every directory from the plugin directory down to the executable SHALL be owned by the server's user
and not writable by group or others. The executable SHALL be executable by
its owner and at most 256 MiB.

#### Scenario: Two versions and a format 2 file side by side
- **WHEN** the flat format 2 file `output-nats` and `output-nats` versions `1.0.0` and `1.1.0` for `linux_amd64` are installed in one plugin directory
- **THEN** the directory holds `output-nats`, `_installed/output-nats/1.0.0/linux_amd64/output-nats` and `_installed/output-nats/1.1.0/linux_amd64/output-nats`, and the lockfile has one entry for each version

#### Scenario: Format 2 file named like the old lockfile name
- **WHEN** a format 2 output pins a flat plugin file named `correlia-plugins.lock.json`, and `_correlia-plugins.lock.json` holds a valid entry for `output-nats` `1.0.0`
- **THEN** startup reads only `_correlia-plugins.lock.json` as the lockfile, and the format 2 output launches from its flat file

#### Scenario: Unsafe directory or file in the layout
- **WHEN** an installed version's directory is group-writable, or its executable has mode 0600, or its executable is larger than 256 MiB
- **THEN** `correlia-plugins verify` reports that entry as `unsafe` and exits 1, and a launch of that version records `plugin_executable_rejected` and starts no process

### Requirement: Trusted parents of the plugin directory

Every directory from `/` down to the plugin directory SHALL be owned by root or the server's user and
not writable by group or others, checked at startup, install, verify and launch.

#### Scenario: Plugin directory under a directory others can write
- **WHEN** the plugin directory is `/srv/shared/plugins` and `/srv/shared` has mode 1777
- **THEN** startup fails with a bootstrap error naming `/srv/shared` before publication, and `correlia-plugins install` and `verify` exit 1 naming it and change nothing

#### Scenario: Unsafe parent with no lock file yet
- **WHEN** the plugin directory has no lock file, and a parent of the plugin directory is writable by group
- **THEN** install exits 1 naming that parent, and no lock file, staging directory or other file is created

### Requirement: No symbolic links in the layout

Nothing at or below `_installed`, nor the lockfile or the install lock file, SHALL be a symbolic link.
Install, verify, startup and launch SHALL treat one as unsafe and SHALL NOT follow it. Format 2 flat
files keep today's rule: a link may resolve only inside the plugin directory.

#### Scenario: Linked version directory
- **WHEN** `_installed/output-nats/1.0.0` is a symbolic link to another directory owned by the server's user that holds a matching executable
- **THEN** verify reports that entry as `unsafe` and exits 1, and opens nothing in the link's target

#### Scenario: Linked lockfile
- **WHEN** the lockfile is a symbolic link to a valid lockfile elsewhere
- **THEN** it is unsafe, and startup and verify fail naming the lockfile

### Requirement: Plugin lockfile format

The lockfile `_correlia-plugins.lock.json` SHALL be a JSON object `{"format":1,"plugins":[...]}`
with at most 256 entries. Each entry SHALL be
`{"name":<name>,"platforms":{<platform>:{"sha256":<64 lowercase hex>}},"protocol":"correlia.plugin.v1","version":<version>}`
with one or two platforms, and a (name, version) pair SHALL appear once. Anything else SHALL make the
lockfile malformed.

#### Scenario: Valid lockfile
- **WHEN** the lockfile holds `output-nats` `1.0.0` with SHA-256 values for `linux_amd64` and `linux_arm64` in canonical form
- **THEN** the server and `correlia-plugins verify` read both checksums for that version

#### Scenario: Malformed lockfile
- **WHEN** the lockfile repeats a (name, version) pair, has an unknown key, a checksum that is not 64 lowercase hex characters, an unknown platform, no platform or more than 256 entries
- **THEN** it is malformed, and the error names the lockfile and the failing field path without echoing its value

### Requirement: Unlocked lockfile readers

Startup, `verify` and directory-mode conformance SHALL validate the lockfile descriptor they opened and
SHALL NOT require it to match an earlier name lookup. Launch SHALL NOT open the lockfile: it validates
its opened executable against the pinned checksum.

#### Scenario: Lockfile replaced between lookup and open
- **WHEN** an install atomically replaces a valid lockfile with another valid generation after a reader's lookup and before its open
- **THEN** the reader accepts the complete new generation, and with no replacement it accepts the old one, never a mix of both

#### Scenario: Historical launch with no lockfile
- **WHEN** intents pinned to a format 3 definition are queued and the lockfile has been removed from the plugin directory
- **THEN** the launch checks the executable against the checksum in its pinned definition and starts it without opening any lockfile

### Requirement: Lockfile file safety

The lockfile SHALL be a regular file owned by the server's user and not writable by group or others,
checked without following links before anything opens it.

#### Scenario: Unsafe lockfile
- **WHEN** the lockfile is group-writable, owned by another user, or a named pipe
- **THEN** it is unsafe, the error names the lockfile, and nothing opens it

### Requirement: Lockfile names and versions

A lockfile name SHALL match `^[a-z0-9][a-z0-9._-]{0,63}$`. A version SHALL be a SemVer 2.0.0 version
without build metadata: `MAJOR.MINOR.PATCH` with no leading zeros, and an optional pre-release of
dot-separated identifiers, each non-empty, made of `[0-9A-Za-z-]`, and without a leading zero when it is
all digits. A version SHALL be at most 64 characters. Any other name or version SHALL make the lockfile
malformed and SHALL be refused by `correlia-plugins install`.

#### Scenario: Pre-release version
- **WHEN** an operator installs `output-nats` version `1.1.0-rc.1`
- **THEN** the install succeeds and the lockfile entry has that version

#### Scenario: Version outside the grammar
- **WHEN** an operator installs version `v1.0`, `01.0.0`, `1.0.0-01`, `1.0.0-..` or `1.0.0+build`
- **THEN** the command exits 64 naming `--version`, and changes nothing

### Requirement: Lockfile canonical bytes

A lockfile SHALL be in canonical form, so that one file has one meaning: keys sorted, entries sorted by
name and then by version text, no whitespace, one trailing newline, at most 64 KiB. A file that is not
byte for byte its canonical form, including one that repeats a JSON member name, SHALL be malformed.

#### Scenario: Install writes canonical bytes
- **WHEN** `correlia-plugins install` adds an entry
- **THEN** the lockfile it writes equals its own canonical form byte for byte

#### Scenario: Non-canonical file
- **WHEN** the lockfile repeats a JSON member name, has unsorted keys or entries, contains whitespace or is larger than 64 KiB
- **THEN** it is malformed, and the error names the lockfile

### Requirement: Install a plugin

`correlia-plugins install` SHALL install one (name, version) with all its platforms, given as
`--platform <platform>=<file>` pairs, with modes 0700, and add the whole entry to the lockfile. An entry
SHALL never change once written.

#### Scenario: First install
- **WHEN** an operator runs `correlia-plugins install --dir <plugin dir> --name output-nats --version 1.0.0 --platform linux_amd64=<file a> --platform linux_arm64=<file b>` on an empty plugin directory
- **THEN** both executables exist in the layout with mode 0700, the lockfile has one entry with both files' SHA-256 values, and the command exits 0

#### Scenario: Same version with different bytes or platforms
- **WHEN** `output-nats` `1.0.0` is installed and an operator installs that name and version again with a different file, an added platform or a missing platform
- **THEN** the command exits 1, names the entry, and leaves the installed executables and the lockfile byte for byte unchanged

#### Scenario: Install the same entry again
- **WHEN** an operator repeats an install with the same platforms and bytes, and every installed file is intact
- **THEN** the command exits 0, prints `unchanged`, and changes no executable and no lockfile byte

#### Scenario: Repair a damaged install
- **WHEN** the lockfile entry matches the given files, but one installed executable is missing and another has mode 0600, and its directories are owned by the server's user
- **THEN** the command writes the missing executable, sets both to mode 0700, prints `repaired`, exits 0, and leaves the lockfile unchanged

#### Scenario: Installed executable with other bytes
- **WHEN** the lockfile entry matches the given files, but the installed executable has other bytes
- **THEN** the command exits 1 naming that file and saying to remove it before repairing, and the file and the lockfile are unchanged

### Requirement: Install outcomes

The command SHALL print `installed` for a new entry, `unchanged` when nothing needed writing and
`repaired` when it wrote a missing executable or set an existing one's mode to 0700. It SHALL never
replace the bytes of an existing file in the layout, and SHALL replace the lockfile atomically, durably
and with mode 0600 only for a new entry.

#### Scenario: Leftover file at a new entry's path
- **WHEN** the lockfile has no entry for `output-nats` `1.0.0`, and `_installed/output-nats/1.0.0/linux_amd64/output-nats` exists with other bytes than the given file
- **THEN** the command exits 1 naming that path, and the file and the lockfile are unchanged

#### Scenario: Matching leftover file at a new entry's path
- **WHEN** the lockfile has no entry for `output-nats` `1.0.0`, and the executable at that entry's path has the given file's bytes and mode 0755
- **THEN** the command sets its mode to 0700, adds the entry, prints `installed` and exits 0

#### Scenario: Lockfile written under a permissive creation mask
- **WHEN** an install of a new entry runs with creation mask 0002
- **THEN** the new lockfile has mode 0600 and the next startup reads it

### Requirement: Existing executables in an entry's path

An existing executable at an entry's path that is owned by another user, writable by group or others,
or has more than one link SHALL be refused with exit 1, unchanged, for every outcome, because another
writer may still hold it open or a mode change would change another file. The operator stops the outputs that use it, removes it and repeats the install, which writes a new
file.

#### Scenario: Installed executable hard-linked outside the layout
- **WHEN** the lockfile entry matches the given files, and the installed executable has the right bytes and mode 0600 and a second name outside the plugin directory
- **THEN** the command exits 1 naming that file, and the file under both names keeps mode 0600 and its bytes

#### Scenario: Installed executable without owner read
- **WHEN** the lockfile entry matches the given files, and the installed executable is owned by the server's user with mode 0100
- **THEN** the command exits 1 naming that file and saying to restore owner read, and the file's mode and bytes are unchanged

#### Scenario: Group-writable installed executable
- **WHEN** the lockfile entry matches the given files, the installed executable has the right bytes and mode 0770, and another process holds it open for writing
- **THEN** the command exits 1 naming that file and saying to stop its outputs and remove it, and the file's mode and bytes are unchanged

### Requirement: Install safety and recovery

Before it changes or removes any file other than creating its lock file, the command SHALL check every
source, every destination and the resulting lockfile, and refuse with no change when one fails. `Staging recovery walk` states the one exception. A failure after it starts publishing SHALL change no
executable's bytes: it leaves published missing files, modes set to 0700 and, after the lockfile rename,
the new lockfile. A repeat of an interrupted or failed install SHALL complete it.

#### Scenario: Destination owned by another user
- **WHEN** a directory in the layout path is owned by another user
- **THEN** the command exits 1, names that directory, and changes nothing

#### Scenario: Second platform's destination unsafe
- **WHEN** a repair of `output-nats` `1.0.0` would write both platforms' missing executables, and the `linux_arm64` version directory is group-writable
- **THEN** the command exits 1 naming that directory, and the `linux_amd64` executable and the lockfile are byte for byte unchanged

#### Scenario: Symbolic link in the destination
- **WHEN** `_installed/output-nats` is a symbolic link to another directory owned by the server's user
- **THEN** the command exits 1 naming that path, and nothing in the link's target directory changes

#### Scenario: Install interrupted before the lockfile is replaced
- **WHEN** an install stops after writing an executable and before replacing the lockfile
- **THEN** the lockfile is the previous file, and repeating the same install completes the entry and removes the interrupted install's staging directory

#### Scenario: Install interrupted with a new lockfile staged
- **WHEN** an install stops after writing and syncing its new lockfile in its staging directory and before renaming it, and an operator then installs a different plugin
- **THEN** the second install removes the leftover staging directory, and the lockfile holds the previous entries and the new one

#### Scenario: Two platform directories that are one directory
- **WHEN** the `linux_arm64` platform directory of an entry being repaired is a bind mount of its `linux_amd64` platform directory, so both have one device and inode
- **THEN** the command exits 1 naming both directories, and no executable in either is replaced or changed

#### Scenario: Interrupted while publishing an executable
- **WHEN** an install is stopped right after one staged executable was moved into its platform directory, and the same install is repeated
- **THEN** that executable has one link, the repeat adopts it, removes the leftover staging directory and completes, and no executable is refused as multiply linked

#### Scenario: Plugin directory sync fails after the lockfile rename
- **WHEN** an install of a new entry fails at the plugin directory sync after renaming its new lockfile, and the install is repeated after the cause is fixed
- **THEN** the first run exits 1 naming the operation with the new lockfile visible and no executable's bytes changed, and the repeat prints `unchanged` and exits 0

#### Scenario: Mode repair fails part way
- **WHEN** a repair sets two platforms' executables to mode 0700, and the second mode change fails
- **THEN** the command exits 1 naming the second file and the operation, no executable's bytes changed, and repeating the install after the cause is fixed prints `repaired` and exits 0

#### Scenario: Bind mount inside a leftover staging directory
- **WHEN** a leftover staging directory holds a bind mount of `_installed/output-nats/1.0.0`, and an operator installs another plugin
- **THEN** the command exits 1 naming the mount point before it removes anything, and every `output-nats` `1.0.0` executable and the lockfile are unchanged

#### Scenario: Inaccessible bind mount inside a leftover staging directory
- **WHEN** a leftover staging directory holds a bind mount of a directory outside the layout that is owned by the server's user with mode 0000, and an operator installs a plugin
- **THEN** the command exits 1 naming the mount point before it removes anything, and the outside directory still has mode 0000

#### Scenario: Exposed leftover staging directory
- **WHEN** a leftover staging directory has mode 0777 and holds a directory owned by the server's user with mode 0000, and an operator installs a plugin
- **THEN** the command exits 1 naming the exposed directory, removes nothing, and the inner directory still has mode 0000

#### Scenario: Unsafe layout with a leftover staging directory
- **WHEN** an install's version directory is group-writable and a leftover staging directory from an interrupted install exists
- **THEN** the command exits 1 naming that version directory, and the leftover staging directory is still there

### Requirement: Leftover staging cleanup

Before it removes anything from a leftover staging tree, install SHALL walk that whole tree without
following links and refuse, with no removal, when a directory in it is on another mount than the plugin
directory. It SHALL remove a link in the tree as the link itself, never descending into or changing its
target.

#### Scenario: Link to an outside directory in a leftover staging tree
- **WHEN** a leftover staging directory holds a symbolic link to an outside directory owned by the server's user that holds files
- **THEN** the next install removes the link and the staging directory, and the outside directory and every file in it are unchanged

### Requirement: Staging recovery walk

Before the read-only checks have passed, the only change the command MAY make is the recovery walk of
a leftover staging directory restoring owner permissions on the staging root and its subdirectories,
each only after its own no-follow check shows the server's owner, no group or other write and the plugin
directory's mount. It SHALL
remove nothing and publish nothing until the walk has passed, and SHALL never remove anything through a
mount point.

#### Scenario: Owner bits restored before a refusal
- **WHEN** a leftover staging directory has a subdirectory without owner permissions, and a source is an alias of a file inside it
- **THEN** the command restores that subdirectory's owner permissions, refuses the source with exit 64, and removes and publishes nothing

#### Scenario: Staging root left without owner permissions
- **WHEN** an install was interrupted right after creating its staging directory under creation mask 0777, leaving the directory at mode 0000
- **THEN** the next install checks the directory without following links, restores its owner bits, walks and removes it, and completes

### Requirement: Install destinations on one mount

Every existing destination directory, existing executable and the lockfile SHALL be on the plugin
directory's mount, checked in preflight before any change, and install SHALL change the mode only of a
single-link executable on that mount.

#### Scenario: Platform directory on another mount
- **WHEN** a repair writes both platforms' missing executables, and the `linux_arm64` platform directory is a bind mount of another directory on the same filesystem
- **THEN** the command exits 1 naming that directory before it changes anything, and the `linux_amd64` executable keeps its mode and bytes

#### Scenario: Installed executable bind-mounted from another file
- **WHEN** an installed executable with the right bytes and mode 0600 is a file bind mount of a single-link file outside the plugin directory
- **THEN** the command exits 1 naming the executable before it changes anything, and the outside file keeps mode 0600

#### Scenario: Lockfile bind-mounted from another file
- **WHEN** `_correlia-plugins.lock.json` is a valid lockfile bind-mounted from a file outside the plugin directory, and an operator installs a new entry
- **THEN** the command exits 1 naming the lockfile before it creates a staging directory or publishes any executable

### Requirement: Install lock

The command SHALL hold an exclusive, non-blocking lock on a persistent lock file in the plugin
directory. It SHALL create an absent lock file with mode 0600, naming it only once that mode is set, and
never open an existing one for writing, change it or remove it. Before it is opened, the lock file SHALL
show one link, regular type, the server's owner, no group or other write and the plugin directory's mount.

#### Scenario: Linked lock file
- **WHEN** the plugin directory's install lock file is a symbolic link to a file elsewhere
- **THEN** the command exits 1 naming the lock file, and the link's target is unchanged

#### Scenario: Lock file hard-linked to an executable
- **WHEN** the lock file is a hard link to an installed executable with mode 0700
- **THEN** the command exits 1 naming the lock file, and the executable's mode and bytes are unchanged

#### Scenario: Lock file writable by its group
- **WHEN** the lock file is a regular file owned by the server's user with mode 0660
- **THEN** the command exits 1 naming the lock file, and the lock file's mode is still 0660

#### Scenario: Lock file created under a restrictive creation mask
- **WHEN** the first install in a plugin directory runs with creation mask 0177, and a second install with mask 0777 runs in another empty plugin directory
- **THEN** each lock file has mode 0600, each install completes with its executables at mode 0700, and a later install in each directory takes the lock

#### Scenario: Lock creation interrupted
- **WHEN** a first install under creation mask 0777 is stopped after preparing its lock file and before giving it the lock name, and the install is repeated
- **THEN** the plugin directory holds no file from the stopped install, and the repeat creates the lock file with mode 0600 and completes

#### Scenario: Two first installs create the lock at once
- **WHEN** two installs start on a plugin directory with no lock file, and both are held at a barrier after preparing their lock file and before naming it
- **THEN** with both installs then held at a second barrier after lock publication and before preflight, exactly one lock file exists with mode 0600 and one link, the plugin directory holds no other file from either install, and neither install has removed any file

#### Scenario: Second creator finds the lock held
- **WHEN** two installs race to create the lock file, and the install that takes the lock first is held at a barrier until the other has tried its non-blocking lock
- **THEN** the other exits 1 naming the held lock and changes nothing, and the first completes after release

#### Scenario: Source named like a lock-creation file
- **WHEN** an operator installs from a regular source file in the plugin directory named `._correlia-plugins.lockinit-abcdefghijklmnop`
- **THEN** the install completes and the source file is still there with its bytes

#### Scenario: Staging directory creation interrupted
- **WHEN** an install under creation mask 0777 is stopped right after creating its staging directory and before setting its mode, and the install is repeated
- **THEN** the repeat removes that leftover directory and completes

#### Scenario: Lock file created owner-only
- **WHEN** the first install in a plugin directory runs with creation mask 0000 and is held at a barrier just after creating the lock file
- **THEN** the lock file has mode 0600

#### Scenario: Lock file created under a default ACL
- **WHEN** the plugin directory has a default ACL that grants another user read and write, and the first install is held at a barrier just after creating the lock file
- **THEN** the lock file's ACL grants that user no access, and the lock file has mode 0600

#### Scenario: Lock file bind-mounted onto an executable
- **WHEN** the lock file is a bind mount of an installed executable of the entry
- **THEN** the command exits 1 naming the lock file without opening it, and the executable's mode and bytes are unchanged

#### Scenario: Two installs at once
- **WHEN** a second install starts on a plugin directory while the first holds its lock
- **THEN** the second exits 1 naming the held lock and changes nothing, and the first completes

#### Scenario: Lock held while sources are read
- **WHEN** a first install is held at a barrier after it has read and hashed its sources, and a second install starts
- **THEN** the second exits 1 naming the held lock, and once released the first completes

### Requirement: Install durability

Every success SHALL sync every executable of the entry, every directory on the entry's paths and the
plugin directory. A staged executable SHALL be synced before it becomes visible in the layout. A new
entry SHALL complete these syncs before the lockfile names it, and sync the plugin directory again after
the lockfile rename. A crash of the machine SHALL leave no executable in the layout whose bytes are not
durable.

#### Scenario: First install syncs before publishing
- **WHEN** an install of a new entry creates `_installed` and every directory below it
- **THEN** each directory on the entry's paths and the plugin directory are synced before the lockfile rename, and the plugin directory again after it

#### Scenario: Staged executable synced before it is visible
- **WHEN** an install of a new entry is held at a barrier just before its first executable appears at its layout path
- **THEN** the staged executable and its staging directories have already been synced, with mode 0700

#### Scenario: Mode-only repair is durable
- **WHEN** a repair only sets an existing executable's mode to 0700
- **THEN** the command syncs that executable after changing its mode and before it prints `repaired`

#### Scenario: Interrupted between a mode change and its sync
- **WHEN** a repair stops after setting an executable's mode to 0700 and before syncing it, and the repair is repeated
- **THEN** the repeat syncs that executable, although its mode is already 0700, before it prints `unchanged`

#### Scenario: Interrupted before the directory sync
- **WHEN** an install of a new entry stops after renaming an executable into place and before syncing its directories, and the same install is repeated
- **THEN** the repeat adopts the matching executable, syncs every directory on the entry's paths before it renames the lockfile, prints `installed` and exits 0

#### Scenario: Interrupted after the lockfile rename
- **WHEN** an install of a new entry stops after renaming the lockfile and before its final sync, and the same install is repeated
- **THEN** the repeat prints `unchanged`, exits 0, and syncs the entry's directories and the plugin directory before it exits

### Requirement: Install staging

No directory or file the command creates SHALL be open to another user at any point: the lock file is
created with mode 0600, and executables, new layout directories and the new lockfile are built inside an
owner-only staging directory in the plugin directory. Executables and layout directories SHALL be moved
into place without replacing an existing name; the new lockfile SHALL atomically replace the previous
one, when present. A copy SHALL stop at the size bound.

#### Scenario: Staging under a permissive creation mask
- **WHEN** an install of a new entry runs with creation mask 0000 and is held at a barrier after copying its executable
- **THEN** the staging directory has mode 0700, and the staged executable and every new layout directory are inside it

#### Scenario: Source changed without changing its length
- **WHEN** a source passes the preflight and its bytes are changed without changing its length at a barrier before staging
- **THEN** the command exits 1 naming that `--platform` value, and the lockfile and the layout are unchanged

#### Scenario: Source grows after the preflight
- **WHEN** a source at the size bound passes the preflight and is grown by one byte at a barrier before staging
- **THEN** the command exits 1 naming that `--platform` value, its copy stops at the bound, and the lockfile and the layout are unchanged

### Requirement: Source link expansion

While resolving a source, install SHALL expand at most 40 symbolic links in total, accept a source
reached through 40 or fewer links whose every directory passes the trust rule of `Install sources`, and
refuse a source that needs more as a usage error naming `too many symbolic links`.

#### Scenario: Source through forty links
- **WHEN** an operator names a source reached through a chain of 40 links, each in a trusted directory
- **THEN** the install succeeds and records the bytes of the file at the end of the chain

#### Scenario: Source through forty-one links
- **WHEN** an operator names a source reached through a chain of 41 links, each in a trusted directory
- **THEN** the command exits 64 naming that `--platform` value and `too many symbolic links`, changes nothing, and releases its lock

### Requirement: Install sources

A source SHALL be refused as a usage error, before any change except a first install's lock file and
restored owner bits of leftover staging directories, when it resolves to the lockfile, the lock file, a
staging path or `_installed`; has the device and inode of the lock file, a staging file or a destination
executable; or when it, or a directory its given path or a link passes through, is owned by another
user than the server's user or root, or is group- or other-writable.

#### Scenario: Source reached through a bind mount of an installed executable
- **WHEN** an installed executable with the entry's bytes and mode 0600 is bind-mounted at a trusted path outside the layout, and an operator repairs that entry naming the outside path as the source
- **THEN** the command exits 64 naming that `--platform` value, and the executable still has mode 0600 and its bytes

#### Scenario: Source link in a directory others can write
- **WHEN** an operator names a source through a symbolic link in a group-writable directory, and the link points to a valid file under trusted directories
- **THEN** the command exits 64 naming the group-writable directory, without opening the target or publishing an entry

#### Scenario: Source alias inside an inaccessible leftover staging directory
- **WHEN** a leftover staging directory with mode 0000 holds a file that an operator names as a source through an outside bind mount
- **THEN** the command exits 64 naming that `--platform` value, the source file still exists with its bytes, and the only change is the leftover directory's restored owner permissions

#### Scenario: Source path with a link cycle
- **WHEN** an operator names a source through links `a -> b` and `b -> a` in a trusted directory
- **THEN** the command exits 64 naming that `--platform` value and `too many symbolic links`, and releases its lock

#### Scenario: Unsafe source on a first install
- **WHEN** an operator's first install in an empty plugin directory names a source in a directory others can write
- **THEN** the command exits 64 naming that directory, and the plugin directory holds only the new lock file

#### Scenario: Source reached through a bind mount of a leftover staging directory
- **WHEN** a leftover staging directory is also bind-mounted outside the layout, and an operator names a file inside it through that outside path as a source
- **THEN** the command exits 64 naming that `--platform` value before it removes anything, and the source file still exists with its bytes

#### Scenario: Source inside a staging directory
- **WHEN** an operator passes as a source a file inside a leftover staging directory, or a symbolic link to one
- **THEN** the command exits 64 naming that `--platform` value, and the file is still there

#### Scenario: Source hard-linked to the lock file
- **WHEN** an operator passes as a source a hard link to the plugin directory's lock file under another name
- **THEN** the command exits 1 naming the lock file before it opens any source, and both names keep their mode and bytes

#### Scenario: Source with the lock file's identity
- **WHEN** the identity check reports that a source has the lock file's device and inode, as a bind mount would give
- **THEN** the command exits 64 naming that `--platform` value without opening it

#### Scenario: Source in a directory others can write
- **WHEN** an operator passes as a source a file in `/tmp` or in another directory writable by group or others
- **THEN** the command exits 64 naming that `--platform` value and the directory, without opening the source

### Requirement: Verify installed plugins

`correlia-plugins verify` SHALL check every lockfile entry for the host platform: the executable exists
in the layout, passes the ownership, mode and size checks, and its SHA-256 equals the lockfile's. It
SHALL print one line per entry (`ok`, `mismatch`, `missing` or `unsafe`), skip other platforms, and exit
0 only when every entry passes. Version directories no entry names SHALL be listed as `unreferenced`
without changing the exit code.

#### Scenario: Every entry passes
- **WHEN** every lockfile entry for the host platform has a matching, owner-only executable
- **THEN** verify prints `ok` for each and exits 0

#### Scenario: Tampered binary
- **WHEN** an installed executable's bytes are changed after install
- **THEN** verify prints `mismatch` with that entry's name, version and platform and exits 1, and prints neither checksum

#### Scenario: Missing executable
- **WHEN** a lockfile entry for the host platform has no executable at its layout path
- **THEN** verify prints `missing` for that entry and exits 1

#### Scenario: Unreferenced version directory
- **WHEN** every lockfile entry passes and `_installed/output-nats/0.9.0/` exists with no lockfile entry
- **THEN** verify prints `ok` for each entry and `unreferenced` for `output-nats` `0.9.0`, exits 0, and removes nothing

#### Scenario: Malformed lockfile
- **WHEN** verify runs on a plugin directory whose lockfile is malformed or missing
- **THEN** it prints the lockfile error and exits 1 without checking any entry

### Requirement: Lockfile at startup

At startup, before publication, a process SHALL read the lockfile: every role when the configuration has
a versioned plugin output, and roles that run plugins when it has any plugin output. A missing
`CORRELIA_PLUGIN_DIR` or lockfile when the lockfile is needed for a versioned output, or a malformed or
unsafe lockfile whenever it is read, SHALL stop startup with a config error and leave the active snapshot
unchanged. A checksum mismatch SHALL NOT stop startup.

#### Scenario: Missing lockfile
- **WHEN** a worker starts with a versioned plugin output configured and no lockfile in the plugin directory
- **THEN** startup fails with a config error naming `_correlia-plugins.lock.json` before the server accepts work, and the active snapshot is unchanged

#### Scenario: Malformed lockfile with only format 2 outputs
- **WHEN** a worker starts with only format 2 plugin outputs and a malformed lockfile in the plugin directory
- **THEN** startup fails with a config error naming `_correlia-plugins.lock.json`, and the active snapshot is unchanged

#### Scenario: Format 2 output without a lockfile
- **WHEN** a worker starts with only a format 2 plugin output pinned by its own `sha256` and no lockfile
- **THEN** startup completes and the output launches from its flat file as before

#### Scenario: API-only process with only the lockfile
- **WHEN** an API-only process starts with a versioned plugin output configured and a plugin directory that holds the lockfile and no executables
- **THEN** startup completes and publishes the same snapshot ID a worker with the same config and lockfile publishes

#### Scenario: API-only process without a plugin directory
- **WHEN** an API-only process starts with a versioned plugin output configured and no `CORRELIA_PLUGIN_DIR`
- **THEN** startup fails with a config error naming `CORRELIA_PLUGIN_DIR`, and the active snapshot is unchanged

#### Scenario: Hosts with different lockfiles
- **WHEN** a worker has published a format 3 config that sets no `expected_active_snapshot`, and a second process starts with the same config and revision but a lockfile whose entry for the referenced version has other checksums
- **THEN** the second process's startup fails with the existing snapshot activation conflict, and the active snapshot is unchanged

#### Scenario: Hosts differ only in unreferenced entries
- **WHEN** two processes start with the same format 3 config and revision, and their lockfiles differ only in an entry the config does not reference
- **THEN** both publish the same snapshot ID and both start

### Requirement: Checksum report after startup

After startup, a process that runs plugins and read the lockfile at startup SHALL check every entry of
that parsed lockfile for the host platform in the background, one entry at a time, and log each failing
entry by name, version, platform and result. A process that did not read the lockfile SHALL run no
report. The check SHALL start no further entry once the process begins shutting down, before any other
part stops. It SHALL NOT delay intake or other outputs.

#### Scenario: Tampered plugin at startup
- **WHEN** a worker starts with a configured `output-nats` `1.0.0` output whose installed executable no longer matches its checksum, and a webhook output with queued work
- **THEN** startup completes, a log line names `output-nats` `1.0.0` and its platform as `mismatch`, the plugin output's intents stay queued with `plugin_executable_rejected` and no new attempts, and the webhook intents are delivered

#### Scenario: Shutdown during the check
- **WHEN** the process begins shutting down while the background check is hashing an entry, and the relay's stop is held at a barrier
- **THEN** the check starts no further entry while the relay is held, and shutdown completes after the current entry

#### Scenario: No plugin output in the active config
- **WHEN** a worker starts with only a webhook output configured, and intents pinned to a historical `output-nats` `1.0.0` definition are queued
- **THEN** startup reads no lockfile and runs no report, and the `1.0.0` launch checks the executable against the checksum in its pinned definition
