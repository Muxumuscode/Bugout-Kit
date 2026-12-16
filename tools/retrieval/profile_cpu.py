"""Measure process startup, indexing and warm queries, using only the synthetic catalog."""
import json
import os
from pathlib import Path
from time import perf_counter

here = Path(__file__).resolve().parent
data = json.loads((here/'synthetic.json').read_text(encoding='utf-8-sig'))
start = perf_counter()
from encoder import PassageIndex, opt
import numpy as np
loaded = perf_counter()
index = PassageIndex(data['records'])
indexed = perf_counter()
times = []
for _ in range(5):
    for _, _, en, es in data['pairs']:
        for query in (en, es):
            t = perf_counter()
            index.search(query)
            times.append(1000*(perf_counter()-t))
print('threads', opt.intra_op_num_threads, 'load ms', round(1000*(loaded-start)),
      'index ms', round(1000*(indexed-loaded)), 'warm p50/p95 ms',
      np.round(np.percentile(times, [50,95]),2))
if os.name == 'nt':
    import ctypes
    from ctypes import wintypes
    class Counters(ctypes.Structure):
        _fields_ = [('size', wintypes.DWORD), ('faults', wintypes.DWORD),
                    ('peak', ctypes.c_size_t), ('other', ctypes.c_size_t * 7)]
    counters = Counters()
    counters.size = ctypes.sizeof(counters)
    if ctypes.windll.psapi.GetProcessMemoryInfo(ctypes.c_void_p(-1), ctypes.byref(counters), counters.size):
        print('Peak process working set MiB', round(counters.peak / 2**20, 1))
