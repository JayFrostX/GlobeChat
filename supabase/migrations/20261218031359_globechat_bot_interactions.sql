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
  if v_server_id is null then return new; end if;
  v_payload := jsonb_build_object(
    'id', new.id, 'channel_id', new.channel_id, 'server_id', v_server_id,
    'user_id', new.user_id, 'content', new.content,
    'created_at', new.created_at, 'reply_to', new.reply_to
  );
  insert into public.gc_bot_events(bot_id, server_id, event_type, payload)
  select i.bot_id, v_server_id, 'messageCreate', v_payload
  from public.gc_bot_installations i
  where i.server_id = v_server_id
    and coalesce((i.permissions->>'view_channels')::boolean, true) = true;
  return new;
end;
$$;

create index if not exists gc_bot_commands_server_name_idx
  on public.gc_bot_commands(server_id, name);
create index if not exists gc_bot_installations_server_idx
  on public.gc_bot_installations(server_id, bot_id);
