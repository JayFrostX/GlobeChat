-- GlobeChat completion migration. The same schema was applied to the connected Supabase project.
create schema if not exists private;
revoke all on schema private from public,anon;
grant usage on schema private to authenticated;
create or replace function private.gc_is_server_member(p_server_id uuid) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select auth.uid() is not null and exists(select 1 from public.gc_server_members m where m.server_id=p_server_id and m.user_id=auth.uid());
$$;
create or replace function private.gc_is_server_staff(p_server_id uuid) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select auth.uid() is not null and exists(select 1 from public.gc_server_members m where m.server_id=p_server_id and m.user_id=auth.uid() and m.role in ('owner','admin','moderator'));
$$;
create or replace function private.gc_is_dm_member(p_conversation_id uuid) returns boolean
language sql stable security definer set search_path=public,pg_temp as $$
 select auth.uid() is not null and exists(select 1 from public.gc_dm_members m where m.conversation_id=p_conversation_id and m.user_id=auth.uid());
$$;
revoke all on function private.gc_is_server_member(uuid),private.gc_is_server_staff(uuid),private.gc_is_dm_member(uuid) from public,anon;
grant execute on function private.gc_is_server_member(uuid),private.gc_is_server_staff(uuid),private.gc_is_dm_member(uuid) to authenticated;

