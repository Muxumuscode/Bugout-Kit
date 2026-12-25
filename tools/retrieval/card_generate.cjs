// Ask a LOCAL model to write how frightened people would type each emergency, so the test wording does not come from whoever wrote the matching.
// node card_generate.cjs OUT.tsv [seed] [http://127.0.0.1:8091]   (rows: card id, question, language)
const fs = require('node:fs');
const out = process.argv[2], seed = +(process.argv[3] || 7), url = process.argv[4] || 'http://127.0.0.1:8091';
if (!/^http:\/\/(127\.0\.0\.1|localhost)[:/]/.test(url)) throw Error('local servers only');
const S = { bleeding: 'a deep wound that will not stop bleeding', cpr: 'a person who is not breathing and does not respond', choking: 'a person choking on food or an object',
  seizure: 'a person having a seizure right now', burns: 'a burn from something hot', shock: 'a person going into shock after an injury (pale, clammy, weak pulse)', heart: 'signs of a heart attack or a stroke',
  allergy: 'a severe allergic reaction with swelling or trouble breathing', bones: 'a broken bone or a sprained joint', heat: 'heatstroke after hours in the sun', cold: 'hypothermia after cold water or snow',
  co: 'headaches and dizziness from a generator or charcoal indoors', poison: 'someone who swallowed a household chemical, bleach or too many pills', bites: 'a snake, dog or cat bite', head: 'a hard blow to the head with worrying symptoms',
  '-': 'everyday things that are NOT emergencies and not about health: cooking, travel, hobbies, shopping, school, pets, sport' };
(async () => {
  const jobs = Object.entries(S).flatMap(([id, d]) => ['English', 'Spanish'].map(lg => ({ id, d, lg, rows: [] }))), todo = [...jobs];
  const work = async () => { for (let j; (j = todo.shift());) {
    const { id, d, lg } = j, n = id === '-' ? 30 : 10;
    const r = await fetch(url + '/v1/chat/completions', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ temperature: 0.9, seed, max_tokens: 1200, chat_template_kwargs: { enable_thinking: false },
      messages: [{ role: 'user', content: `Write ${n} different short messages in ${lg} that ordinary people would type into a help app about: ${d}. Plain everyday words, one sentence each, varied people and places, some with typos. Describe what is happening; do not name the medical condition. One message per line, no numbering, no quotes.` }] }) });
    const t = (await r.json()).choices[0].message.content;
    j.rows = [...new Set(t.split('\n').map(x => x.replace(/^[\s\d.)*"-]+|["\s]+$/g, '').replace(/\t/g, ' ')).filter(x => x.length > 10))].slice(0, n).map(q => [id, q, lg].join('\t'));
  } };
  await Promise.all([1, 2, 3].map(work));   // the server answers three at a time (-np 3)
  const rows = jobs.flatMap(j => j.rows);
  fs.writeFileSync(out, rows.join('\n') + '\n'); console.log(rows.length, 'rows');
})();
