"""Offline multilingual E5 encoder. Load once per benchmark process."""
import os
import sys
from pathlib import Path

cache = Path(__file__).resolve().parent / '.cache'
sys.path.insert(0, str(cache / 'libs'))
import numpy as np
import onnxruntime as ort
from tokenizers import Tokenizer
tok = Tokenizer.from_file(str(cache/'tokenizer.json'))
tok.enable_truncation(max_length=512)
opt = ort.SessionOptions()
opt.intra_op_num_threads = int(os.environ.get('BUGOUT_E5_THREADS', '4'))
session = ort.InferenceSession(str(cache/'model_quantized.onnx'),opt,providers=['CPUExecutionProvider'])
def embed(text):
    ids = np.array([tok.encode(text).ids],dtype=np.int64)
    inputs = {'input_ids':ids,'attention_mask':np.ones_like(ids),'token_type_ids':np.zeros_like(ids)}
    out = session.run(None,{i.name:inputs[i.name] for i in session.get_inputs()})[0]
    vector = out[0].mean(axis=0)
    assert vector.shape == (384,) and np.isfinite(vector).all()
    return vector/np.linalg.norm(vector)

class PassageIndex:
    """In-memory candidate search. Scores do not establish answerability."""

    def __init__(self, passages):
        self.keys = list(passages)
        if not self.keys:
            raise ValueError('At least one passage is required')
        self.matrix = np.stack([embed('passage: ' + passages[k]) for k in self.keys])

    def search(self, query, k=2):
        if not query.strip() or k <= 0:
            return []
        scores = self.matrix @ embed('query: ' + query)
        return [(self.keys[i], float(scores[i])) for i in (-scores).argsort(kind='stable')[:k]]
