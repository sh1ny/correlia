"""Samples CPU and memory of every container of the install, the sender and WSL until stopped.

    python3 measure.py <output.jsonl> [run folder]

CPU is the percentage of one core used since the previous sample, from the cgroup and /proc
counters. Container memory is what the cgroup holds without reclaimable file cache.
"""

import json
import os
import subprocess
import sys
import time
from pathlib import Path

EVERY = 2
TICKS = os.sysconf('SC_CLK_TCK')


def cgroups():
    ids = subprocess.run(
        ['docker', 'ps', '--no-trunc', '--filter', 'label=com.docker.compose.project=correlia-eval',
         '--format', '{{.ID}} {{.Label "com.docker.compose.service"}}'],
        check=True, capture_output=True, text=True).stdout.split()
    return {service: Path(f'/sys/fs/cgroup/system.slice/docker-{id}.scope')
            for id, service in zip(ids[::2], ids[1::2])}


def table(path):
    return {line.split()[0].rstrip(':'): int(line.split()[1]) for line in path.read_text().splitlines()}


def sample(groups, run):
    cpu, memory = {}, {}
    for service, group in groups.items():
        try:
            stat = table(group / 'memory.stat')
            cpu[service] = table(group / 'cpu.stat')['usage_usec'] / 1e6
            memory[service] = int((group / 'memory.current').read_text()) - stat['inactive_file']
        except OSError:
            continue
    try:
        pid = (run / 'pid').read_text()
        fields = Path(f'/proc/{pid}/stat').read_text().rpartition(')')[2].split()
        cpu['sender'] = (int(fields[11]) + int(fields[12])) / TICKS
        memory['sender'] = int(fields[21]) * os.sysconf('SC_PAGE_SIZE')
    except (OSError, TypeError):
        pass
    busy = [int(n) for n in Path('/proc/stat').read_text().splitlines()[0].split()[1:9]]
    cpu['wsl'] = (sum(busy) - busy[3] - busy[4]) / TICKS
    total = table(Path('/proc/meminfo'))
    memory['wsl'] = (total['MemTotal'] - total['MemAvailable']) * 1024
    memory['wsl_with_cache'] = (total['MemTotal'] - total['MemFree']) * 1024
    return cpu, memory


def main():
    run = Path(sys.argv[2]) if len(sys.argv) > 2 else None
    groups, before, then = cgroups(), {}, None
    with open(sys.argv[1], 'a') as out:
        for count in range(10**9):
            if count % 15 == 14:
                groups = cgroups()
            now = time.time()
            cpu, memory = sample(groups, run)
            if then:
                out.write(json.dumps({
                    't': round(now, 2),
                    'cpu': {name: round((used - before[name]) / (now - then) * 100, 2)
                            for name, used in cpu.items() if name in before},
                    'mib': {name: round(size / 2**20, 1) for name, size in memory.items()}}) + '\n')
                out.flush()
            before, then = cpu, now
            time.sleep(EVERY)


main()
