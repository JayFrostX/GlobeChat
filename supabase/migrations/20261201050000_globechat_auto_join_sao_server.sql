-- Automatically add every newly registered GlobeChat account to the Sword art online server.
-- This runs from the existing auth.users signup trigger after the GlobeChat profile is created.
create or replace function public.gc_handle_new_user()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  base_name text;
  safe_name text;
  chosen_name text;
  sao_server_id uuid;
begin
  base_name := coalesce(
    nullif(trim(new.raw_user_meta_data->>'username'), ''),
    nullif(split_part(coalesce(new.email, ''), '@', 1), ''),
    'member'
  );
  safe_name := lower(regexp_replace(base_name, '[^a-zA-Z0-9_]', '', 'g'));
  if length(safe_name) < 2 then safe_name := 'member'; end if;
  safe_name := left(safe_name, 32);
  chosen_name := safe_name;

  if exists (select 1 from public.gc_profiles where username = chosen_name) then
    chosen_name := left(safe_name, 23) || '_' || substr(replace(new.id::text, '-', ''), 1, 8);
  end if;

  insert into public.gc_profiles(id, username, display_name)
  values (
    new.id,
    chosen_name,
    left(coalesce(nullif(trim(new.raw_user_meta_data->>'display_name'), ''), base_name, 'New member'), 48)
  )
  on conflict (id) do nothing;

  select id into sao_server_id
  from public.gc_servers
  where lower(btrim(name)) = 'sword art online'
  order by created_at asc
  limit 1;

  if sao_server_id is not null
     and not exists (
       select 1 from public.gc_server_bans
       where server_id = sao_server_id and user_id = new.id
     ) then
    insert into public.gc_server_members(server_id, user_id, role)
    values (sao_server_id, new.id, 'member')
    on conflict (server_id, user_id) do nothing;
  end if;

  return new;
end;
$function$;
