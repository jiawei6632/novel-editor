const fs=require('node:fs'),path=require('node:path'),http=require('node:http'),{chromium}=require('playwright')
const root=process.argv[2],prod=root.startsWith('https:')
const types={'.js':'text/javascript','.wasm':'application/wasm','.json':'application/json','.html':'text/html','.svg':'image/svg+xml','.ttf':'font/ttf','.png':'image/png'}
const server=http.createServer((req,res)=>{
 const p=path.join(root,req.url==='/'?'index.html':req.url.split('?')[0])
 if(!p.startsWith(root)||!fs.existsSync(p)){res.writeHead(404);return res.end()}
 res.setHeader('content-type',types[path.extname(p)]||'application/octet-stream')
 res.end(fs.readFileSync(p))
})
;(async()=>{
 if(!prod)await new Promise(r=>server.listen(0,'127.0.0.1',r))
 const url=prod?root:'http://127.0.0.1:'+server.address().port
 const b=await chromium.launch({channel:'chrome',headless:true,args:['--disable-gpu','--disable-crash-reporter','--disable-features=Crashpad']})
 try{
 const p=await b.newPage({viewport:{width:1400,height:900}})
 p.setDefaultTimeout(90000)
 p.on('pageerror',e=>console.log('ERROR',e.message))
 p.on('console',m=>{if(['warning','error'].includes(m.type()))console.log(m.text().slice(0,220))})
 p.on('response',r=>{if(!r.ok())console.log(r.status(),r.url().split('?')[0])})
 await p.goto(url)
 await p.waitForSelector('flt-glass-pane',{state:'attached'})
 await p.waitForTimeout(2200)
 await p.screenshot({path:'test/desktop.png'})
 await p.setViewportSize({width:390,height:844})
 await p.waitForTimeout(600)
 await p.screenshot({path:'test/mobile.png'})
 console.log(await p.evaluate(async()=>[await caches.keys(),(await navigator.serviceWorker.getRegistrations()).map(r=>[r.installing?.state,r.active?.state])]))
 await p.waitForFunction(()=>navigator.serviceWorker.controller!=null)
 await p.context().setOffline(true)
 await p.reload()
 await p.waitForSelector('flt-glass-pane',{state:'attached'})
 await p.waitForTimeout(1200)
 await p.screenshot({path:'test/offline.png'})
 console.log('offline reload succeeded')
 }finally{await b.close();server.close()}
})()
