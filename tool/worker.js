async function install(){
 const cache=await caches.open(cacheName)
 const queue=files.slice()
 async function run(){
   while(queue.length){
     const key=queue.shift()
     for(let attempt=0;attempt<3;attempt++){
       try{
         const r=await fetch(key,{cache:'no-cache'})
         if(!r.ok)throw Error(key)
         const bytes=await r.arrayBuffer()
         await cache.put(key,new Response(bytes,{headers:{'Content-Type':r.headers.get('content-type')||'application/octet-stream'}}))
         break
       }catch(error){if(attempt===2)throw error}
     }
   }
 }
 await Promise.all([run(),run(),run()])
 // Take over only when every offline asset is cached. Never reload an editor.
 await self.skipWaiting()
}
self.addEventListener('install',e=>e.waitUntil(install()))
self.addEventListener('activate',e=>e.waitUntil((async()=>{
 for(const key of await caches.keys())if(key.startsWith('novel-')&&key!==cacheName)await caches.delete(key)
 await clients.claim()
})()))
self.addEventListener('fetch',e=>{
 const u=new URL(e.request.url)
 if(u.origin!==location.origin||e.request.method!=='GET')return
 const key=u.pathname==='/'?'/index.html':u.pathname
 if(files.includes(key))e.respondWith(caches.open(cacheName).then(async c=>(await c.match(key))||fetch(e.request)))
})
