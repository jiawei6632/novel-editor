begin;
do $check$
declare
  u1 uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  doc uuid := gen_random_uuid();
  event uuid := gen_random_uuid();
  batch jsonb := jsonb_build_array(jsonb_build_object('id',doc,'kind','chapter','text','测试'));
begin
  insert into auth.users(id) values(u1),(u2);
  perform set_config('request.jwt.claim.sub',u1::text,true);
  set local role authenticated;
  if not public.editor_push(event,batch) then raise exception 'initial commit'; end if;
  if not public.editor_push(event,batch) then raise exception 'retry'; end if;
  if public.editor_push(gen_random_uuid(),batch) then raise exception 'stale overwrite'; end if;
  if (select count(*) from public.editor_events where event_id=event)<>1 then raise exception 'missing'; end if;
  perform set_config('request.jwt.claim.sub',u2::text,true);
  if exists(select from public.editor_events where event_id=event) then raise exception 'RLS'; end if;
  reset role;
end $check$;
rollback;
