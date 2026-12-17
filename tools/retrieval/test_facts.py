import unittest

from compare_facts import SETS, score
from facts import extract


class IndependentFacts(unittest.TestCase):
    def test_snapshots(self):
        for name, (old, current, mismatch, unsupported) in zip(SETS, [
            (5, 5, 0, 9), (4, 6, 0, 6), (0, 11, 1, 12), (0, 17, 0, 7)
        ]):
            scores = score(name)
            self.assertEqual(set(scores), {"en", "es"})
            for lang, c in scores.items():
                with self.subTest(name=name, lang=lang):
                    self.assertEqual(c["v1_correct"], old)
                    self.assertEqual(c["v2_correct"], current)
                    self.assertEqual(c["v2_wrong"], mismatch)
                    self.assertEqual(c["v2_skip"], unsupported)
                    for version in ("v1", "v2"):
                        self.assertEqual(c[version+"_unsupported_accept"], 0)

    def test_independent_spans(self):
        text = ('Old plan: "J-1 holds 3 L"; Confirmed: J-1 now weighs 5 kg; '
                'Proposed plan: "J-1 holds 6 L.\nJ-1 now weighs 7 kg." J-1 holds 8 L.')
        docs = {1: text}
        result = extract("J-1", [1], docs)
        for field, span in (("weight", "Confirmed: J-1 now weighs 5 kg"),
                            ("capacity", "J-1 holds 8 L.")):
            item = result[field]
            self.assertEqual(text[item["start"]:item["end"]], span)
        docs[2] = "J-1 holds 9 L."
        self.assertEqual(set(extract("J-1", [1], docs)), {"weight"})
        self.assertFalse(extract("J-1", [], docs))

    def test_missing_binding_and_broken_quote(self):
        for text in ('Plan anterior: "J-1 ahora pesa 4 kg"; Confirmado: ahora pesa 5 kg.',
                     'J-1 holds 6 L. Proposed plan: "J-1 holds 8 L.'):
            self.assertFalse(extract("J-1", [1], {1: text}))
