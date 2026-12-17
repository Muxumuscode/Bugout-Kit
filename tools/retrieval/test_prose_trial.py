import unittest

from prose_trial import score, verify


class ProseTrial(unittest.TestCase):
    def test_frozen_scores(self):
        for path, supported, missing, correct in [
            ("prose_v1.jsonl", 5, 9, 5), ("blind_v1.jsonl", 6, 6, 4)
        ]:
            stats = score(path)
            self.assertEqual(set(stats), {"en", "es"})
            for counts in stats.values():
                self.assertEqual(counts["two"], supported)
                self.assertEqual(counts["returns"], missing)
                self.assertEqual(counts["base_skip"], supported + missing)
                self.assertEqual(counts["trial_correct"], correct)
                self.assertEqual(counts["trial_skip"], supported + missing - correct)
                self.assertEqual(counts["trial_unsupported_accept"], 0)
                self.assertEqual(counts["trial_wrong"], 0)

    def test_snapshot_veto_and_candidate_boundary(self):
        query = "What is the weight of R-1?"
        docs = {"a": "R-10 now weighs 2 kg.", "b": "R-1 now weighs 4 kg."}
        self.assertIsNone(verify(query, ["a"], docs))
        self.assertEqual(verify(query, ["b"], docs)["value"], "4 kg")
        docs["c"] = "R-1 now weighs 8 kg."
        self.assertIsNone(verify(query, ["b"], docs))
