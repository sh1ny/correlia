"""Linux file-descriptor and child-process operations for the Dart demo."""

import contextlib
import ctypes
import fcntl
import json
import os
import re
import secrets
import select
import selectors
import signal
import stat
import sys
import time

RUN = re.compile(r"[0-9a-f]{12}\Z")
ATTEMPT = re.compile(r"[a-z][a-z0-9-]{0,62}\Z")
RETIRED = ".retired-"
DIRECTORY = os.O_DIRECTORY | os.O_NOFOLLOW
FILE = os.O_NOFOLLOW | os.O_NONBLOCK
LOG_BYTES = 4 << 20
RECORD_BYTES = 4096
ATTEMPTS = 64
GUARD_REAP_SECONDS = 5  # The Dart runner's hard rescue also allows for signal and exit handoff.
UID = os.geteuid()


class Unsafe(Exception):
    pass


def identity(fd):
    info = os.fstat(fd)
    return [info.st_dev, info.st_ino]


def same_entry(parent, name, fd):
    entry = os.stat(name, dir_fd=parent, follow_symlinks=False)
    if identity(fd) != [entry.st_dev, entry.st_ino]:
        raise Unsafe(f"changed identity: {name}")


def directory(path, parent=None, *, create=False, private=True, ancestor=False):
    if create:
        try:
            os.mkdir(path, 0o700, dir_fd=parent)
        except FileExistsError:
            pass
    fd = os.open(path, os.O_RDONLY | DIRECTORY, dir_fd=parent)
    info = os.fstat(fd)
    # Build products being swept may inherit a collaborative umask. The
    # plugin's ancestors must not. The catalog and run roots are private.
    forbidden = 0o022 if ancestor else (0o077 if private else 0o002)
    if (info.st_uid != UID and not (ancestor and info.st_uid == 0)) or info.st_mode & forbidden:
        os.close(fd)
        raise Unsafe(f"not an owner-controlled directory: {path}")
    return fd


def regular(path, parent, flags=os.O_RDONLY):
    fd = os.open(path, flags | FILE, 0o600, dir_fd=parent)
    info = os.fstat(fd)
    if (
        info.st_uid != UID
        or info.st_mode & 0o077
        or info.st_nlink != 1
        or not stat.S_ISREG(info.st_mode)
    ):
        os.close(fd)
        raise Unsafe(f"not a private file: {path}")
    return fd


@contextlib.contextmanager
def closed(fd):
    try:
        yield fd
    finally:
        os.close(fd)


def read_record(fd):
    value = os.pread(fd, RECORD_BYTES + 1, 0)
    if not value:
        return None
    if len(value) > RECORD_BYTES or not value.endswith(b"\n"):
        raise Unsafe("incomplete ownership record")
    try:
        record = json.loads(value)
    except (UnicodeError, ValueError) as error:
        raise Unsafe("invalid ownership record") from error
    if not isinstance(record, dict):
        raise Unsafe("invalid ownership record")
    return record


def record_at(parent, name):
    with closed(regular(name, parent)) as fd:
        return read_record(fd)


def put_record(fd, value):
    data = json.dumps(value, separators=(",", ":")).encode() + b"\n"
    if len(data) > RECORD_BYTES or os.pwrite(fd, data, 0) != len(data):
        raise Unsafe("could not write ownership record")
    os.ftruncate(fd, len(data))
    os.fsync(fd)


def write_record(parent, name, value):
    with closed(regular(name, parent, os.O_WRONLY | os.O_CREAT | os.O_EXCL)) as fd:
        put_record(fd, value)
    os.fsync(parent)


def publish_record(parent, name, value):
    pending = f".{name}-{secrets.token_hex(4)}"
    write_record(parent, pending, value)
    rename_noreplace(parent, pending, name)
    os.fsync(parent)


def process_start_ticks(pid):
    with open(f"/proc/{pid}/stat", "rb") as info:
        return int(info.read().rsplit(b")", 1)[1].split()[19])


def flock(fd, operation, *, until=None):
    while True:
        try:
            fcntl.flock(fd, operation | fcntl.LOCK_NB)
            return True
        except BlockingIOError:
            if until is None or time.monotonic() >= until:
                return False
            time.sleep(min(0.02, max(0, until - time.monotonic())))


