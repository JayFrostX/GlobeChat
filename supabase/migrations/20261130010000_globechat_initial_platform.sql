-- GlobeChat initial schema. Safe to re-run; all objects use the gc_ prefix.
create extension if not exists pgcrypto;
create table if not exists public.gc_profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 username text not null unique check(char_length(username) between 2 and 32),
 display_name text not null default 'New member',
 avatar_url text, about text not null default '',
 status text not null default 'online' check(status in ('online','idle','dnd','invisible')),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.gc_servers (
 id uuid primary key default gen_random_uuid(), name text not null check(char_length(name) between 2 and 80),
 description text not null default '', icon_url text, owner_id uuid not null references auth.users(id) on delete cascade,
 is_public boolean not null default true, invite_code text not null unique default upper(substr(encode(gen_random_bytes(8),'hex'),1,10)),
 created_at timestamptz not null default now()
);
create table if not exists public.gc_server_members (
 server_id uuid not null references public.gc_servers(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 role text not null default 'member' check(role in ('owner','admin','moderator','member')),
 joined_at timestamptz not null default now(), primary key(server_id,user_id)
);
create table if not exists public.gc_channels (
 id uuid primary key default gen_random_uuid(), server_id uuid not null references public.gc_servers(id) on delete cascade,
 name text not null check(char_length(name) between 1 and 80),
 channel_type text not null default 'text' check(channel_type in ('text','voice','announcement')),
 topic text not null default '', position integer not null default 0, created_at timestamptz not null default now()
);
create table if not exists public.gc_messages (
 id uuid primary key default gen_random_uuid(), channel_id uuid not null references public.gc_channels(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade, content text not null check(char_length(content) between 1 and 4000),
 attachment_url text, edited_at timestamptz, created_at timestamptz not null default now()
);
create index if not exists gc_messages_channel_created_idx on public.gc_messages(channel_id,created_at desc);
alter table public.gc_profiles enable row level security;
alter table public.gc_servers enable row level security;
alter table public.gc_server_members enable row level security;
alter table public.gc_channels enable row level security;
alter table public.gc_messages enable row level security;
drop policy if exists gc_profiles_read on public.gc_profiles;
create policy gc_profiles_read on public.gc_profiles for select to authenticated using(true);
drop policy if exists gc_profiles_update on public.gc_profiles;
create policy gc_profiles_update on public.gc_profiles for update to authenticated using(id=auth.uid()) with check(id=auth.uid());
drop policy if exists gc_servers_read on public.gc_servers;
create policy gc_servers_read on public.gc_servers for select to authenticated using(is_public or owner_id=auth.uid() or exists(select 1 from public.gc_server_members m where m.server_id=id and m.user_id=auth.uid()));
drop policy if exists gc_members_read on public.gc_server_members;
create policy gc_members_read on public.gc_server_members for select to authenticated using(user_id=auth.uid());
drop policy if exists gc_members_delete on public.gc_server_members;
create policy gc_members_delete on public.gc_server_members for delete to authenticated using(user_id=auth.uid() or exists(select 1 from public.gc_servers s where s.id=server_id and s.owner_id=auth.uid()));
drop policy if exists gc_channels_read on public.gc_channels;
create policy gc_channels_read on public.gc_channels for select to authenticated using(exists(select 1 from public.gc_server_members m where m.server_id=server_id and m.user_id=auth.uid()));
drop policy if exists gc_messages_read on public.gc_messages;
create policy gc_messages_read on public.gc_messages for select to authenticated using(exists(select 1 from public.gc_channels c join public.gc_server_members m on m.server_id=c.server_id where c.id=channel_id and m.user_id=auth.uid()));
drop policy if exists gc_messages_insert on public.gc_messages;
create policy gc_messages_insert on public.gc_messages for insert to authenticated with check(user_id=auth.uid() and exists(select 1 from public.gc_channels c join public.gc_server_members m on m.server_id=c.server_id where c.id=channel_id and m.user_id=auth.uid()));
drop policy if exists gc_messages_delete on public.gc_messages;
create policy gc_messages_delete on public.gc_messages for delete to authenticated using(user_id=auth.uid());
