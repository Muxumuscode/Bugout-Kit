"""Compare fixed candidate windows on frozen snapshots, offline."""
import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path

import facts
import prose_trial

SETS = ("prose_v1", "blind_v1", "mixed_v2", "shuffle_v2")


def score(name):
    totals = defaultdict(Counter)
    for line in Path(__file__).with_name(name+".jsonl").read_text(encoding="utf8").splitlines():
        row = json.loads(line)
        lang, model = row["lang"], row["model"]
        corpus = dict(enumerate(row["docs"]))
        hits = [key for key, text in corpus.items() if model in text][:2]
        expected = {"weight": (row.get("quote"), row.get("value"))}
        if "capacity" in row:
            expected = {"weight": (row["weight"], "6 kg"), "capacity": (row["capacity"], "18 L")}
        for field, (quote, value) in expected.items():
            count = totals[lang]
            if quote:
                count["supported"] += 1
                count["first"] += hits[:1] == [1]
                count["two"] += 1 in hits
            else:
                count["unsupported"] += 1
                count["returns"] += bool(hits)
            es = "el peso" if field == "weight" else "la capacidad"
            query = (f"¿Cuál es {es} de {model}?" if lang == "es"
                     else f"What is the {field} of {model}?")
            for version, check in (("v1", prose_trial.verify), ("v2", facts.verify)):
                item = check(query, hits, corpus)
                if not item:
                    result = "skip"
                elif not quote:
                    result = "unsupported_accept"
                elif (item["source"] == 1 and item["subject"] == model
                      and item["value"] == value and item["quote"] == quote
                      and item.get("field", "weight") == field
                      and item["start"] == corpus[1].index(quote)
                      and item["end"] == item["start"] + len(quote)
                      and item["revision"] == hashlib.sha256(corpus[1].encode()).hexdigest()):
                    result = "correct"
                else:
                    result = "wrong"
                count[version+"_"+result] += 1
    return dict(totals)


if __name__ == "__main__":
    for name in SETS:
        print(name, score(name))
