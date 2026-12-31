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
const nodes={}, $=id=>nodes[id]??={value:'',focus(){},querySelector:()=>({}),querySelectorAll:()=>[],append:x=>rendered.push(x)}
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
  assert.match(manual.manualEvidence('How does screen off hosting boost work?')[0].text,/^## Field 2/)
  for (const q of ['How do I translate phrases offline?', '¿Cómo traducir frases sin conexión?'])
    assert.match(manual.manualEvidence(q)[0].text,/^## Offline phrase translation/)
  const rows=vm.runInNewContext('meshPhrases',client)
  assert.equal(rows.length,29)
  for(const row of rows) for (const source of row) for(let i=0;i<4;i++)
    assert.equal(client.meshTranslation(source,i),row[i])
  for(const text of ['No estoy bien', 'Estoy bien?', 'I need help later','Received #-2','Reçu #3 extra','<img>'])
    assert.equal(client.meshTranslation(text,0),'')
  assert.equal(client.meshTranslation('Mwen anfòm',1),'Estoy bien')
  assert.equal(client.meshTranslation('Reçu #18',2),'Resevwa #18')
  console.log('PASS 464 phrase combinations, confirmation numbers and unmatched messages')
  for(const q of ['Direct transfer preview receive once', 'Prueba directa recibir una vez'])
    assert.match(manual.manualEvidence(q)[0].text,/^## Field 5 direct transfer preview/)
  for(const q of ['Where are my local conversation drafts?', 'Guardar borrador en borradores locales'])
    assert.match(manual.manualEvidence(q)[0].text,/^## Field 5 local conversation drafts/)
  for(const q of ['How to extend WiFi range with a relay?', '¿Cómo ampliar alcance con un repetidor WiFi?'])
    assert.match(manual.manualEvidence(q)[0].text,/^## Field 4/)
  client.crypto=require('node:crypto').webcrypto
  const requests=[],quick=[]
  for(const q of ['How do I install Bugout Field from another Android phone offline?', '¿Cómo instalar la app por WiFi sin internet desde otro teléfono?'])
    assert.match(manual.manualEvidence(q)[0].text,/^## Install Bugout Field/)
  let room='trip', loseResponse=true
  client.CFG={guest:true,meshField:true,meshPresence:true}
  client.document.createElement=()=>({style:{},append(x){this.reply=x}})
  $('quickChat').append=x=>quick.push(x)
  client.fetch=async(url,opt)=>{
    if(url==='chat'){
      requests.push(JSON.parse(opt.body))
      if(loseResponse) throw Error()
      return {ok:true,json:async()=>({ok:true,id:2})}
    }
    return {ok:true,json:async()=>url==='presence'?{people:['Ana']}:{room,msgs:messages}}
  }
  await client.showChat()
  await flush()
  $('chText').value=''
  quick[0].onclick()
  assert.equal($('chText').value,"I'm OK")
  quick[1].onclick()
  assert.equal($('chText').value,"I'm OK")
  assert.equal(requests.length,0)
  const send=()=>$('chForm').onsubmit({preventDefault(){}})
  await send()
  assert.match($('receipt').textContent,/unconfirmed/)
  loseResponse=false
  await send()
  await flush()
  assert.equal(requests.length,2)
  assert.deepEqual(requests[0],requests[1])
  assert.match(requests[0].requestId,/^[0-9a-f]{32}$/)
  assert.equal(requests[0].room,'trip')
  assert.match($('receipt').textContent,/Accepted by host #2/)
  rendered.at(-1).reply.onclick()
  assert.equal($('chText').value,'Received #1')
  $('meshLanguage').value='ht'
  $('meshLanguage').onchange()
  assert.equal($('chText').value,'Received #1')
  $('chText').value=''
  quick.at(-4).onclick()
  assert.equal($('chText').value,'Mwen anfòm')
  room='new group'
  await tick()
  assert.equal($('chLog').innerHTML,'')
  assert.equal($('chText').value,'')
  assert.match($('receipt').textContent,/Room changed/)
  console.log('PASS Field 2 draft shortcuts, retry identity, receipts, reply and session reset')
  const actions=[]
  client.CFG={platform:'android',mesh4:true,meshField:true,share:{on:false}}
  client.window.MuxNative={wifiGateway:()=>'192.168.12.1'}
  client.act=(...args)=>actions.push(args)
  client.sleep=async()=>{}
  await client.showChat()
  assert.match($('chatBody').innerHTML,/Join & relay/)
  assert.equal($('relayIp').value,'192.168.12.1')
  $('relayPin').value='123'
  await $('relayJoin').onclick()
  assert.equal(actions.length,0)
  $('relayIp').value='http://192.168.12.1:8085/#chat'
  $('relayPin').value='123456'
  await $('relayJoin').onclick()
  assert.deepEqual(actions,[['meshJoin','192.168.12.1|123456']])
  console.log('PASS Field 4 gateway prefill, code validation and room URL to native link action')
  client.fmt = n => String(n)
  client.navigator = {userAgent:'Mozilla/5.0 (Linux; Android 14)'}
  client.CFG={guest:true,meshField:true,meshPresence:true,installerBytes:3811349}
  await client.showChat()
  assert.match($('chatBody').innerHTML,/id="meshInstall"/)
  assert.match($('chatBody').innerHTML,/href="\/Bugout-Field\.apk"/)
  assert.ok($('chatBody').innerHTML.indexOf('id="meshInstall"') < $('chatBody').innerHTML.indexOf('Keep a shortcut to this room'))
  assert.doesNotMatch($('chatBody').innerHTML,/id="meshInstallUnavailable"/)
  client.CFG.installerBytes=0
  await client.showChat()
  assert.doesNotMatch($('chatBody').innerHTML,/id="meshInstall"/)
  assert.match($('chatBody').innerHTML,/id="meshInstallUnavailable"/)
  client.CFG.installerBytes=3811349
  client.navigator.userAgent='Mozilla/5.0 (iPhone)'
  await client.showChat()
  assert.doesNotMatch($('chatBody').innerHTML,/id="meshInstall(Card|Unavailable)?"/)
  assert.match($('chatBody').innerHTML,/Keep a shortcut to this room/)
  client.CFG={platform:'android',mesh4:true,meshField:true,share:{on:true,url:'http://192.168.1.1/'},hotspot:{ssid:'Test',pass:'example1'}}
  client.window.MuxNative.boostLeft=()=>0
  await client.showChat()
  assert.match($('chatBody').innerHTML,/id="meshInstallInvite"/)
  assert.doesNotMatch($('chatBody').innerHTML,/id="meshInstall"/)
  console.log('PASS offline installer: Android available, unavailable, iPhone browser, and host directions')
  client.has = name => name !== 'meshContacts'
  await client.showChat()
  assert.doesNotMatch($('chatBody').innerHTML,/id="meshContacts"/)
  client.has = () => true
  await client.showChat()
  assert.match($('chatBody').innerHTML,/id="meshContacts"/)
  $('meshContacts').onclick()
  assert.deepEqual(actions.at(-1),['meshContacts','en'])
  client.CFG.guest=true
  await client.showChat()
  assert.doesNotMatch($('chatBody').innerHTML,/id="meshContacts"/)
  client.CFG.guest=false
  delete client.window.MuxNative
  await client.showChat()
  assert.doesNotMatch($('chatBody').innerHTML,/id="meshContacts"/)
  console.log('PASS contact test: native Field 5 only; public and browser guest isolation')
}
test().catch(e=>{console.error(e);process.exitCode=1})
