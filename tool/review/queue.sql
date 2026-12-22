-- Read through the current head only. Parameters are hex-encoded by review.cjs.
with docs as (
  select h.doc_id::text id, h.head_id head, item d
  from public.editor_heads h join public.editor_events e
    on (e.owner_id,e.event_id)=(h.owner_id,h.head_id)
  cross join lateral jsonb_array_elements(e.items) item
  where h.owner_id='__OWNER__'::uuid and item->>'id'=h.doc_id::text
)
select b.d->>'name' as book, n.id, n.head, c.head target,
       c.d->>'title' chapter, n.d->>'type' kind, n.d->>'quote' quote,
       n.d->>'comment' comment, n.d->>'before' as pre, n.d->>'after' as post,
       n.d->>'source'=c.head::text as current
from docs n join docs c on c.id=n.d->>'ch' and c.d->>'kind'='chapter'
join docs b on b.id=n.d->>'book' and b.d->>'kind'='book'
where n.d->>'kind'='note' and n.d->>'status'='待修改'
  and c.d->>'book'=b.id
  and ('__BOOK__'='' or b.d->>'name'=convert_from(decode('__BOOK__','hex'),'UTF8'))
order by n.d->>'created',n.id;
