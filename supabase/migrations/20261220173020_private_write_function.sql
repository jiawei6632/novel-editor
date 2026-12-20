begin;
create schema editor_internal;
revoke all on schema editor_internal from public,anon;
grant usage on schema editor_internal to authenticated;
alter function public.editor_push(uuid,jsonb) set schema editor_internal;
revoke all on function editor_internal.editor_push(uuid,jsonb) from public,anon;
grant execute on function editor_internal.editor_push(uuid,jsonb) to authenticated;

-- This table is an implementation detail. No client directly reads or writes it.
create policy no_direct_head_access on public.editor_heads
  for all to authenticated using (false) with check (false);
create function public.editor_push(p_id uuid,p_items jsonb)
returns boolean language sql security invoker set search_path = '' as $$
  select editor_internal.editor_push(p_id,p_items);
$$;
revoke all on function public.editor_push(uuid,jsonb) from public,anon;
grant execute on function public.editor_push(uuid,jsonb) to authenticated;
commit;
