-- Full Discord-style friend request and block management for GlobeChat.
create table if not exists public.gc_user_blocks (
 id uuid primary key default gen_random_uuid(),
 blocker_id uuid not null references auth.users(id) on delete cascade,
 blocked_id uuid not null references auth.users(id) on delete cascade,
 created_at timestamptz not null default now(),
 constraint gc_user_blocks_not_self check (blocker_id <> blocked_id),
 constraint gc_user_blocks_unique_pair unique (blocker_id,blocked_id),
 constraint gc_user_blocks_blocked_profile_fkey foreign key (blocked_id) references public.gc_profiles(id) on delete cascade
);
create index if not exists gc_user_blocks_blocked_idx on public.gc_user_blocks(blocked_id);
-- Preserve legacy blocked relationships as directional block records.
insert into public.gc_user_blocks(blocker_id,blocked_id)
select addressee_id,requester_id from public.gc_friendships where status='blocked'
on conflict(blocker_id,blocked_id) do nothing;
delete from public.gc_friendships where status='blocked';
alter table public.gc_user_blocks enable row level security;
drop policy if exists gc_user_blocks_read_own on public.gc_user_blocks;
create policy gc_user_blocks_read_own on public.gc_user_blocks for select to authenticated using ((select auth.uid())=blocker_id);
revoke all on public.gc_user_blocks from anon,authenticated;
grant select on public.gc_user_blocks to authenticated;

create or replace function public.gc_send_friend_request(p_target uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_me uuid := auth.uid(); v_id uuid; v_status text; v_requester uuid;
begin
 if v_me is null then raise exception 'You must be signed in'; end if;
 if p_target is null or p_target=v_me then raise exception 'You cannot add yourself'; end if;
 if not exists(select 1 from public.gc_profiles where id=p_target) then raise exception 'GlobeChat user not found'; end if;
 if exists(select 1 from public.gc_user_blocks b where (b.blocker_id=v_me and b.blocked_id=p_target) or (b.blocker_id=p_target and b.blocked_id=v_me)) then raise exception 'This friend request cannot be sent because one of these users has blocked the other'; end if;
 select id,status,requester_id into v_id,v_status,v_requester from public.gc_friendships where (requester_id=v_me and addressee_id=p_target) or (requester_id=p_target and addressee_id=v_me) limit 1;
 if v_id is not null then
  if v_status='accepted' then raise exception 'You are already friends'; end if;
  if v_status='blocked' then raise exception 'This user is blocked'; end if;
  if v_requester=v_me then raise exception 'A friend request is already pending'; end if;
  raise exception 'This person already sent you a request — accept it from Pending';
 end if;
 insert into public.gc_friendships(requester_id,addressee_id,status) values(v_me,p_target,'pending') returning id into v_id;
 return v_id;
end $$;

create or replace function public.gc_respond_friend_request(p_request_id uuid,p_action text)
returns boolean language plpgsql security definer set search_path=''
as $$
declare v_row public.gc_friendships%rowtype;
begin
 if auth.uid() is null then raise exception 'You must be signed in'; end if;
 if p_action not in ('accept','ignore') then raise exception 'Invalid friend request action'; end if;
 select * into v_row from public.gc_friendships where id=p_request_id and addressee_id=auth.uid() and status='pending' for update;
 if not found then raise exception 'That incoming friend request no longer exists'; end if;
 if p_action='accept' then update public.gc_friendships set status='accepted' where id=p_request_id;
 else delete from public.gc_friendships where id=p_request_id; end if;
 return true;
end $$;

create or replace function public.gc_cancel_friend_request(p_request_id uuid)
returns boolean language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null then raise exception 'You must be signed in'; end if;
 delete from public.gc_friendships where id=p_request_id and requester_id=auth.uid() and status='pending';
 if not found then raise exception 'That outgoing friend request no longer exists'; end if;
 return true;
end $$;

create or replace function public.gc_remove_friend(p_other_user uuid)
returns boolean language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null or p_other_user is null or p_other_user=auth.uid() then raise exception 'Invalid friend'; end if;
 delete from public.gc_friendships where status='accepted' and ((requester_id=auth.uid() and addressee_id=p_other_user) or (requester_id=p_other_user and addressee_id=auth.uid()));
 if not found then raise exception 'Friendship no longer exists'; end if;
 return true;
end $$;

create or replace function public.gc_block_user(p_other_user uuid)
returns boolean language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null or p_other_user is null or p_other_user=auth.uid() then raise exception 'Invalid user'; end if;
 if not exists(select 1 from public.gc_profiles where id=p_other_user) then raise exception 'GlobeChat user not found'; end if;
 insert into public.gc_user_blocks(blocker_id,blocked_id) values(auth.uid(),p_other_user) on conflict(blocker_id,blocked_id) do nothing;
 delete from public.gc_friendships where (requester_id=auth.uid() and addressee_id=p_other_user) or (requester_id=p_other_user and addressee_id=auth.uid());
 return true;
end $$;

create or replace function public.gc_unblock_user(p_other_user uuid)
returns boolean language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null or p_other_user is null then raise exception 'Invalid user'; end if;
 delete from public.gc_user_blocks where blocker_id=auth.uid() and blocked_id=p_other_user;
 return true;
end $$;

create or replace function public.gc_notify_friend_accept()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_name text;
begin
 if old.status='pending' and new.status='accepted' then
  select coalesce(display_name,username,'Someone') into v_name from public.gc_profiles where id=new.addressee_id;
  insert into public.gc_notifications(recipient_id,actor_id,kind,title,body)
  values(new.requester_id,new.addressee_id,'friend',coalesce(v_name,'Someone')||' accepted your friend request','You are now friends on GlobeChat.');
 end if;
 return new;
end $$;
drop trigger if exists gc_notify_friend_accept_update on public.gc_friendships;
create trigger gc_notify_friend_accept_update after update of status on public.gc_friendships for each row execute function public.gc_notify_friend_accept();

revoke all on function public.gc_send_friend_request(uuid) from public,anon;
revoke all on function public.gc_respond_friend_request(uuid,text) from public,anon;
revoke all on function public.gc_cancel_friend_request(uuid) from public,anon;
revoke all on function public.gc_remove_friend(uuid) from public,anon;
revoke all on function public.gc_block_user(uuid) from public,anon;
revoke all on function public.gc_unblock_user(uuid) from public,anon;
grant execute on function public.gc_send_friend_request(uuid) to authenticated;
grant execute on function public.gc_respond_friend_request(uuid,text) to authenticated;
grant execute on function public.gc_cancel_friend_request(uuid) to authenticated;
grant execute on function public.gc_remove_friend(uuid) to authenticated;
grant execute on function public.gc_block_user(uuid) to authenticated;
grant execute on function public.gc_unblock_user(uuid) to authenticated;

do $$ begin
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='gc_user_blocks') then
  alter publication supabase_realtime add table public.gc_user_blocks;
 end if;
