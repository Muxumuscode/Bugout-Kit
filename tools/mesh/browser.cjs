// Smoke-test the actual web client with a simulated local Android bridge and room.
const http = require('node:http'), fs = require('node:fs'), {execFile}=require('node:child_process')
const chrome = require('node:util').promisify(execFile)
const assert = require('node:assert/strict')
const html=fs.readFileSync('mux/web/index.html','utf8')
const cfg={mesh4:true,relayDepth:1,relayCode:"654321",relayParent:"192.168.7.1",meshField:true,meshPresence:true,platform:'android',share:{on:true,url:'http://192.168.1.1/'},
  hotspot:{ssid:'Test',pass:'12345678'},actions:['hotspot','meshShortcut','meshContacts'],emergency:'911'}
const server=http.createServer(async(req,res)=>{
  const path=req.url.split('?')[0]
  if(path==='/host'||path==='/guest'){
    res.setHeader('Content-Type','text/html;charset=utf-8')
    const bridge=path==='/host'?'window.MuxNative={config:()=>JSON.stringify('+JSON.stringify(cfg)+'),boostLeft:()=>0,act(){}};':''
    const language=path==='/host'?'ht':'fr'
    return res.end(html.replace('<head>','<head><script>localStorage.meshLanguage="'+language+'";'+bridge+'</script>'))
  }
  if(['/cards.json','/cards-es.json','/emergency.json','/manual.md','/vendor/qrcode.js'].includes(path))
    return res.end(fs.readFileSync('mux/web'+path))
  if(path==='/mux.json')return res.end(JSON.stringify({...cfg,guest:true,platform:'guest',actions:[],installerBytes:(req.headers['user-agent']||'').includes('FieldNoInstaller')?0:3811349}))
  if(path==='/chat')return res.end(JSON.stringify({room:'trial',depth:1,msgs:[{id:3,name:'Ana',text:'Estoy bien',t:12}]}))
  if(path==='/presence')return res.end(JSON.stringify({people:['Ana','José']}))
  res.writeHead(404);res.end()
})
server.listen(0,'127.0.0.1',async()=>{
  try{
    for(const role of ['host','guest','android-guest','android-unavailable']){
      const host=role==='host', android=role.startsWith('android-')
      const url='http://127.0.0.1:'+server.address().port+'/'+(host?'host':'guest')+'#chat'
      const ua=android?['--user-agent=Mozilla/5.0 (Linux; Android 14; Pixel 6) AppleWebKit/537.36 Chrome/130 Mobile Safari/537.36'+(role==='android-unavailable'?' FieldNoInstaller':'')]:[]
      const {stdout}=await chrome(process.env.CHROME||'google-chrome',['--headless','--disable-gpu','--no-first-run','--window-size=390,844','--virtual-time-budget=8500','--dump-dom',...ua,url],{maxBuffer:16000000,timeout:30000})
      const page=stdout.replace(/<script[^>]*>[\s\S]*?<\/script>/gi,'')
      for(const term of ['Wi-Fi relays: 1','Estoy bien','José','id="quickChat"',role==='host'?'↳ Mwen anfòm':'↳ Je vais bien',role==='host'?'Konfime #3':'Confirmer #3'])
        assert.ok(page.includes(term),role+' missing '+term)
      for(const term of ['654321','id="meshBoost"','id="meshPin"','id="meshStop"','id="meshContacts"'])
        assert.equal(page.includes(term),role==='host',role+' '+term)
      if(host)assert.ok((page.match(/<svg/g)||[]).length>=2,'two QR images')
      assert.equal(page.includes('id="meshInstallInvite"'),host,role+' host install instructions')
      assert.equal(page.includes('id="meshInstall"'),role==='android-guest',role+' visible Android installer')
      assert.equal(page.includes('id="meshInstallUnavailable"'),role==='android-unavailable',role+' unavailable fallback')
      if(role==='android-guest'){
        assert.ok(page.indexOf('id="meshInstall"')<page.indexOf('Keep a shortcut to this room'),'installer is visible before collapsed shortcut')
        assert.ok(page.includes('href="/Bugout-Field.apk"'),'original single APK endpoint')
      }
      console.log('PASS Chrome mobile window',role)
    }
  }catch(e){console.error(e.message.slice(0,500));process.exitCode=1}
  finally{server.close()}
})
