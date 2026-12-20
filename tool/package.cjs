const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto')
const src=path.resolve(__dirname,'../build/web')
const out=fs.mkdtempSync(path.join(process.env.USERPROFILE,'release-'))
const assets=[]
function write(file,data){
 const dst=path.join(out,'public',file)
 fs.mkdirSync(path.dirname(dst),{recursive:true})
 fs.writeFileSync(dst,data)
 assets.push('/'+file)
}
for(const f of fs.readdirSync(src,{recursive:true})){
 const file=f.replaceAll('\\','/')
 if(!fs.statSync(path.join(src,file)).isFile()||! /^(canvaskit\/(chromium\/)?canvaskit\.(js|wasm)$|favicon.png|flutter_bootstrap.js|flutter.js|main.dart.js|manifest.json|version.json)$/.test(file)&&!file.startsWith('assets/')&&!file.startsWith('icons/'))continue
 write(file,fs.readFileSync(path.join(src,file)))
}
write('index.html',fs.readFileSync(path.join(src,'index.html'),'utf8').replace('<body>','<body style="margin:0;background:#f8f9f6"><div id="splash" style="font:18px system-ui;color:#216a5e;text-align:center;padding-top:32vh">小说编辑器<br><small>正在载入本机书库…</small></div><script>window.addEventListener("flutter-first-frame",()=>document.querySelector("#splash")?.remove());if("serviceWorker" in navigator)navigator.serviceWorker.register("/offline.js")</script>'))
write('offline.js',"const cacheName='novel-"+crypto.randomUUID()+"',files="+JSON.stringify(assets)+"\n"+fs.readFileSync(path.join(__dirname,'worker.js'),'utf8'))
write('_headers','/*\n  Referrer-Policy: no-referrer\n  X-Content-Type-Options: nosniff\n  X-Frame-Options: DENY\n  Cache-Control: public, max-age=0, must-revalidate\n')
fs.writeFileSync(path.join(out,'netlify.toml'),'[build]\n  publish = "public"\n  command = "echo Flutter static build"\n')
console.log(out)
