// Run from repository root with node tools/mesh/test.cjs
const fs = require('node:fs'), vm = require('node:vm'), assert = require('node:assert/strict')
const read = path => fs.readFileSync('mux/web/'+path,'utf8').replace(/\r/g,'')
const html = read('index.html')
const section = (a,b) => html.slice(html.indexOf(a),html.indexOf(b,html.indexOf(a)))
const manual = {MANUAL:read('manual.md').split(/\n(?=## )/).filter(x=>x.startsWith('## '))}
vm.runInNewContext(section('const fold =','\n')+'\n'+section('const STOP =','const isES')+section('function manualEvidence','function kbEvidence'),manual)
for(const question of ['How do I pin the Mesh shortcut on my home screen?', '¿Cómo agrego el acceso directo de Mesh al inicio?']){
  assert.match(manual.manualEvidence(question)[0].text,/^## Bugout Mesh shortcut/)
}
let tick, online=true, posts=0, warning='', messages=[], rendered=[], codes=[]
const nodes={}, $=id=>nodes[id]??={value:'',append:x=>rendered.push(x)}
const client={ $,AbortController,setTimeout,clearTimeout,clearInterval,setInterval:f=>{tick=f},
  L:x=>x,t:x=>x,esc:String,emgNum:()=>911,has:()=>true,busyBtn:f=>f,W:new Proxy({},{get:()=>()=>''}),
  localStorage:{},document:{createElement:()=>({})},muxToast:x=>warning=x,loadConfig:async()=>{},
  CFG:{guest:true,meshPresence:true},window:{qrcode:true},qrcode:()=>({addData:x=>codes.push(x),make(){},createSvgTag:()=>''}),
  fetch: async (url,opt)=>{
    if(url==='chat') posts++
    if(!online) throw Error()
    return {ok:true,json:async()=>url==='presence'?{people:['José','Ana']}:url==='chat'?{ok:true}:{msgs:messages}}
  }}
vm.runInNewContext(section('let chatTimer','async function showTalk'),client)
const flush=()=>new Promise(resolve=>setImmediate(resolve))
async function test(){
  await client.showChat()
  await flush()
  assert.match($('meshPeople').textContent,/José · Ana/)
  assert.doesNotMatch($('chatBody').innerHTML,/meshPin/)
  online=false
  await tick()
  assert.match($('meshState').textContent,/Disconnected/)
  assert.equal($('meshPeople').textContent,'')
  $('chName').value='José'
  $('chText').value='Aquí 👋'
  await $('chForm').onsubmit({preventDefault(){}})
  assert.equal(posts,1)
  assert.equal($('chText').value,'Aquí 👋')
  assert.match(warning,/unconfirmed/)
  online=true
  messages=[{id:1,t:1,name:'Ana',text:'Hola'}]
  await Promise.all([tick(),tick()])
  await tick()
  assert.equal(rendered.length,1)
  assert.match($('meshState').textContent,/Connected/)
  client.CFG={platform:'android',share:{on:true,url:'http://192.168.1.1/'},hotspot:{ssid:'Test',pass:'example1'}}
  await client.showChat()
  assert.equal(codes.length,2)
  assert.match(codes[0],/^WIFI:/)
  assert.match(codes[1],/#chat/)
  assert.match($('chatBody').innerHTML,/meshPin/)
  console.log('PASS manual EN/ES, roster, disconnect, draft retention, recovery, deduplication, host invites')
}
test().catch(e=>{console.error(e);process.exitCode=1})
