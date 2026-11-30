-- Lock down social and role-management write paths.
-- 1) New public-server joins must always be ordinary members.
drop policy if exists gc_members_insert on public.gc_server_members;
create policy gc_members_insert on public.gc_server_members
for insert to authenticated
with check (
  user_id=(select auth.uid())
  and (
    (role='member' and exists(
      select 1 from public.gc_servers s
      where s.id=server_id and s.is_public
    ))
    or
    (role='owner' and exists(
      select 1 from public.gc_servers s
      where s.id=server_id and s.owner_id=(select auth.uid())
    ))
  )
);

-- 2) Only owners/admins may change member roles; no one can promote a member
-- to owner through the table API.
create or replace function private.gc_is_server_admin(p_server_id uuid)
returns boolean
language sql stable security definer
set search_path=public,pg_temp
as $$
  select auth.uid() is not null and exists(
    select 1 from public.gc_server_members m
    where m.server_id=p_server_id
      and m.user_id=auth.uid()
      and m.role in ('owner','admin')
  );
$$;
revoke all on function private.gc_is_server_admin(uuid) from public,anon;
grant execute on function private.gc_is_server_admin(uuid) to authenticated;

drop policy if exists gc_members_update_staff on public.gc_server_members;
create policy gc_members_update_staff on public.gc_server_members
for update to authenticated
using (private.gc_is_server_admin(server_id))
with check (
  private.gc_is_server_admin(server_id)
  and role in ('admin','moderator','member')
);

-- 3) Friend requests can only be created as pending.
drop policy if exists gc_friendships_insert on public.gc_friendships;
create policy gc_friendships_insert on public.gc_friendships
for insert to authenticated
with check (
  requester_id=(select auth.uid())
  and status='pending'
);

-- Request participants are immutable; only the recipient may accept/block.
create or replace function private.gc_guard_friendship_update()
returns trigger
language plpgsql
set search_path=public,pg_temp
as $$
begin
  if new.requester_id is distinct from old.requester_id
     or new.addressee_id is distinct from old.addressee_id then
    raise exception 'Friend request participants cannot be changed';
  end if;
  if old.addressee_id is distinct from auth.uid() then
    raise exception 'Only the recipient can update this friend request';
  end if;
  if new.status not in ('accepted','blocked') then
    raise exception 'Invalid friend request status';
  end if;
  return new;
end;
$$;
revoke all on function private.gc_guard_friendship_update() from public,anon,authenticated;
drop trigger if exists gc_guard_friendship_update on public.gc_friendships;
create trigger gc_guard_friendship_update
before update on public.gc_friendships
for each row execute function private.gc_guard_friendship_update();

-- 4) A user may only add themselves to a DM they created, or add their
-- accepted friend after they have joined that conversation.
alter table public.gc_dm_conversations
  add column if not exists created_by uuid references auth.users(id) on delete cascade;
alter table public.gc_dm_conversations
  alter column created_by set default auth.uid();

drop policy if exists gc_dm_conversations_insert on public.gc_dm_conversations;
create policy gc_dm_conversations_insert on public.gc_dm_conversations
for insert to authenticated
with check (created_by=(select auth.uid()));

drop policy if exists gc_dm_members_insert on public.gc_dm_members;
create policy gc_dm_members_insert on public.gc_dm_members
for insert to authenticated
with check (
  (
    user_id=(select auth.uid())
    and exists(
      select 1 from public.gc_dm_conversations c
      where c.id=conversation_id
        and c.created_by=(select auth.uid())
    )
  )
  or
  (
    exists(
      select 1 from public.gc_dm_members own
      where own.conversation_id=gc_dm_members.conversation_id
        and own.user_id=(select auth.uid())
    )
    and exists(
      select 1 from public.gc_friendships f
      where f.status='accepted'
        and (
          (f.requester_id=(select auth.uid()) and f.addressee_id=gc_dm_members.user_id)
          or
          (f.addressee_id=(select auth.uid()) and f.requester_id=gc_dm_members.user_id)
        )
    )
  )
);

notify pgrst, 'reload schema';
