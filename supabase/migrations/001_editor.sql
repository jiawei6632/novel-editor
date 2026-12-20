-- Apply to a dedicated Supabase project. Every client request carries a user JWT.
begin;
create table public.editor_events (
  seq bigint generated always as identity primary key,
  owner_id uuid not null references auth.users(id) on delete cascade,
  event_id uuid not null,
  items jsonb not null check(jsonb_typeof(items)='array'),
  created_at timestamptz not null default now(),
  unique(owner_id,event_id)
);
create index editor_feed on public.editor_events(owner_id,seq);
create table public.editor_heads (
  owner_id uuid not null references auth.users(id) on delete cascade,
  doc_id uuid not null,
  head_id uuid not null,
  primary key(owner_id,doc_id),
  foreign key(owner_id,head_id) references public.editor_events(owner_id,event_id) on delete cascade
);
alter table public.editor_events enable row level security;
alter table public.editor_heads enable row level security;
revoke all on public.editor_heads, public.editor_events from public,anon,authenticated;
grant select on public.editor_events to authenticated;
create policy read_my_events on public.editor_events for select to authenticated
  using ((select auth.uid())=owner_id);

-- Only this function can append. Serialize one user's writes before assigning
-- sequence numbers so clients can safely advance a per-user cursor.
create function public.editor_push(p_id uuid, p_items jsonb)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  item jsonb;
  existing jsonb;
  head uuid;
begin
  if actor is null then raise exception 'sign in required'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or
     jsonb_array_length(p_items) not between 1 and 2 then
    raise exception 'invalid batch';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(actor::text));
  select items into existing from public.editor_events where owner_id=actor and event_id=p_id;
  if found then return existing=p_items; end if;
  for item in select value from jsonb_array_elements(p_items) loop
    if item->>'id' is null or coalesce(item->>'kind','') not in ('book','chapter','note','lore')
       or item->>'id' = item->>'base' then raise exception 'invalid document'; end if;
    select head_id into head from public.editor_heads
       where owner_id=actor and doc_id=(item->>'id')::uuid;
    if head is distinct from (item->>'base')::uuid then return false; end if;
  end loop;
  insert into public.editor_events(owner_id,event_id,items) values(actor,p_id,p_items);
  insert into public.editor_heads(owner_id,doc_id,head_id)
    select actor,(value->>'id')::uuid,p_id from jsonb_array_elements(p_items)
    on conflict(owner_id,doc_id) do update set head_id=excluded.head_id;
  return true;
end $$;
revoke all on function public.editor_push(uuid,jsonb) from public,anon;
grant execute on function public.editor_push(uuid,jsonb) to authenticated;
commit;