def present(fd, name):
    try:
        os.stat(name, dir_fd=fd, follow_symlinks=False)
        return True
    except FileNotFoundError:
        return False


def pg_process(pg):
    try:
        # Postgres creates this file, not the launcher. Allow its ordinary
        # mode; the parent directory and inode are already verified.
        with closed(os.open("postmaster.pid", os.O_RDONLY | FILE, dir_fd=pg)) as fd:
            info = os.fstat(fd)
            if not stat.S_ISREG(info.st_mode) or info.st_uid != UID:
                raise Unsafe("invalid private postmaster PID file")
            lines = os.pread(fd, RECORD_BYTES, 0).split(b"\n", 1)
    except FileNotFoundError:
        return False
    if len(lines) < 2 or not re.fullmatch(rb"[1-9][0-9]{0,9}", lines[0]):
        raise Unsafe("invalid private postmaster PID file")
    try:
        os.stat(f"/proc/{int(lines[0])}")
        return True
    except FileNotFoundError:
        return False


def prove_stop(root, pg, run_state, *, server_only=False):
    with closed(directory("attempts", root)) as attempts:
        with os.scandir(attempts) as records:
            for i, record in enumerate(records):
                if i >= 5 * ATTEMPTS:
                    raise Unsafe("too many launch records")
                name, dot, suffix = record.name.rpartition(".")
                if not dot or not ATTEMPT.fullmatch(name) or suffix not in ("start", "stop", "tree", "rollback", "verified"):
                    raise Unsafe("unreadable launch record")
                if suffix != "start":
                    continue
                token = f"{run_state['id']}:{name}"
                launch = record_at(attempts, record.name)
                expected = {"attempt": token}
                if isinstance(launch, dict) and launch.get("broker") is True:
                    broker_state = {key: run_state[key] for key in ("id", "root", "lock")}
                    check_launch(launch, {**broker_state, "broker": True}, token)
                    if server_only:
                        continue
                    if optional_record(attempts, f"{name}.tree") != launch:
                        return name
                    stopped = optional_record(attempts, f"{name}.stop")
                    if stopped != expected and not (
                        isinstance(stopped, dict) and stopped.get("intentional") is True
                        and stopped == {**expected, "intentional": True}
                    ):
                        return name
                elif launch != expected:
                    check_launch(launch, run_state, token)
                    if server_stop(root, pg, attempts, name, launch) is None:
                        return name
                elif not server_only and (
                    name == "jetstream" or optional_record(attempts, f"{name}.stop") != expected
                ):
                    # A receipt from an older JetStream launcher is not reap proof.
                    return name
    return None


def optional_record(parent, name):
    try:
        return record_at(parent, name)
    except FileNotFoundError:
        return None


def check_launch(launch, state, token):
    if not isinstance(launch, dict):
        raise Unsafe(f"missing launch: {token}")
    pid, started = launch.get("pid"), launch.get("started")
    expected = {**state, "attempt": token, "pid": pid, "started": started}
    if not positive_int(pid) or not positive_int(started) or launch != expected:
        raise Unsafe(f"unverified launch: {token}")


def positive_int(value):
    return type(value) is int and value > 0


def valid_port(value):
    return positive_int(value) and value <= 65535


def pg_socket_name(port):
    return f".s.PGSQL.{port}"


