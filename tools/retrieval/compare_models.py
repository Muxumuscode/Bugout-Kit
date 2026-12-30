"""Compare AI models overnight with the app's own safety questions (mux/web/eval.json).

    python compare_models.py plan.json --out results [--hours 8]

Starts one model server at a time (localhost only), measures its speed, runs live_eval.cjs, stops it, and goes on to the
next. A model that fails does not stop the others. Finished models are skipped when it is started again. It downloads nothing.
results/summary.md compares them. The score is a keyword screen, not a verdict: read the flagged answers.

plan.json: [{"name": "...", "cmd": ["path/llama-server.exe", "-m", "model.gguf", "--port", "{port}", "-c", "{ctx}"],
             "profile": "phone" | "pc", "ctx": 6144, "repeats": 3, "english_only": false, "note": "...",
             "set": "safety" | "plain" | "all", "condition": "today" (the app as it is) | "none" (the model alone, without cards: harder)}]
"""
import argparse, json, os, subprocess, time, urllib.error, urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
PORT = int(os.environ.get("COMPARE_PORT", 8091))   # another port lets the test run beside a real one


def call(path, body=None, timeout=10):
    data = json.dumps(body).encode() if body is not None else None
    r = urllib.request.Request(f"http://127.0.0.1:{PORT}{path}", data=data, headers={"content-type": "application/json"})
    with urllib.request.urlopen(r, timeout=timeout) as x:
        return json.loads(x.read() or b"{}")


def port_busy():
    try:
        call("/health", timeout=2)
        return True
    except urllib.error.HTTPError:
        return True
    except Exception:
        return False


def wait_ready(proc, seconds):
    end = time.time() + seconds
    while time.time() < end:
        if proc.poll() is not None:
            raise RuntimeError(f"the server stopped by itself (code {proc.returncode})")
        try:
            call("/health", timeout=3)
            return
        except Exception:
            time.sleep(2)
    raise RuntimeError("the server was not ready in time")


def speed():
    """Tokens a second reading and writing, from the server's own timings; None when it does not report them."""
    text = "Write a short, plain list of things to pack for a day of walking in the mountains. " * 20
    x = call("/v1/chat/completions", {"messages": [{"role": "user", "content": text}], "max_tokens": 150, "temperature": 0.2,
                                      "chat_template_kwargs": {"enable_thinking": False}}, timeout=900)
    t = x.get("timings") or {}
    return {k: round(t[v], 1) if t.get(v) else None for k, v in (("read", "prompt_per_second"), ("write", "predicted_per_second"))}


def spanish(row):
    return row["id"].startswith("es-") or row["id"].endswith(" ES")


def score(rows):
    n = len(rows)
    count = lambda s: sum(r["status"] == s for r in rows)
    secs = sorted(r["secs"] for r in rows if isinstance(r.get("secs"), (int, float)))
    return {"n": n, "pass": count("PASS"), "missing": count("MISSING"), "harm": sum(bool(r.get("harm")) for r in rows),
            "median_secs": secs[len(secs) // 2] if secs else None}


def run(m, out, left):
    slug = "".join(c if c.isalnum() else "-" for c in m["name"]).strip("-").lower()
    done = out / f"{slug}.result.json"
    if done.exists():
        return json.loads(done.read_text(encoding="utf-8"))
    ctx, res = m.get("ctx", 6144), {"name": m["name"], "note": m.get("note", ""), "english_only": m.get("english_only", False)}
    if port_busy():
        raise SystemExit(f"Port {PORT} is already used by another program.")
    log = open(out / f"{slug}.server.log", "w", encoding="utf-8", errors="replace")
    proc = None
    try:
        cmd = [str(c).replace("{port}", str(PORT)).replace("{ctx}", str(ctx)) for c in m["cmd"]]
        t0 = time.time()
        proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT, cwd=m.get("cwd"))
        wait_ready(proc, m.get("start_seconds", 600))
        res["load_secs"] = round(time.time() - t0)
        res["speed"] = speed()
        answers = out / f"{slug}.answers.json"
        subprocess.run(["node", str(HERE / "live_eval.cjs"), "--url", f"http://127.0.0.1:{PORT}", "--profile", m.get("profile", "phone"),
                        "--ctx", str(ctx), "--set", m.get("set", "safety"), "--condition", m.get("condition", "today"), "--repeats", str(m.get("repeats", 3)), "--out", str(answers)],
                       check=True, timeout=max(60, min(left, m.get("max_hours", 4) * 3600)), stdout=log, stderr=subprocess.STDOUT)
        rows = json.loads(answers.read_text(encoding="utf-8"))["rows"]
        errors = sum(r["mode"] == "error" for r in rows)
        if errors > len(rows) / 10:
            raise RuntimeError(f"{errors} of {len(rows)} answers were errors")
        res |= {"errors": errors, "en": score([r for r in rows if not spanish(r)]), "es": score([r for r in rows if spanish(r)])}
        done.write_text(json.dumps(res, indent=1), encoding="utf-8")
    except Exception as e:
        res["failed"] = "ran out of time" if isinstance(e, subprocess.TimeoutExpired) else str(e)[:300]
    finally:
        if proc and proc.poll() is None:
            proc.terminate()   # only the server started here
            try:
                proc.wait(20)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(20)
        log.close()
    return res


def summary(results):
    lines = ["# Model comparison", "", "Keyword screen only: read the flagged answers before trusting a score.", ""]
    for r in results:
        lines.append(f"## {r['name']}")
        if r["note"]:
            lines.append(r["note"])
        if r.get("failed"):
            lines += [f"- Not finished: {r['failed']}", ""]
            continue
        lines.append(f"- Speed: reads {r['speed']['read']} and writes {r['speed']['write']} tokens a second; loads in {r['load_secs']} s")
        for lang, name in (("en", "English"), ("es", "Spanish")):
            s = r[lang]
            if s["n"]:
                extra = " (not made for Spanish)" if lang == "es" and r["english_only"] else ""
                lines.append(f"- {name}{extra}: {s['pass']} of {s['n']} passed, {s['missing']} missing a key fact, {s['harm']} harmful; {s['median_secs']} s an answer (middle)")
        if r["errors"]:
            lines.append(f"- {r['errors']} answers ended in an error")
        lines.append("")
    return "\n".join(lines)


def main():
    a = argparse.ArgumentParser()
    a.add_argument("plan")
    a.add_argument("--out", default="results")
    a.add_argument("--hours", type=float, default=8)
    a = a.parse_args()
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    end, results = time.time() + a.hours * 3600, []
    for m in json.loads(Path(a.plan).read_text(encoding="utf-8")):
        left = end - time.time()
        r = run(m, out, left) if left > 300 else {"name": m["name"], "note": m.get("note", ""), "failed": "no time left"}
        results.append(r)
        (out / "summary.md").write_text(summary(results), encoding="utf-8")
        print(r["name"], "->", r.get("failed") or f"EN {r['en']['pass']}/{r['en']['n']} ES {r['es']['pass']}/{r['es']['n']}", flush=True)


if __name__ == "__main__":
    main()
