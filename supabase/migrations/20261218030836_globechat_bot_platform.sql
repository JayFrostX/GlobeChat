create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists public.gc_bots (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  bot_user_id uuid not null unique references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 2 and 64),
  username text not null unique check (char_length(username) between 3 and 32),
  description text not null default '' check (char_length(description) <= 400),
  avatar_url text,
  token_hash text not null unique,
  token_prefix text not null,
  enabled boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_used_at timestamptz
);

create table if not exists public.gc_bot_installations (
  id uuid primary key default gen_random_uuid(),
  bot_id uuid not null references public.gc_bots(id) on delete cascade,
  server_id uuid not null references public.gc_servers(id) on delete cascade,
  installed_by uuid not null references auth.users(id) on delete cascade,
  permissions jsonb not null default '{"view_channels":true,"send_messages":true,"manage_messages":false,"manage_channels":false}'::jsonb,
  created_at timestamptz not null default now(),
  unique(bot_id, server_id)
);

create table if not exists public.gc_bot_commands (
  id uuid primary key default gen_random_uuid(),
  bot_id uuid not null references public.gc_bots(id) on delete cascade,
  server_id uuid references public.gc_servers(id) on delete cascade,
  name text not null check (name ~ '^[a-z0-9_-]{1,32}$'),
  description text not null check (char_length(description) between 1 and 100),
  options jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists gc_bot_commands_unique_scope
  on public.gc_bot_commands (bot_id, coalesce(server_id, '00000000-0000-0000-0000-000000000000'::uuid), name);

create table if not exists public.gc_bot_events (
  id bigint generated always as identity primary key,
  bot_id uuid not null references public.gc_bots(id) on delete cascade,
  server_id uuid not null references public.gc_servers(id) on delete cascade,
  event_type text not null,
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  delivered_at timestamptz
);
create index if not exists gc_bot_events_pending_idx
  on public.gc_bot_events(bot_id, created_at) where delivered_at is null;

alter table public.gc_bots enable row level security;
alter table public.gc_bot_installations enable row level security;
alter table public.gc_bot_commands enable row level security;
alter table public.gc_bot_events enable row level security;

revoke all on public.gc_bots, public.gc_bot_installations, public.gc_bot_commands, public.gc_bot_events from anon, authenticated;
grant all on public.gc_bots, public.gc_bot_installations, public.gc_bot_commands, public.gc_bot_events to service_role;

create or replace function private.gc_enqueue_bot_message_event()
returns trigger
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_server_id uuid;
  v_payload jsonb;
begin
  select c.server_id into v_server_id
  from public.gc_channels c
  where c.id = new.channel_id;

  if v_server_id is null then
    return new;
  end if;

  v_payload := jsonb_build_object(
    'id', new.id,
    'channel_id', new.channel_id,
    'server_id', v_server_id,
    'user_id', new.user_id,
    'content', new.content,
    'created_at', new.created_at,
    'reply_to', new.reply_to
  );

  insert into public.gc_bot_events(bot_id, server_id, event_type, payload)
  select i.bot_id, v_server_id, 'messageCreate', v_payload
  from public.gc_bot_installations i
  where i.server_id = v_server_id
    and coalesce((i.permissions->>'view_channels')::boolean, true) = true;

  return new;
end;
$$;

revoke all on function private.gc_enqueue_bot_message_event() from public, anon, authenticated;

drop trigger if exists gc_messages_enqueue_bot_event on public.gc_messages;
create trigger gc_messages_enqueue_bot_event
after insert on public.gc_messages
for each row execute function private.gc_enqueue_bot_message_event();
