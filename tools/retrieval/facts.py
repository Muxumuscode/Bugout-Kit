"""Experimental bilingual extraction from a bounded synthetic grammar."""
import hashlib
import re

from evidence import VALUES, request

# Keep punctuation inside quotations opaque, even across newlines.
CLAUSE = re.compile(r'(?:"[^"]*"|[^".;])+?(?:[.;]|(?<=\."])(?=\s)|\Z)')
ARCHIVE = re.compile(
    r'(?:Old plan|Plan anterior|The obsolete card said|La ficha anterior decía)'
    r':? "[^"]+"\.?')
PLAN = re.compile(r'(?:Proposed plan|Plan propuesto): "[^"]+"\.?')


def clauses(text):
    pos = 0
    while pos < len(text):
        if text[pos].isspace():
            pos += 1
            continue
        match = CLAUSE.match(text, pos)
        if not match:
            raise ValueError("ambiguous punctuation or unclosed quotation")
        span = match[0].removesuffix(";").rstrip()
        yield pos, span
        pos = match.end()


def extract(model, candidates, corpus):
    """Return unambiguous current facts by field, with half-open character spans."""
    if not re.fullmatch("[a-zA-Z0-9-]+", model):
        return {}
    name = re.escape(model)
    subject = re.compile(rf"(?<![\w-]){name}(?![\w-])", re.I)
    patterns = {
        "weight": rf"(?:{name} now weighs|{name} ahora pesa|"
                  rf"The current weight of {name} is|El peso actual de {name} es)",
        "capacity": rf"(?:{name} holds|{name} tiene una capacidad de)",
    }
    found = {field: [] for field in patterns}
    veto = set()
    for key, text in corpus.items():
        try:
            chunks = list(clauses(text))
        except ValueError:
            if subject.search(text):
                return {}
            continue
        for start, span in chunks:
            if ARCHIVE.fullmatch(span) or PLAN.fullmatch(span):
                continue
            if not subject.search(span):
                continue
            proposed = span.startswith(("Proposal: ", "Propuesta: "))
            body = re.sub(r"^(?:Proposal|Propuesta|Confirmed|Confirmado): ", "", span)
            for field, prefix in patterns.items():
                match = re.fullmatch(prefix + r" (.+?)\.?", body, re.I)
                if match and re.fullmatch(VALUES[field], match[1]):
                    if not proposed:
                        found[field].append(dict(
                            field=field, source=key, subject=subject.search(body)[0],
                            start=start, end=start+len(span), quote=span, value=match[1],
                            revision=hashlib.sha256(text.encode()).hexdigest()))
                    break
                if match and re.fullmatch(r"\d+(?: [a-zA-Z]+)?", match[1]):
                    veto.add(field)
                    break
            else:
                if re.fullmatch(rf"(?:Weight withdrawn for|Peso retirado para) {name}\.?|"
                                rf"{name} (?:does not weigh|no pesa) \d+ (?:kg|g)\.?", body, re.I):
                    veto.add("weight")
                elif re.fullmatch(rf"(?:Capacity withdrawn for|Capacidad retirada para) {name}\.?", body, re.I):
                    veto.add("capacity")
                else:
                    return {}
    answers = {}
    for field, facts in found.items():
        if field in veto or len({item["value"] for item in facts}) != 1:
            continue
        for item in facts:
            if item["source"] in candidates:
                answers[field] = item
                break
    return answers


def verify(query, candidates, corpus):
    intent = request(query)
    if intent:
        return extract(intent[0], candidates, corpus).get(intent[1])
