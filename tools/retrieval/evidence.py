"""Conservative extractive lookup for trusted, current catalog records only."""
import re
import unicodedata

FIELDS = {
    "weight": ("weight", "peso"),
    "capacity": ("capacity", "capacidad"),
    "runtime": ("runtime", "autonomia"),
    "color": ("color", "color"),
}
VALUES = {
    "weight": r"[1-9][0-9]* (?:kg|g)",
    "capacity": r"[1-9][0-9]* (?:L|GB)",
    "runtime": r"[1-9][0-9]* h",
    "color": r"red|blue|green|black|white",
}


def fold(s):
    return ''.join(c for c in unicodedata.normalize('NFD', s.casefold())
                   if not unicodedata.combining(c))


def request(query):
    q = ' '.join(fold(query).split()).strip('¿?')
    for field, (en, es) in FIELDS.items():
        for prefix in (f"what is the {en} of ", f"cual es el {es} de ",
                       f"cual es la {es} de "):
            if q.startswith(prefix) and re.fullmatch('[a-z0-9-]+', q[len(prefix):]):
                return q[len(prefix):], field
    return None


def evidence(query, candidates, corpus):
    """Never infer from a nearby record. Detect conflicts across the full snapshot."""
    intent = request(query)
    if not intent:
        return None
    subject, field = intent
    found = []
    for key, passage in corpus.items():
        lines = passage.splitlines()
        if not lines or fold(lines[0]) != subject:
            continue
        for line in lines[1:]:
            label, sep, value = line.partition(': ')
            if fold(label) not in FIELDS[field]:
                continue
            if not sep or not re.fullmatch(VALUES[field], value):
                return None
            found.append((key, line, value))
    if len({v for _, _, v in found}) != 1:
        return None
    for key, line, value in found:
        if key in candidates:
            return dict(source=key, subject=corpus[key].splitlines()[0], quote=line, value=value)
    return None