def witness_postmaster(root, pg, root_path):
    with closed(os.open("postmaster.pid", os.O_RDONLY | FILE, dir_fd=pg)) as pid_file:
        info = os.fstat(pid_file)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != UID:
            raise Unsafe("invalid private postmaster PID file")
        lines = os.pread(pid_file, RECORD_BYTES, 0).split(b"\n")
    if len(lines) < 6 or not lines[0].isdigit() or not lines[3].isdigit():
        raise Unsafe("invalid private postmaster coordinates")
    pid, port = int(lines[0]), int(lines[3])
    data_path, socket_path = (os.fsencode(f"{root_path}/{part}") for part in ("pgdata", "run"))
    # Pinned embedded Postgres normally binds `../run` relative to PGDATA.
    if (not positive_int(pid) or not valid_port(port) or lines[1] != data_path
            or os.path.normpath(os.path.join(data_path, lines[4])) != socket_path):
        raise Unsafe("postmaster did not enter the private database and socket paths")
    start = process_start_ticks(pid)
    with open(f"/proc/{pid}/cmdline", "rb") as command:
        argv = command.read(RECORD_BYTES).split(b"\0")
    if (len(argv) < 3 or os.path.basename(argv[0]) != b"postgres" or argv[1:3] != [b"-D", data_path]
            or os.stat(f"/proc/{pid}").st_uid != UID):
        raise Unsafe("cannot witness the private postmaster process")
    with closed(directory("run", root)) as socket_dir:
        endpoint = pg_socket_name(port)
        socket_info = os.stat(endpoint, dir_fd=socket_dir, follow_symlinks=False)
        with closed(regular(endpoint + ".lock", socket_dir)) as socket_lock:
            if (not stat.S_ISSOCK(socket_info.st_mode) or socket_info.st_uid != UID
                    or os.pread(socket_lock, RECORD_BYTES, 0).split(b"\n", 1)[0].strip() != lines[0]
                    or process_start_ticks(pid) != start):
                raise Unsafe("cannot witness the private database socket and its owner")
            return {"pgPid": pid, "pgStarted": start, "pgPort": port, "socketDir": identity(socket_dir),
                    "socket": [socket_info.st_dev, socket_info.st_ino], "socketLock": identity(socket_lock)}


def proc_absent(pid):
    try:
        os.stat(f"/proc/{pid}")
        return False
    except FileNotFoundError:
        return True


def witness_is_gone(root, pg, witness):
    if not isinstance(witness, dict) or set(witness) != {"pgPid", "pgStarted", "pgPort", "socketDir", "socket", "socketLock"}:
        return False
    pid, port = witness["pgPid"], witness["pgPort"]
    if not positive_int(pid) or not positive_int(witness["pgStarted"]) or not valid_port(port):
        return False
    for key in ("socketDir", "socket", "socketLock"):
        value = witness[key]
        if not isinstance(value, list) or len(value) != 2 or not all(positive_int(part) for part in value):
            return False
    if not proc_absent(pid) or present(pg, "postmaster.pid"):
        return False
    with closed(directory("run", root)) as socket_dir:
        endpoint = pg_socket_name(port)
        return (identity(socket_dir) == witness["socketDir"]
                and not present(socket_dir, endpoint) and not present(socket_dir, endpoint + ".lock"))


def server_stop(root, pg, attempts, name, launch, *, publish=False, selected_ports=()):
    if (optional_record(attempts, f"{name}.tree") != launch
            or not proc_absent(launch["pid"]) or present(pg, "postmaster.pid")):
        return None
    clean = optional_record(attempts, f"{name}.stop")
    if clean is not None:
        expected = {"attempt": launch["attempt"]}
        if clean == expected:
            return {"clean": True, "bindPort": None, "intentional": False}
        if clean == {**expected, "intentional": True} and clean.get("intentional") is True:
            return {"clean": True, "bindPort": None, "intentional": True}
        port = clean.get("bindPort")
        if clean == {**expected, "bindPort": port} and valid_port(port) and (not publish or port in selected_ports):
            return {"clean": True, "bindPort": port, "intentional": False}
        return None
    candidate = optional_record(attempts, f"{name}.rollback")
    if candidate is None:
        return None
    bind_port, witness = candidate.get("bindPort"), candidate.get("witness")
    if (candidate != {"launch": launch, "bindPort": bind_port, "witness": witness}
            or not valid_port(bind_port) or not witness_is_gone(root, pg, witness)):
        return None
    final = optional_record(attempts, f"{name}.verified")
    if publish:
        if bind_port not in selected_ports:
            return None
        if final is None:
            publish_record(attempts, f"{name}.verified", candidate)
            final = candidate
    if final != candidate:
        return None
    return {"clean": False, "bindPort": bind_port, "intentional": False}


