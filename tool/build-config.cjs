const fs = require('node:fs')
const path = require('node:path')
const { NOVEL_PROJECT_REF: project, NOVEL_PUBLISHABLE_KEY: key } = process.env
if (!/^[a-z0-9]{20}$/.test(project || '') || !/^sb_publishable_[A-Za-z0-9_-]+$/.test(key || '')) {
  throw Error('Set NOVEL_PROJECT_REF and NOVEL_PUBLISHABLE_KEY to the Supabase client settings.')
}
// A fresh checkout never contains the developer's local config. Refuse to overwrite one.
fs.writeFileSync(path.resolve(__dirname, '../lib/config.dart'), [
  "const project = '" + project + "';",
  "const endpoint = 'https://$project.supabase.co';",
  "const publishable = '" + key + "';",
  ''
].join('\n'), { flag: 'wx' })
