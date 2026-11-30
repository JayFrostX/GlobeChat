-- GlobeChat account bootstrap, server RPCs, friends, DMs, and realtime setup.
create or replace function public.gc_handle_new_user()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare base_name text; safe_name text;
begin
 base_name:=coalesce(new.raw_user_meta_data->>'username',split_part(new.email,'@',1),'member');
 safe_name:=lower(regexp_replace(base_name,'[^a-zA-Z0-9_]','','g'));
 if length(safe_name)<2 then safe_name:='member'; end if;
 insert into public.gc_profiles(id,username,display_name)
 values(new.id,left(safe_name,24)||'_'||substr(replace(new.id::text,'-',''),1,4),coalesce(nullif(new.raw_user_meta_data->>'display_name',''),base_name))
 on conflict(id) do nothing;
 return new;
end; $$;
revoke all on function public.gc_handle_new_user() from public,anon,authenticated;
drop trigger if exists gc_on_auth_user_created on auth.users;
create trigger gc_on_auth_user_created after insert on auth.users for each row execute procedure public.gc_handle_new_user();

create or replace function public.gc_create_server(p_name text,p_description text default '',p_is_public boolean default true)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare sid uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 insert into public.gc_servers(name,description,owner_id,is_public) values(p_name,p_description,auth.uid(),p_is_public) returning id into sid;
 insert into public.gc_server_members(server_id,user_id,role) values(sid,auth.uid(),'owner');
 insert into public.gc_channels(server_id,name,channel_type,position) values(sid,'general','text',0),(sid,'Voice Lounge','voice',1);
 return sid;
end; $$;
create or replace function public.gc_join_server(p_invite_code text)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare sid uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 select id into sid from public.gc_servers where invite_code=upper(trim(p_invite_code));
 if sid is null then raise exception 'Invalid invite code'; end if;
 insert into public.gc_server_members(server_id,user_id) values(sid,auth.uid()) on conflict do nothing;
 return sid;
end; $$;
create table if not exists public.gc_friendships(
 id uuid primary key default gen_random_uuid(),requester_id uuid not null references auth.users(id) on delete cascade,
 addressee_id uuid not null references auth.users(id) on delete cascade,
 status text not null default 'pending' check(status in ('pending','accepted','blocked')),
 created_at timestamptz not null default now(),unique(requester_id,addressee_id),check(requester_id<>addressee_id)
);
create table if not exists public.gc_dm_conversations(id uuid primary key default gen_random_uuid(),created_at timestamptz not null default now());
create table if not exists public.gc_dm_members(
 conversation_id uuid not null references public.gc_dm_conversations(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,primary key(conversation_id,user_id)
);
create table if not exists public.gc_dm_messages(
 id uuid primary key default gen_random_uuid(),conversation_id uuid not null references public.gc_dm_conversations(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,content text not null check(char_length(content) between 1 and 4000),
 created_at timestamptz not null default now()
);
create index if not exists gc_dm_messages_conversation_created_idx on public.gc_dm_messages(conversation_id,created_at desc);
alter table public.gc_friendships enable row level security;
alter table public.gc_dm_conversations enable row level security;
alter table public.gc_dm_members enable row level security;
alter table public.gc_dm_messages enable row level security;
drop policy if exists gc_friendships_read on public.gc_friendships;
create policy gc_friendships_read on public.gc_friendships for select to authenticated using(requester_id=auth.uid() or addressee_id=auth.uid());
drop policy if exists gc_friendships_insert on public.gc_friendships;
create policy gc_friendships_insert on public.gc_friendships for insert to authenticated with check(requester_id=auth.uid());
drop policy if exists gc_friendships_update on public.gc_friendships;
create policy gc_friendships_update on public.gc_friendships for update to authenticated using(addressee_id=auth.uid() or requester_id=auth.uid()) with check(addressee_id=auth.uid() or requester_id=auth.uid());
drop policy if exists gc_dm_members_read on public.gc_dm_members;
create policy gc_dm_members_read on public.gc_dm_members for select to authenticated using(user_id=auth.uid());
drop policy if exists gc_dm_conversations_read on public.gc_dm_conversations;
create policy gc_dm_conversations_read on public.gc_dm_conversations for select to authenticated using(exists(select 1 from public.gc_dm_members m where m.conversation_id=id and m.user_id=auth.uid()));
drop policy if exists gc_dm_messages_read on public.gc_dm_messages;
create policy gc_dm_messages_read on public.gc_dm_messages for select to authenticated using(exists(select 1 from public.gc_dm_members m where m.conversation_id=conversation_id and m.user_id=auth.uid()));
drop policy if exists gc_dm_messages_insert on public.gc_dm_messages;
create policy gc_dm_messages_insert on public.gc_dm_messages for insert to authenticated with check(user_id=auth.uid() and exists(select 1 from public.gc_dm_members m where m.conversation_id=conversation_id and m.user_id=auth.uid()));
create or replace function public.gc_start_dm(p_other_user uuid)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare cid uuid;
begin
 if auth.uid() is null or p_other_user=auth.uid() then raise exception 'Invalid user'; end if;
 if not exists(select 1 from public.gc_friendships f where f.status='accepted' and ((f.requester_id=auth.uid() and f.addressee_id=p_other_user) or (f.requester_id=p_other_user and f.addressee_id=auth.uid()))) then raise exception 'You must be friends before starting a direct message'; end if;
 select a.conversation_id into cid from public.gc_dm_members a join public.gc_dm_members b on b.conversation_id=a.conversation_id where a.user_id=auth.uid() and b.user_id=p_other_user limit 1;
 if cid is null then insert into public.gc_dm_conversations default values returning id into cid; insert into public.gc_dm_members(conversation_id,user_id) values(cid,auth.uid()),(cid,p_other_user); end if;
 return cid;
end; $$;
revoke all on function public.gc_create_server(text,text,boolean) from public,anon;
revoke all on function public.gc_join_server(text) from public,anon;
revoke all on function public.gc_start_dm(uuid) from public,anon;
grant execute on function public.gc_create_server(text,text,boolean) to authenticated;
grant execute on function public.gc_join_server(text) to authenticated;
grant execute on function public.gc_start_dm(uuid) to authenticated;
do $$ declare t text; begin foreach t in array array['gc_messages','gc_dm_messages'] loop if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then execute format('alter publication supabase_realtime add table public.%I',t); end if; end loop; end $$;