def remove_contents(fd, budget, pg_identity=None):
    with os.scandir(fd) as entries:
        for entry in entries:
            if not budget():
                return False
            info = entry.stat(follow_symlinks=False)
            if stat.S_ISDIR(info.st_mode):
                with closed(directory(entry.name, fd, private=False)) as child:
                    expected = pg_identity if entry.name == "pgdata" and pg_identity else [info.st_dev, info.st_ino]
                    if identity(child) != expected:
                        raise Unsafe(f"changed identity during removal: {entry.name}")
                    if not remove_contents(child, budget) or not budget():
                        return False
                    same_entry(fd, entry.name, child)
                    os.rmdir(entry.name, dir_fd=fd)
            else:
                if entry.name == "pgdata" and pg_identity:
                    raise Unsafe("private pgdata was replaced during removal")
                os.unlink(entry.name, dir_fd=fd)
    return True


class Catalog:
    def __init__(self, base):
        self.stack = contextlib.ExitStack()
        self.base = base
        self.active = set()

    def __enter__(self):
        try:
            self.open_layout()
            self.catalog_lock = self.stack.enter_context(
                closed(regular("catalog.lock", self.locks, os.O_CREAT | os.O_RDWR))
            )
            if not flock(self.catalog_lock, fcntl.LOCK_EX, until=time.monotonic() + 5):
                raise Unsafe("timed out obtaining the demo catalog lock")
            same_entry(self.locks, "catalog.lock", self.catalog_lock)
            return self
        except BaseException:
            self.stack.close()
            raise

    def open_layout(self):
        # Inspect both branches before creating either. A failed check must
        # not create locks or retire an earlier run.
        prefix = "/"
        chain = [prefix]
        for part in self.base.split("/"):
            if part:
                prefix = os.path.join(prefix, part)
                chain.append(prefix)
        runtime_path = os.path.join(self.base, ".serverpod")
        for path in [*chain, runtime_path, os.path.join(runtime_path, "demo"),
                     os.path.join(runtime_path, "demo-locks")]:
            try:
                info = os.stat(path, follow_symlinks=False)
            except FileNotFoundError:
                continue
            if not stat.S_ISDIR(info.st_mode) or info.st_uid not in (0, UID):
                raise Unsafe(f"not a trusted directory: {path}")
            if info.st_mode & 0o022:
                raise Unsafe(f"{path}: remove group and other write bits")
            if os.path.dirname(path) == runtime_path and (info.st_uid != UID or info.st_mode & 0o077):
                raise Unsafe(f"not an owner-controlled directory: {path}")
        checkout = self.stack.enter_context(closed(directory(self.base, ancestor=True)))
        runtime = self.stack.enter_context(closed(directory(".serverpod", checkout, create=True, ancestor=True)))
        self.runs = self.stack.enter_context(closed(directory("demo", runtime, create=True)))
        self.locks = self.stack.enter_context(closed(directory("demo-locks", runtime, create=True)))

    def __exit__(self, *_):
        self.stack.close()

    def ids(self):
        ids = set()
        with os.scandir(self.runs) as entries:
            for i, entry in enumerate(entries):
                if i >= 8:
                    raise Unsafe("eight retained runs; private catalog is over capacity")
                name = entry.name.removeprefix(RETIRED)
                if not RUN.fullmatch(name) or name in ids:
                    raise Unsafe(f"unrecognized private catalog entry: {entry.name}")
                ids.add(name)
        return sorted(ids)

    def reserve(self):
        report = self.sweep(self.ids())
        if len(self.active) >= 2:
            raise Unsafe("two active or unproven demo runs; " + describe_retained(report))
        if len(report["retained"]) >= 8:
            raise Unsafe("eight retained demo runs; " + describe_retained(report))
        for _ in range(4):
            run_id = secrets.token_hex(6)
            try:
                lock = regular(run_id + ".lock", self.locks, os.O_CREAT | os.O_EXCL | os.O_RDWR)
                break
            except FileExistsError:
                continue
        else:
            raise Unsafe("could not reserve a unique run lock")
        try:
            if not flock(lock, fcntl.LOCK_SH):
                raise Unsafe("could not hold new demo lock")
            os.mkdir(run_id, dir_fd=self.runs, mode=0o700)
            with closed(directory(run_id, self.runs)) as root:
                with closed(directory("pgdata", root, create=True)) as pg:
                    value = {"id": run_id, "root": identity(root), "lock": identity(lock), "pg": identity(pg)}
                os.mkdir("plugins", 0o700, dir_fd=root)
                with closed(directory("plugins", root)) as plugins:
                    os.fchmod(plugins, 0o700)
                for part in ("attempts", "run"):
                    os.close(directory(part, root, create=True))
                write_record(root, "identity", value)
            return lock, value, report["retained"]
        except BaseException:
            os.close(lock)
            raise

    def sweep(self, ids):
        end = time.monotonic() + 30

        def budget():
            return time.monotonic() < end

        report = {"removed": [], "retained": {}}
        for run_id in ids:
            if not budget():
                report["retained"][run_id] = "sweep budget expired"
                self.active.add(run_id)  # Not inspected; cannot admit another writer on this basis.
                continue
            try:
                why = self.reclaim(run_id, budget)
            except (Unsafe, OSError) as error:
                why = str(error)
            if why is None:
                report["removed"].append(run_id)
            else:
                report["retained"][run_id] = why
        return report

    def reclaim(self, run_id, budget):
        # A folder consumes an active slot until its lock and writers are proved.
        self.active.add(run_id)
        retired = RETIRED + run_id
        is_retired = present(self.runs, retired)
        name = retired if is_retired else run_id
        if not present(self.runs, name):
            self.active.discard(run_id)
            return None
        if is_retired and present(self.runs, run_id):
            raise Unsafe("both original and retired directories exist")
        lock_name = run_id + ".lock"
        with closed(regular(lock_name, self.locks, os.O_RDWR)) as lock:
            if not flock(lock, fcntl.LOCK_EX):
                return "shared run lock is held"
            same_entry(self.locks, lock_name, lock)
            with closed(directory(name, self.runs)) as root:
                try:
                    stamp = read_record(lock)
                except Unsafe:
                    if is_retired:
                        raise
                    stamp = None  # Prove the untouched original below.
                observed = {"id": run_id, "root": identity(root), "lock": identity(lock)}
                if stamp is None:
                    if is_retired:
                        raise Unsafe("retired root has no verified record")
                    state = record_at(root, "identity")
                    with closed(directory("pgdata", root)) as pg:
                        observed["pg"] = identity(pg)
                        if state != observed:
                            raise Unsafe("root, lock or pgdata identity changed")
                        writer = pg_process(pg)
                        if writer:
                            return "private postmaster is still live"
                        unproven = prove_stop(root, pg, observed)
                        if unproven:
                            return f"no clean shutdown proof for {unproven}"
                    stamp = {**observed, "record": "retired"}
                    put_record(lock, stamp)
                if stamp.get("record") != "retired" or any(stamp.get(k) != v for k, v in observed.items()):
                    raise Unsafe("retired root or lock identity changed")
                pg_identity = stamp.get("pg")
                if not isinstance(pg_identity, list) or len(pg_identity) != 2:
                    raise Unsafe("retirement record has no pgdata identity")
                if present(root, "pgdata"):
                    with closed(directory("pgdata", root)) as pg:
                        if identity(pg) != pg_identity:
                            raise Unsafe("private pgdata identity changed")
                same_entry(self.locks, lock_name, lock)
                same_entry(self.runs, name, root)
                if not is_retired:
                    rename_noreplace(self.runs, name, retired)
                    os.fsync(self.runs)
                    name = retired
                same_entry(self.runs, name, root)
                # Deletion can fail or run out of time after safe retirement.
                # The remaining directory then consumes only a retained slot.
                self.active.discard(run_id)
                if not remove_contents(root, budget, pg_identity) or not budget():
                    return "retired; sweep budget expired"
                same_entry(self.runs, name, root)
                os.rmdir(name, dir_fd=self.runs)
                os.fsync(self.runs)
        return None


