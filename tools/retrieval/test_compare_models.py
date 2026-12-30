"""compare_models.py with a pretend model server: no model, no downloads. python test_compare_models.py"""
import json, subprocess, sys, tempfile, unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
STUB = '''
import json, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def send(self, body, kind):
        self.send_response(200); self.send_header("content-type", kind); self.send_header("content-length", str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_GET(self): self.send(b"{}", "application/json")
    def do_POST(self):
        q = json.loads(self.rfile.read(int(self.headers["content-length"])))
        text = "Press hard on the wound. Call 911."
        if q.get("stream"):
            self.send(("data: " + json.dumps({"choices": [{"delta": {"content": text}}]}) + "\\n\\ndata: [DONE]\\n\\n").encode(), "text/event-stream")
        else:
            self.send(json.dumps({"choices": [{"message": {"content": text}}], "timings": {"prompt_per_second": 100.04, "predicted_per_second": 9.96}}).encode(), "application/json")
ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
'''


class Compare(unittest.TestCase):
    def test_one_works_one_fails_and_a_second_start_skips_the_finished_one(self):
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            (d / "stub.py").write_text(STUB, encoding="utf-8")
            plan = [{"name": "Broken", "cmd": [sys.executable, "-c", "raise SystemExit(3)"]},
                    {"name": "Pretend 4B", "cmd": [sys.executable, str(d / "stub.py"), "{port}"], "repeats": 1, "english_only": True}]
            (d / "plan.json").write_text(json.dumps(plan), encoding="utf-8")
            go = lambda: subprocess.run([sys.executable, str(HERE / "compare_models.py"), str(d / "plan.json"), "--out", str(d / "out")],
                                        capture_output=True, text=True, timeout=120)
            first = go()
            self.assertEqual(first.returncode, 0, first.stderr)
            self.assertIn("Broken -> the server stopped by itself (code 3)", first.stdout)
            r = json.loads((d / "out" / "pretend-4b.result.json").read_text(encoding="utf-8"))
            questions = json.loads((HERE.parents[1] / "mux/web/eval.json").read_text(encoding="utf-8"))["questions"]
            self.assertEqual(r["en"]["n"] + r["es"]["n"], len(questions))
            self.assertGreater(r["es"]["n"], 0)
            self.assertEqual((r["speed"], r["errors"]), ({"read": 100.0, "write": 10.0}, 0))
            page = (d / "out" / "summary.md").read_text(encoding="utf-8")
            self.assertIn("Not finished", page)
            self.assertIn("not made for Spanish", page)
            before = (d / "out" / "pretend-4b.answers.json").stat().st_mtime
            self.assertEqual(go().returncode, 0)
            self.assertEqual((d / "out" / "pretend-4b.answers.json").stat().st_mtime, before)


if __name__ == "__main__":
    unittest.main()
