// node tools/mesh/phrase-card.cjs > Bugout-Phrases.html
const fs=require('node:fs'), vm=require('node:vm')
const html=fs.readFileSync('mux/web/index.html','utf8')
const rows=vm.runInNewContext(html.slice(html.indexOf('const meshPhrases ='),html.indexOf('const meshAck ='))+'meshPhrases')
if(rows.length!==29 || !rows.every(r=>r.length===4)) throw Error('Review phrasebook changes')
const names=['English','Español','Kreyòl ayisyen','Français']
const options=names.map((n,i)=>'<option value="'+i+'">'+n+'</option>').join('')
const fallback=rows.map(r=>'<p>'+r.map(s=>s.replaceAll('&','&amp;').replaceAll('<','&lt;')).join('<br>')+'</p>').join('')
console.log(`<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="dark"><title>Bugout · 29 phrases</title>
<style>
*{box-sizing:border-box}body{font:18px/1.4 system-ui,sans-serif;background:#0b191b;color:#eef8f6;margin:auto;padding:0 15px 30px;max-width:540px}
header{position:sticky;top:0;padding:16px 0 10px;background:#0b191b}b{font-size:14px;letter-spacing:.12em;color:#9de1c9}
nav{display:grid;grid-template-columns:1fr 48px 1fr;gap:6px;margin:12px 0}
button,select{background:#193235;color:inherit;border:1px solid #375453;border-radius:12px;font:inherit;min-height:48px;padding:10px;min-width:0}
select{width:100%;font-size:16px;padding:6px}button{cursor:pointer}main button{display:block;width:100%;text-align:left;margin:7px 0;padding:12px 15px}
main button[aria-pressed=true],#swap{background:#a8f0cf;color:#0b2420}
article{background:#fff4d9;color:#14282b;padding:18px;border-radius:15px}strong{display:block;font-size:clamp(24px,7vw,36px);line-height:1.13;margin-top:9px;overflow-wrap:anywhere}
small{display:block;margin-top:8px;color:#b3ceca;font-size:14px}p{border-bottom:1px solid #567;padding-bottom:10px}
</style>
<noscript><h2>Bugout · 29</h2>${fallback}</noscript>
<header><b>BUGOUT &nbsp; / &nbsp; 29</b>
<nav><select id="from" aria-label="From">${options}</select><button id="swap" aria-label="Swap languages">⇄</button><select id="to" aria-label="To">${options}</select></nav>
<article aria-live="polite"><span id="original"></span><strong id="translated"></strong></article>
<small id="hint"></small></header><main></main>
<script>
const rows=${JSON.stringify(rows).replaceAll('<','\\u003c')}, langs=['en','es','ht','fr']
const by=id=>document.getElementById(id), a=by('from'), b=by('to')
a.value='1'; b.value='2'
let index=26
function show(){
  by('original').textContent=rows[index][a.value];by('original').lang=langs[a.value]
  by('translated').textContent=rows[index][b.value];by('translated').lang=langs[b.value]
  document.querySelectorAll('main button').forEach((el,i)=>el.setAttribute('aria-pressed',i===index))
}
function draw(){
  document.documentElement.lang=langs[a.value]
  by('hint').textContent=['Tap a phrase to show it. Nothing is sent.','Toca una frase para mostrarla. No se envía nada.','Peze yon fraz pou montre l. Pa gen anyen ki voye.','Touchez une phrase pour l’afficher. Aucun envoi.'][a.value]
  const list=document.querySelector('main');list.textContent=''
  rows.forEach((row,i)=>{const btn=document.createElement('button');btn.textContent=row[a.value];btn.onclick=()=>{index=i;show()};list.append(btn)})
  show()
}
a.onchange=b.onchange=draw
by('swap').onclick=()=>{const old=a.value;a.value=b.value;b.value=old;draw()}
draw()
</script></html>`)
