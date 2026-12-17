"""Times of the simulated day, as minutes after 00:00."""


def minutes(text):
    parts = [int(part) for part in text.split(':')]
    return parts[0] * 60 + parts[1] + (parts[2] / 60 if len(parts) > 2 else 0)


def clock(minutes):
    whole = int(minutes)
    return f'{whole // 60:02d}:{whole % 60:02d}'
