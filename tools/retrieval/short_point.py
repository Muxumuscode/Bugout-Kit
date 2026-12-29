import json,sys,re
from collections import defaultdict
sys.stdout.reconfigure(encoding="utf-8")
G=json.load(open("tools/retrieval/short_gold.json",encoding="utf-8")); full="-v" in sys.argv
for f in [a for a in sys.argv[1:] if a!="-v"]:
    R=json.load(open(f,encoding="utf-8"))["rows"]; n=ok=first=gz=gn=0; bad=[]
    for r in R:
        if r["kind"]=="detail":
            pat=[p for k,p in G if k in r["q"]]
            if len(pat)!=1: print("NO GOLD",r["q"],pat); continue
            n+=1; L=[x for x in r["text"].split("\n") if x.startswith("- ")]; hit=bool(re.search(pat[0],r["text"],re.I)); ok+=hit; first+=bool(L and re.search(pat[0],L[0],re.I))
            if not hit: bad.append(r)
        elif r["kind"]=="gap": gn+=1; gz+=("does not answer" in r["text"] or "no responde" in r["text"])
    print("\n####",f[-26:],f"right line shown {ok}/{n}, first {first}/{n}; no answer on the card, and says so {gz}/{gn}; slowest",max(r["secs"] for r in R))
    for r in bad: print("  x",r["rep"],r["q"][:90],"=>",r["text"].replace("\n"," ")[:170])
