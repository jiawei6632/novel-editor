// Offline query builder for Codex. No database credential or network access.
const fs = require('node:fs')
const path = require('node:path')
const uuid = value => {
  if (!/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(value)) throw Error('Invalid UUID')
  return value
}
const hex = s => Buffer.from(s, 'utf8').toString('hex')
const config = JSON.parse(fs.readFileSync(path.join(__dirname, '../../.env.codex'), 'utf8'))
const [op, arg] = process.argv.slice(2)
if (!['queue','context','propose'].includes(op)) throw Error('Expected queue, context or propose')
let sql = fs.readFileSync(path.join(__dirname, op + '.sql'), 'utf8')
  .replaceAll('__OWNER__', uuid(config.owner))
if (op === 'queue') sql = sql.replaceAll('__BOOK__', hex(arg || ''))
if (op === 'context') sql = sql.replaceAll('__NOTE__', uuid(arg))
if (op === 'propose') {
  const data = JSON.parse(fs.readFileSync(0, 'utf8'))
  if (!Array.isArray(data) || !data.length || data.length > 50) throw Error('Expected 1–50 proposals')
  for (const p of data) {
    for (const key of ['id','head','target']) uuid(p[key])
    for (const key of ['quote','reason','replacement','prefix','suffix']) {
      if (['prefix','suffix'].includes(key) && p[key] === undefined) continue
      if (typeof p[key] !== 'string') throw Error('Missing text field ' + key)
    }
  }
  sql = sql.replaceAll('__DATA__', hex(JSON.stringify(data)))
}
process.stdout.write(sql)