alter table public.gc_messages add column if not exists attachment_name text;
alter table public.gc_messages add column if not exists is_pinned boolean not null default false;
alter table public.gc_messages add column if not exists reply_to uuid references public.gc_messages(id) on delete set null;
create table if not exists public.gc_message_reactions(
 id uuid primary key default gen_random_uuid(),message_id uuid not null references public.gc_messages(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,emoji text not null check(char_length(emoji) between 1 and 16),
 created_at timestamptz not null default now(),unique(message_id,user_id,emoji)
);
alter table public.gc_message_reactions enable row level security;
drop policy if exists gc_reactions_read on public.gc_message_reactions;
create policy gc_reactions_read on public.gc_message_reactions for select to authenticated using(exists(select 1 from public.gc_messages m join public.gc_channels c on c.id=m.channel_id where m.id=message_id and private.gc_is_server_member(c.server_id)));
drop policy if exists gc_reactions_insert on public.gc_message_reactions;
create policy gc_reactions_insert on public.gc_message_reactions for insert to authenticated with check(user_id=(select auth.uid()) and exists(select 1 from public.gc_messages m join public.gc_channels c on c.id=m.channel_id where m.id=message_id and private.gc_is_server_member(c.server_id)));
drop policy if exists gc_reactions_delete on public.gc_message_reactions;
create policy gc_reactions_delete on public.gc_message_reactions for delete to authenticated using(user_id=(select auth.uid()));

drop policy if exists gc_servers_read on public.gc_servers;
create policy gc_servers_read on public.gc_servers for select to authenticated using(owner_id=(select auth.uid()) or private.gc_is_server_member(id));
drop policy if exists gc_servers_insert on public.gc_servers;
create policy gc_servers_insert on public.gc_servers for insert to authenticated with check(owner_id=(select auth.uid()));
drop policy if exists gc_servers_update on public.gc_servers;
create policy gc_servers_update on public.gc_servers for update to authenticated using(owner_id=(select auth.uid())) with check(owner_id=(select auth.uid()));
drop policy if exists gc_servers_delete on public.gc_servers;
create policy gc_servers_delete on public.gc_servers for delete to authenticated using(owner_id=(select auth.uid()));

drop policy if exists gc_members_read on public.gc_server_members;
create policy gc_members_read on public.gc_server_members for select to authenticated using(private.gc_is_server_member(server_id));
drop policy if exists gc_members_insert_owner on public.gc_server_members;
create policy gc_members_insert_owner on public.gc_server_members for insert to authenticated with check(user_id=(select auth.uid()) and role='owner' and exists(select 1 from public.gc_servers s where s.id=server_id and s.owner_id=(select auth.uid())));
drop policy if exists gc_members_update_staff on public.gc_server_members;
create policy gc_members_update_staff on public.gc_server_members for update to authenticated using(private.gc_is_server_staff(server_id)) with check(private.gc_is_server_staff(server_id) and role in ('owner','admin','moderator','member'));

drop policy if exists gc_channels_manage on public.gc_channels;
drop policy if exists gc_channels_read on public.gc_channels;
create policy gc_channels_read on public.gc_channels for select to authenticated using(private.gc_is_server_member(server_id));
drop policy if exists gc_channels_insert on public.gc_channels;
create policy gc_channels_insert on public.gc_channels for insert to authenticated with check(private.gc_is_server_staff(server_id));
drop policy if exists gc_channels_update on public.gc_channels;
create policy gc_channels_update on public.gc_channels for update to authenticated using(private.gc_is_server_staff(server_id)) with check(private.gc_is_server_staff(server_id));
drop policy if exists gc_channels_delete on public.gc_channels;
create policy gc_channels_delete on public.gc_channels for delete to authenticated using(private.gc_is_server_staff(server_id));
drop policy if exists gc_messages_read on public.gc_messages;
create policy gc_messages_read on public.gc_messages for select to authenticated using(exists(select 1 from public.gc_channels c where c.id=channel_id and private.gc_is_server_member(c.server_id)));
drop policy if exists gc_messages_insert on public.gc_messages;
create policy gc_messages_insert on public.gc_messages for insert to authenticated with check(user_id=(select auth.uid()) and exists(select 1 from public.gc_channels c where c.id=channel_id and private.gc_is_server_member(c.server_id)));
drop policy if exists gc_messages_update on public.gc_messages;
create policy gc_messages_update on public.gc_messages for update to authenticated using(user_id=(select auth.uid()) or exists(select 1 from public.gc_channels c where c.id=channel_id and private.gc_is_server_staff(c.server_id))) with check(user_id=(select auth.uid()) or exists(select 1 from public.gc_channels c where c.id=channel_id and private.gc_is_server_staff(c.server_id)));
drop policy if exists gc_messages_delete on public.gc_messages;
create policy gc_messages_delete on public.gc_messages for delete to authenticated using(user_id=(select auth.uid()) or exists(select 1 from public.gc_channels c where c.id=channel_id and private.gc_is_server_staff(c.server_id)));

drop policy if exists gc_friendships_update on public.gc_friendships;
create policy gc_friendships_update on public.gc_friendships for update to authenticated using(addressee_id=(select auth.uid())) with check(addressee_id=(select auth.uid()) and status in ('accepted','blocked'));
drop policy if exists gc_dm_conversations_insert on public.gc_dm_conversations;
create policy gc_dm_conversations_insert on public.gc_dm_conversations for insert to authenticated with check((select auth.uid()) is not null);
drop policy if exists gc_dm_members_read on public.gc_dm_members;
create policy gc_dm_members_read on public.gc_dm_members for select to authenticated using(private.gc_is_dm_member(conversation_id));
drop policy if exists gc_dm_members_insert on public.gc_dm_members;
create policy gc_dm_members_insert on public.gc_dm_members for insert to authenticated with check(user_id=(select auth.uid()) or (exists(select 1 from public.gc_dm_members own where own.conversation_id=gc_dm_members.conversation_id and own.user_id=(select auth.uid())) and exists(select 1 from public.gc_friendships f where f.status='accepted' and ((f.requester_id=(select auth.uid()) and f.addressee_id=gc_dm_members.user_id) or (f.addressee_id=(select auth.uid()) and f.requester_id=gc_dm_members.user_id)))));
drop policy if exists gc_dm_conversations_read on public.gc_dm_conversations;
create policy gc_dm_conversations_read on public.gc_dm_conversations for select to authenticated using(private.gc_is_dm_member(id));
drop policy if exists gc_dm_messages_read on public.gc_dm_messages;
create policy gc_dm_messages_read on public.gc_dm_messages for select to authenticated using(private.gc_is_dm_member(conversation_id));
drop policy if exists gc_dm_messages_insert on public.gc_dm_messages;
create policy gc_dm_messages_insert on public.gc_dm_messages for insert to authenticated with check(user_id=(select auth.uid()) and private.gc_is_dm_member(conversation_id));
drop policy if exists gc_dm_messages_delete on public.gc_dm_messages;
create policy gc_dm_messages_delete on public.gc_dm_messages for delete to authenticated using(user_id=(select auth.uid()));

create or replace function public.gc_create_server(p_name text,p_description text default '',p_is_public boolean default true)
returns uuid language plpgsql security invoker set search_path=public,pg_temp as $$
declare sid uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 insert into public.gc_servers(name,description,owner_id,is_public) values(p_name,p_description,auth.uid(),p_is_public) returning id into sid;
 insert into public.gc_server_members(server_id,user_id,role) values(sid,auth.uid(),'owner');
 insert into public.gc_channels(server_id,name,channel_type,position) values(sid,'general','text',0),(sid,'Voice Lounge','voice',1);
 return sid;
end; $$;
create or replace function public.gc_create_channel(p_server_id uuid,p_name text,p_type text default 'text')
returns uuid language plpgsql security invoker set search_path=public,pg_temp as $$
declare cid uuid;
begin
 if not private.gc_is_server_staff(p_server_id) then raise exception 'Insufficient permissions'; end if;
 if p_type not in ('text','voice','announcement') then raise exception 'Invalid channel type'; end if;
 insert into public.gc_channels(server_id,name,channel_type,position) values(p_server_id,lower(regexp_replace(trim(p_name),'[^a-zA-Z0-9-]','-','g')),p_type,coalesce((select max(position)+1 from public.gc_channels where server_id=p_server_id),0)) returning id into cid;
 return cid;
end; $$;
create or replace function public.gc_set_member_role(p_server_id uuid,p_user_id uuid,p_role text)
returns void language plpgsql security invoker set search_path=public,pg_temp as $$
declare actor_role text; target_role text;
begin
 select role into actor_role from public.gc_server_members where server_id=p_server_id and user_id=auth.uid();
 select role into target_role from public.gc_server_members where server_id=p_server_id and user_id=p_user_id;
 if actor_role not in ('owner','admin') then raise exception 'Only server owners and admins can manage roles'; end if;
 if target_role='owner' then raise exception 'The owner role cannot be changed'; end if;
 if p_role not in ('admin','moderator','member') then raise exception 'Invalid role'; end if;
 if actor_role='admin' and p_role='admin' then raise exception 'Admins cannot promote another admin'; end if;
 update public.gc_server_members set role=p_role where server_id=p_server_id and user_id=p_user_id;
end; $$;
create or replace function public.gc_start_dm(p_other_user uuid)
returns uuid language plpgsql security invoker set search_path=public,pg_temp as $$
declare cid uuid;
begin
 if auth.uid() is null or p_other_user=auth.uid() then raise exception 'Invalid user'; end if;
 if not exists(select 1 from public.gc_friendships f where f.status='accepted' and ((f.requester_id=auth.uid() and f.addressee_id=p_other_user) or (f.requester_id=p_other_user and f.addressee_id=auth.uid()))) then raise exception 'You must be friends before starting a direct message'; end if;
 select a.conversation_id into cid from public.gc_dm_members a join public.gc_dm_members b on b.conversation_id=a.conversation_id where a.user_id=auth.uid() and b.user_id=p_other_user limit 1;
 if cid is null then insert into public.gc_dm_conversations default values returning id into cid; insert into public.gc_dm_members(conversation_id,user_id) values(cid,auth.uid()); insert into public.gc_dm_members(conversation_id,user_id) values(cid,p_other_user); end if;
 return cid;
end; $$;
revoke all on function public.gc_create_server(text,text,boolean),public.gc_create_channel(uuid,text,text),public.gc_set_member_role(uuid,uuid,text),public.gc_start_dm(uuid) from public,anon;
grant execute on function public.gc_create_server(text,text,boolean),public.gc_create_channel(uuid,text,text),public.gc_set_member_role(uuid,uuid,text),public.gc_start_dm(uuid) to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('gc-attachments','gc-attachments',true,10485760,array['image/png','image/jpeg','image/gif','image/webp','application/pdf','text/plain'])
on conflict(id) do update set public=true,file_size_limit=10485760,allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists gc_attachments_upload on storage.objects;
create policy gc_attachments_upload on storage.objects for insert to authenticated with check(bucket_id='gc-attachments' and (storage.foldername(name))[1]=(select auth.uid()::text));
drop policy if exists gc_attachments_read on storage.objects;
create policy gc_attachments_read on storage.objects for select to authenticated using(bucket_id='gc-attachments' and storage.allow_any_operation(array['object.get_authenticated_info','object.get_authenticated']));
drop policy if exists gc_attachments_delete on storage.objects;
create policy gc_attachments_delete on storage.objects for delete to authenticated using(bucket_id='gc-attachments' and owner_id=(select auth.uid()::text));
do $$ declare t text; begin foreach t in array array['gc_message_reactions'] loop if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then execute format('alter publication supabase_realtime add table public.%I',t); end if; end loop; end $$;
