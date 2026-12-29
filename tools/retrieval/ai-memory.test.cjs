// Every way of starting the AI must stop it from keeping copies of earlier questions (up to 8 GB). node --test tools/retrieval/ai-memory.test.cjs
const test = require('node:test'), assert = require('node:assert'), fs = require('fs'), path = require('path');
const rd = f => fs.readFileSync(path.join(__dirname, '../..', f), 'utf8');
for (const f of ['mux/pc/bugout-mux.ps1', 'drive/AI/pick.ps1', 'drive/AI/ask-bugout.sh', 'mux/linux/bugout-kit.py'])
  test(f + ' keeps no copies of earlier questions', () => {
    const s = rd(f), at = s.search(/LLAMA_ARG_CACHE_RAM\s*=\s*'?0\b/);
    assert.ok(at >= 0); assert.match(s, /LLAMA_ARG_CTX_CHECKPOINTS\s*=\s*'?4\b/);
    assert.ok(at < s.search(/'--server'|--server --host/), 'set before the AI starts');
  });
test('the phone app too', () => assert.match(rd('android/app/src/main/java/io/github/muxumuscode/bugoutmux/Engines.kt'), /"--cache-ram", "0"/));
