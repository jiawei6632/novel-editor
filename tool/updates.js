window.addEventListener('flutter-first-frame',()=>document.querySelector('#splash')?.remove())
if ('serviceWorker' in navigator) {
  const sw = navigator.serviceWorker
  let previous = sw.controller
  sw.addEventListener('controllerchange', () => {
    const current = sw.controller
    const updated = previous && current && current !== previous
    previous = current
    if (!updated || document.querySelector('#upgrade')) return
    const banner = document.createElement('aside')
    banner.id = 'upgrade'
    banner.style.cssText = 'position:fixed;bottom:80px;left:50%;width:max-content;max-width:82%;transform:translateX(-50%);z-index:10000;background:#183d36;color:white;padding:12px 18px;border-radius:14px;font:14px system-ui;box-shadow:0 5px 24px #0002'
    banner.textContent = '新版已就绪，请先保存并同步，再刷新页面。'
    const hide = document.createElement('button')
    hide.textContent = '知道了'
    hide.style.cssText = 'border:0;background:#e4f1eb;color:#183d36;border-radius:8px;padding:7px 10px;margin-left:8px'
    hide.onclick = () => banner.remove()
    banner.append(hide)
    document.body.append(banner)
  })
  sw.register('/offline.js',{updateViaCache:'none'}).then(reg => {
    let checked = Date.now()
    document.addEventListener('visibilitychange',()=>{
      if(!document.hidden && Date.now()-checked > 60000){
        checked = Date.now()
        reg.update().catch(()=>{})
      }
    })
  }).catch(()=>{})
}
