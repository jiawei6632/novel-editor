-- One transaction. The only event payload is the server's existing note
-- plus the review fields below. No client role, public RPC or key is added.
do $review$
declare
  owner_key constant uuid := '__OWNER__';
  proposals constant jsonb := convert_from(decode('__DATA__','hex'),'UTF8')::jsonb;
  p jsonb;
  n jsonb;
  body text;
  original text;
  new_head uuid;
begin
  if jsonb_array_length(proposals) not between 1 and 50 then
    raise exception 'Expected 1 to 50 proposals';
  end if;
  -- Same per-library serialization as editor_push. Recheck both heads
  -- after locking, including on retries and duplicate IDs within a batch.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(owner_key::text));
  for p in select value from jsonb_array_elements(proposals) loop
    select item into strict n from public.editor_heads h
    join public.editor_events e on (e.owner_id,e.event_id)=(h.owner_id,h.head_id)
    cross join lateral jsonb_array_elements(e.items) item
    where h.owner_id=owner_key and h.doc_id::text=p->>'id'
      and h.head_id::text=p->>'head' and item->>'id'=h.doc_id::text
      and item->>'kind'='note' and item->>'status'='待修改'
      and item->>'quote'=p->>'quote' and length(item->>'quote')>0;

    select item->>'text' into strict body from public.editor_heads h
    join public.editor_events e on (e.owner_id,e.event_id)=(h.owner_id,h.head_id)
    cross join lateral jsonb_array_elements(e.items) item
    where h.owner_id=owner_key and h.doc_id::text=n->>'ch'
      and h.head_id::text=p->>'target' and item->>'id'=h.doc_id::text
      and item->>'kind'='chapter' and item->>'book'=n->>'book';

    original := coalesce(p->>'prefix','') || (n->>'quote') || coalesce(p->>'suffix','');
    if body is null or strpos(body,original)=0
       or jsonb_typeof(p->'replacement') is distinct from 'string'
       or jsonb_typeof(p->'reason') is distinct from 'string'
       or btrim(p->>'reason')='' or p->>'replacement'=original
       or length(p->>'replacement')>16000 or length(original)>16000 then
      raise exception 'Invalid or outdated proposal for %',p->>'id';
    end if;
    new_head := gen_random_uuid();
    -- Older clients only know how to replace the exact highlighted text.
    -- Keep extended ranges out of their approval path.
    n := (n - 'head' - 'target' - 'replacement') || jsonb_build_object(
      'status','待确认','base',p->>'head',
      'time',clock_timestamp(),'v',(n->>'v')::int+1,
      'codex',jsonb_build_object('target',p->>'target',
        'replacement',p->>'replacement','reason',p->>'reason',
        'prefix',coalesce(p->>'prefix',''),'suffix',coalesce(p->>'suffix','')));
    insert into public.editor_events(owner_id,event_id,items)
      values(owner_key,new_head,jsonb_build_array(n));
    update public.editor_heads set head_id=new_head
      where owner_id=owner_key and doc_id::text=n->>'id' and head_id::text=p->>'head';
    if not found then raise exception 'Note changed'; end if;
  end loop;
end $review$;