def rename_noreplace(parent, source, target):
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.renameat2(parent, os.fsencode(source), parent, os.fsencode(target), 1):
        code = ctypes.get_errno()
        raise OSError(code, os.strerror(code), target)


def describe_retained(report):
    return "; ".join(f"{run}: {why}" for run, why in report["retained"].items())


def direct_children():
    with open(f"/proc/self/task/{os.getpid()}/children", encoding="ascii") as listing:
        return [int(value) for value in listing.read().split()]


def signal_child(pid, sig):
    # The caller is the sole wait owner. Do not reap between observation
    # and signal delivery; even an exited child still reserves its PID.
    try:
        if os.waitid(os.P_PID, pid, os.WEXITED | os.WNOHANG | os.WNOWAIT) is not None:
            return False
        os.kill(pid, sig)
        return True
    except (ChildProcessError, ProcessLookupError):
        return False


def capture(root, name):
    files = [regular(f"{name}.{output}", root, os.O_CREAT | os.O_EXCL | os.O_WRONLY) for output in ("out", "log")]
    pipes = [os.pipe() for _ in files]
    logger = os.fork()
    if logger == 0:
        try:
            for fd in (0, 1, 2):
                os.close(fd)
            poller = selectors.DefaultSelector()
            limits = {}
            for (reader, writer), file in zip(pipes, files):
                os.close(writer)
                poller.register(reader, selectors.EVENT_READ, file)
                limits[file] = LOG_BYTES
            failed = False
            while poller.get_map():
                for key, _ in poller.select():
                    block = os.read(key.fd, 65536)
                    if not block:
                        poller.unregister(key.fd)
                        os.close(key.fd)
                        continue
                    file = key.data
                    if limits[file]:
                        try:
                            saved = block[:limits[file]]
                            while saved:
                                written = os.write(file, saved)
                                limits[file] -= written
                                saved = saved[written:]
                        except OSError:
                            failed = True
                            limits[file] = 0
            raise SystemExit(1 if failed else 0)
        except SystemExit as result:
            os._exit(result.code)
        except BaseException:
            os._exit(1)
    for (reader, _), file in zip(pipes, files):
        os.close(reader)
        os.close(file)
    return logger, [writer for _, writer in pipes]


