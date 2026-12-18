alter table public.gc_profiles add column if not exists is_bot boolean not null default false;

create or replace function public.gc_system_bot_welcome_member()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  v_bot_user_id uuid;
  v_channel_id uuid;
  v_server_name text;
  v_username text;
  v_template text;
  v_content text;
  v_enabled boolean;
begin
  select bot_user_id into v_bot_user_id from public.gc_system_bot_identity where singleton = true;
  if v_bot_user_id is null or new.user_id = v_bot_user_id then return new; end if;
  select coalesce(s.welcome_channel_id, gs.system_channel_id), s.welcome_enabled,
         coalesce(s.welcome_message, 'Welcome {user} to {server}!'), gs.name
    into v_channel_id, v_enabled, v_template, v_server_name
  from public.gc_servers gs left join public.gc_server_bot_settings s on s.server_id = gs.id
  where gs.id = new.server_id;
  if not coalesce(v_enabled, true) or v_channel_id is null then return new; end if;
  select coalesce(display_name, username) into v_username from public.gc_profiles where id = new.user_id;
  v_content := replace(replace(v_template, '{user}', coalesce(v_username, 'new member')), '{server}', coalesce(v_server_name, 'the server'));
  insert into public.gc_messages(channel_id, user_id, content) values (v_channel_id, v_bot_user_id, v_content);
  return new;
end;
$$;
revoke all on function public.gc_system_bot_welcome_member() from public, anon, authenticated;

create or replace function public.gc_system_bot_join_new_server()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare v_bot_user_id uuid;
begin
  select bot_user_id into v_bot_user_id from public.gc_system_bot_identity where singleton = true;
  if v_bot_user_id is not null then
    insert into public.gc_server_members(server_id,user_id,role)
    values (new.id,v_bot_user_id,'member')
    on conflict (server_id,user_id) do nothing;
  end if;
  return new;
end;
$$;
revoke all on function public.gc_system_bot_join_new_server() from public, anon, authenticated;
drop trigger if exists gc_system_bot_join_new_server on public.gc_servers;
create trigger gc_system_bot_join_new_server after insert on public.gc_servers
for each row execute function public.gc_system_bot_join_new_server();