end $$;

-- A block also cuts off access to an existing one-to-one DM and prevents new DMs.
create or replace function private.gc_is_dm_member(p_conversation_id uuid)
returns boolean language sql stable security definer set search_path=''
as $$
 select auth.uid() is not null
 and exists(
  select 1 from public.gc_dm_members own
  where own.conversation_id=p_conversation_id and own.user_id=auth.uid()
 )
 and not exists(
  select 1
  from public.gc_dm_members own
  join public.gc_dm_members other on other.conversation_id=own.conversation_id and other.user_id<>own.user_id
  join public.gc_user_blocks b on
   (b.blocker_id=own.user_id and b.blocked_id=other.user_id)
   or (b.blocker_id=other.user_id and b.blocked_id=own.user_id)
  where own.conversation_id=p_conversation_id and own.user_id=auth.uid()
 );
$$;

create or replace function private.gc_start_dm(p_other_user uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare uid uuid:=auth.uid(); cid uuid;
begin
 if uid is null or p_other_user is null or p_other_user=uid then raise exception 'Invalid user'; end if;
 if exists(select 1 from public.gc_user_blocks b where (b.blocker_id=uid and b.blocked_id=p_other_user) or (b.blocker_id=p_other_user and b.blocked_id=uid)) then
  raise exception 'You cannot message this user because one of you has blocked the other';
 end if;
 if not exists(select 1 from public.gc_friendships f where f.status='accepted' and ((f.requester_id=uid and f.addressee_id=p_other_user) or (f.addressee_id=uid and f.requester_id=p_other_user))) then
  raise exception 'You must be friends before starting a direct message';
 end if;
 select a.conversation_id into cid from public.gc_dm_members a join public.gc_dm_members b on b.conversation_id=a.conversation_id where a.user_id=uid and b.user_id=p_other_user limit 1;
 if cid is null then
  insert into public.gc_dm_conversations(created_by) values(uid) returning id into cid;
  insert into public.gc_dm_members(conversation_id,user_id) values(cid,uid),(cid,p_other_user);
 end if;
 return cid;
end;
$$;
