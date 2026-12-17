"""Offline synthetic weight experiment only. Run from tools/retrieval."""
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from evidence import evidence, request, VALUES


def verify(query, candidates, corpus):
    intent = request(query)
    if not intent or intent[1] != "weight":
        return None
    model = re.escape(intent[0])
    subject = re.compile(rf"(?<![\w-]){model}(?![\w-])", re.I | re.ASCII)
    claim = re.compile(
        rf"(?:{model} now weighs|{model} ahora pesa|The current weight of {model} is|"
        rf"El peso actual de {model} es) ({VALUES['weight']})\.", re.I | re.ASCII)
    history = re.compile(r'(?:The obsolete card said|La ficha anterior decía) "[^".]+\."\.')
    found = {}
    for key, text in corpus.items():
        # Only skip a complete, explicitly historical sentence.
        for part in re.finditer(r'\S.*?(?:\.(?=\s|$)|\Z)', text, re.S):
            sentence = part.group()
            if history.fullmatch(sentence) or not subject.search(sentence):
                continue
            match = claim.fullmatch(sentence)
            if not match or not re.fullmatch(VALUES["weight"], match[1]):
                return None
            found[key, part.start()] = dict(
                source=key, revision=hashlib.sha256(text.encode()).hexdigest(),
                start=part.start(), end=part.end(), subject=subject.search(sentence)[0],
                quote=sentence, value=match[1])
    if len({item["value"] for item in found.values()}) != 1:
        return None
    return next((item for item in found.values() if item["source"] in candidates), None)


def score(path):
    stats = {}
    for line in Path(path).read_text(encoding="utf8").splitlines():
        row = json.loads(line)
        lang, model = row["lang"], row["model"]
        query = (f"What is the weight of {model}?" if lang == "en"
                 else f"¿Cuál es el peso de {model}?")
        corpus = dict(enumerate(row["docs"]))
        # Literal keyword substrings in source order, deliberately retaining near IDs.
        hits = [k for k, s in corpus.items() if model in s][:2]
        c = stats.setdefault(lang, Counter())
        if row["quote"]:
            c["supported"] += 1
            c["first"] += hits[:1] == [1]
            c["two"] += 1 in hits
        else:
            c["unsupported"] += 1
            c["returns"] += bool(hits)
        for label, check in (("base", evidence), ("trial", verify)):
            answer = check(query, hits, corpus)
            if not answer:
                result = "skip"
            elif not row["quote"]:
                result = "unsupported_accept"
            elif (answer["source"] == 1 and answer["subject"] == model
                  and answer["quote"] == row["quote"] and answer["value"] == row["value"]
                  and corpus[1][answer["start"]:answer["end"]] == row["quote"]
                  and answer["revision"] == hashlib.sha256(corpus[1].encode()).hexdigest()):
                result = "correct"
            else:
                result = "wrong"
            c[label+"_"+result] += 1
    return stats


if __name__ == "__main__":
    for fixture in ("prose_v1.jsonl", "blind_v1.jsonl"):
        print(fixture, score(fixture))