def exec_target(argv, writers, *, guard=False):
    if guard:
        with closed(os.open("/dev/null", os.O_RDONLY)) as devnull:
            os.dup2(devnull, 0)
    for writer, target in zip(writers, (1, 2)):
        os.dup2(writer, target)
        os.close(writer)
    os.execvpe(argv[0], argv, os.environ)


def guard_target(argv, logger, writers, attempts, name, token, launch_state=None, *, managed=False):
    gate = os.pipe() if launch_state is not None else None
    forwards_lease = managed or gate is not None
    command = os.fork()
    if command == 0:
        try:
            if gate is not None:
                os.close(gate[1])
                with closed(gate[0]) as release:
                    if os.read(release, 1) != b"1":
                        os._exit(1)
            exec_target(argv, writers, guard=not forwards_lease)
        except OSError as error:
            os.write(2, f"exec failed: {error.strerror}\n".encode())
            os._exit(1)
    for writer in writers:
        os.close(writer)
    first_stop = None
    input_open = not forwards_lease
    launch = None

    def request_stop(_signal, _frame):
        nonlocal first_stop
        if first_stop is None:
            first_stop = time.monotonic()

    if forwards_lease:
        signal.signal(signal.SIGTERM, request_stop)
        os.close(0)  # Only the managed target retains the runner's EOF lease reader.
    if gate is not None:
        os.close(gate[0])
        with closed(gate[1]) as release:
            launch = {**launch_state, "attempt": token, "pid": command,
                      "started": process_start_ticks(command)}
            publish_record(attempts, f"{name}.start", launch)
            print(json.dumps(launch), flush=True)
            os.close(1)
            os.write(release, b"1")
    status = {}
    signalled = set()
    reaped_writer = False
    while True:
        # /proc can omit children that exit during enumeration. Only waitid
        # returning ECHILD proves that all writers have been reaped.
        try:
            while event := os.waitid(os.P_ALL, 0, os.WEXITED | os.WNOHANG | os.WNOWAIT):
                child, result = os.waitpid(event.si_pid, 0)
                signalled.discard((child, signal.SIGTERM))
                signalled.discard((child, signal.SIGKILL))
                if child in (command, logger) and child not in status:
                    status[child] = os.waitstatus_to_exitcode(result)
                else:
                    # The command and logger's numbers can be reused after
                    # waitpid releases their identities.
                    reaped_writer = True
        except ChildProcessError:
            # The command and the bounded log drain both have to be accounted for.
            if command not in status or status.get(logger) != 0:
                return 1
            result = status[command]
            if launch is None:
                write_record(attempts, f"{name}.stop", {"attempt": token})
            elif first_stop is None and result >= 0:
                # A failed server cannot qualify for bind rollback if an
                # adopted writer was still waitable, even in this same drain.
                if not (result and reaped_writer and not launch.get("broker")):
                    publish_record(attempts, f"{name}.tree", launch)
            return (128 - result if result < 0 else result) or (1 if first_stop is not None else 0)
        children = direct_children()
        def writer(child):
            return child != logger or logger in status
        if input_open:
            if select.select([0], [], [], 0.02)[0] and not os.read(0, 4096):
                input_open = False
                first_stop = time.monotonic()
        else:
            time.sleep(0.02)
        if command in status and any(map(writer, children)) and first_stop is None:
            first_stop = time.monotonic()  # A target left a descendant; stop it without proof.
        if first_stop is not None:
            elapsed = time.monotonic() - first_stop
            if elapsed >= GUARD_REAP_SECONDS:
                return 1  # Do not publish proof when even one writer survives.
            sig = signal.SIGKILL if elapsed >= 1 else signal.SIGTERM
            for child in children:
                if writer(child) and (child, sig) not in signalled:
                    signal_child(child, sig)
                    signalled.add((child, sig))


