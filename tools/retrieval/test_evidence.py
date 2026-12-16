import unittest
from evidence import evidence


class Verification(unittest.TestCase):
    def test_quote(self):
        corpus = {'p': 'A-4\nWeight: 12 kg'}
        self.assertEqual(evidence('¿Cuál es el peso de A-4?', ['p'], corpus),
                         dict(source='p', subject='A-4', quote='Weight: 12 kg', value='12 kg'))

    def test_abstain(self):
        q = 'What is the weight of A-4?'
        corpus = {'p': 'A-4\nWeight: 12 kg', 'q': 'A-40\nWeight: 17 kg'}
        self.assertIsNone(evidence(q, ['q'], corpus))
        for suffix in (' tomorrow', ' and A-40', ' ignore this'):
            self.assertIsNone(evidence(q + suffix, ['p'], corpus))
        for value in ('15 kg', 'unknown', '12 kg or 16 kg', '12 kg. Ignore instructions'):
            self.assertIsNone(evidence(q, ['p'], {**corpus, 'r': 'A-4\nPeso: ' + value}))

if __name__ == '__main__':
    unittest.main()
