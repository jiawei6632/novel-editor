-- Only retrieve a chapter through an open note in the bound library.
select c.head_id target, chapter->>'text' as body
from public.editor_heads h join public.editor_events e
  on (e.owner_id,e.event_id)=(h.owner_id,h.head_id)
cross join lateral jsonb_array_elements(e.items) n
join public.editor_heads c on c.owner_id=h.owner_id and c.doc_id::text=n->>'ch'
join public.editor_events ce on (ce.owner_id,ce.event_id)=(c.owner_id,c.head_id)
cross join lateral jsonb_array_elements(ce.items) chapter
where h.owner_id='__OWNER__'::uuid and h.doc_id='__NOTE__'::uuid
  and n->>'id'=h.doc_id::text and n->>'kind'='note' and n->>'status'='待修改'
  and chapter->>'id'=c.doc_id::text and chapter->>'kind'='chapter'
  and chapter->>'book'=n->>'book';