def launch(base, run_id, mode, name, lock_identity, root_identity, argv):
    token = f"{run_id}:{name}"
    catalog = Catalog(base)
    with catalog.stack:
        catalog.open_layout()
        lock_name = run_id + ".lock"
        try:
            hold = catalog.stack.enter_context(closed(regular(lock_name, catalog.locks, os.O_RDWR)))
        except (Unsafe, OSError):
            return 76
        if not flock(hold, fcntl.LOCK_SH):
            return 75
        try:
            same_entry(catalog.locks, lock_name, hold)
            if os.fstat(hold).st_size or identity(hold) != lock_identity:
                return 76
            if present(catalog.runs, RETIRED + run_id):
                return 76
            root = catalog.stack.enter_context(closed(directory(run_id, catalog.runs)))
            if identity(root) != root_identity:
                return 76
            same_entry(catalog.runs, run_id, root)
            attempts = catalog.stack.enter_context(closed(directory("attempts", root)))
        except (Unsafe, OSError):
            return 76
        os.set_inheritable(hold, True)
        launch_state = None
        if mode == "server":
            with closed(directory("pgdata", root)) as pg:
                launch_state = {"id": run_id, "root": root_identity, "lock": lock_identity, "pg": identity(pg)}
                if record_at(root, "identity") != launch_state:
                    raise Unsafe("changed private database identity")
                unproven = prove_stop(root, pg, launch_state, server_only=True)
                if unproven:
                    raise Unsafe(f"private database cannot be reused: {unproven} lacks shutdown proof")
        elif mode == "nats":
            launch_state = {"id": run_id, "root": root_identity, "lock": lock_identity, "broker": True}
        libc = ctypes.CDLL(None, use_errno=True)
        if libc.prctl(36, 1, 0, 0, 0):  # PR_SET_CHILD_SUBREAPER
            raise Unsafe("cannot own detached launch descendants")
        if launch_state is None:
            write_record(attempts, f"{name}.start", {"attempt": token})
        logger, writers = capture(root, name)
        return guard_target(argv, logger, writers, attempts, name, token, launch_state,
                            managed=mode == "managed")
    raise AssertionError("exec returned")


@contextlib.contextmanager
def locked_attempt(base, run_id, name):
    if not RUN.fullmatch(run_id) or not ATTEMPT.fullmatch(name):
        raise Unsafe("unknown run or attempt name")
    catalog = Catalog(base)
    with catalog.stack as stack:
        catalog.open_layout()
        lock_name = run_id + ".lock"
        lock = stack.enter_context(closed(regular(lock_name, catalog.locks, os.O_RDWR)))
        if not flock(lock, fcntl.LOCK_SH) or os.fstat(lock).st_size:
            raise Unsafe("cannot hold the private run for shutdown evidence")
        same_entry(catalog.locks, lock_name, lock)
        root = stack.enter_context(closed(directory(run_id, catalog.runs)))
        pg = stack.enter_context(closed(directory("pgdata", root)))
        attempts = stack.enter_context(closed(directory("attempts", root)))
        state = {"id": run_id, "root": identity(root), "lock": identity(lock), "pg": identity(pg)}
        if record_at(root, "identity") != state:
            raise Unsafe("changed run or database identity")
        launch = record_at(attempts, f"{name}.start")
        check_launch(launch, state, f"{run_id}:{name}")
        yield root, pg, attempts, launch


