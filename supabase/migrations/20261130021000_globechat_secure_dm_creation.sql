-- DM creation needs a narrow privileged path because RLS must not allow users
-- to attach themselves to arbitrary existing conversations.
create or replace function private.gc_start_dm(p_other_user uuid)
returns uuid
language plpgsql
security definer
set search_path=public,auth,pg_temp
as $$
declare
  uid uuid := auth.uid();
  cid uuid;
begin
  if uid is null or p_other_user is null or p_other_user=uid then
    raise exception 'Invalid user';
  end if;

  if not exists(
    select 1 from public.gc_friendships f
    where f.status='accepted'
      and (
        (f.requester_id=uid and f.addressee_id=p_other_user)
        or
        (f.addressee_id=uid and f.requester_id=p_other_user)
      )
  ) then
    raise exception 'You must be friends before starting a direct message';
  end if;

  select a.conversation_id into cid
  from public.gc_dm_members a
  join public.gc_dm_members b on b.conversation_id=a.conversation_id
  where a.user_id=uid and b.user_id=p_other_user
  limit 1;

  if cid is null then
    insert into public.gc_dm_conversations(created_by)
    values(uid)
    returning id into cid;

    insert into public.gc_dm_members(conversation_id,user_id)
    values(cid,uid),(cid,p_other_user);
  end if;

  return cid;
end;
$$;
revoke all on function private.gc_start_dm(uuid) from public,anon,authenticated;
grant execute on function private.gc_start_dm(uuid) to authenticated;

-- The public RPC exposes only the friend-checked operation above.
create or replace function public.gc_start_dm(p_other_user uuid)
returns uuid
language sql
security invoker
set search_path=public,private,pg_temp
as $$
  select private.gc_start_dm(p_other_user);
$$;
revoke all on function public.gc_start_dm(uuid) from public,anon;
grant execute on function public.gc_start_dm(uuid) to authenticated;

-- Only the private RPC can create conversations; clients cannot create an
-- empty conversation and then attempt to attach themselves to someone else's.
drop policy if exists gc_dm_conversations_insert on public.gc_dm_conversations;
notify pgrst, 'reload schema';