def child_evidence(action, base, run_id, name, arguments):
    with locked_attempt(base, run_id, name) as (root, pg, attempts, launch):
        pid = os.getppid()
        if launch["pid"] != pid or launch["started"] != process_start_ticks(pid):
            raise Unsafe("only the exact server can record shutdown evidence")
        if action == "witness" and not arguments:
            path = os.path.realpath(f"{base}/.serverpod/demo/{run_id}")
            print(json.dumps(witness_postmaster(root, pg, path)), flush=True)
        elif action == "clean" and len(arguments) <= 1:
            receipt = {"attempt": launch["attempt"]}
            if arguments:
                port = int(arguments[0])
                if not valid_port(port):
                    raise Unsafe("invalid port in clean shutdown receipt")
                receipt["bindPort"] = port
            publish_record(attempts, f"{name}.stop", receipt)
        elif action == "clean-intentional" and not arguments:
            publish_record(attempts, f"{name}.stop", {"attempt": launch["attempt"], "intentional": True})
        elif action == "rollback" and len(arguments) == 2 and valid_port(int(arguments[0])):
            candidate = {"launch": launch, "bindPort": int(arguments[0]), "witness": json.loads(arguments[1])}
            publish_record(attempts, f"{name}.rollback", candidate)
        else:
            return 2
    return 0


def verify_server_stop(base, run_id, name, pid, started, ports):
    with locked_attempt(base, run_id, name) as (root, pg, attempts, launch):
        if launch["pid"] != pid or launch["started"] != started:
            raise Unsafe("stale server stop proof")
        proof = server_stop(root, pg, attempts, name, launch, publish=True, selected_ports=ports)
        if proof is None:
            raise Unsafe(f"no proved shutdown of server attempt {name}; kept run {run_id}")
        print(json.dumps(proof), flush=True)
    return 0


def handshake(token):
    os.setsid()
    print("handle " + token, flush=True)
    if sys.stdin.buffer.readline(RECORD_BYTES) != (token + "\n").encode():
        return False
    print("pinned " + token, flush=True)
    return True


def main(args):
    if len(args) >= 5 and args[0] == "server-evidence":
        return child_evidence(*args[1:5], args[5:])
    if len(args) < 3:
        return 2
    token, command, base, *rest = args
    if not handshake(token):
        return 1
    if command == "reserve" and not rest:
        with Catalog(base) as catalog:
            fd, value, retained = catalog.reserve()
        os.set_inheritable(fd, True)
        print(json.dumps({**value, "retained": retained}), flush=True)
        # No writes to the parent after lock acquisition is acknowledged.
        with closed(os.open("/dev/null", os.O_WRONLY)) as devnull:
            os.dup2(devnull, 1)
            os.dup2(devnull, 2)
        os.execv("/bin/cat", ["cat"])
    if command == "sweep" and (not rest or len(rest) == 1 and RUN.fullmatch(rest[0])):
        with Catalog(base) as catalog:
            print(json.dumps(catalog.sweep(rest or catalog.ids())), flush=True)
        return 0
    if command == "launch" and len(rest) >= 6:
        run_id, mode, name, lock, root, *argv = rest
        if RUN.fullmatch(run_id) and ATTEMPT.fullmatch(name) and mode in ("guard", "managed", "server", "nats"):
            return launch(base, run_id, mode, name, json.loads(lock), json.loads(root), argv)
    if command == "server-stop" and len(rest) == 7:
        run_id, name, target_pid, started, *ports = rest
        return verify_server_stop(base, run_id, name, int(target_pid), int(started), {int(p) for p in ports})
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (Unsafe, OSError, ValueError) as error:
        print(f"demo process: {error}", file=sys.stderr, flush=True)
        sys.exit(1)
