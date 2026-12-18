-- Automatically add every new GlobeChat account to the official community.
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
  official_server_id uuid;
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

  -- Resolve the official community by its exact current name.
  select id into official_server_id
  from public.gc_servers
  where lower(btrim(name)) = 'globechat | official server'
  order by created_at asc
  limit 1;

  if official_server_id is null then
    raise exception 'GlobeChat | Official Server is not configured; signup cannot complete.';
  end if;

  -- Preserve explicit server bans; all other new accounts join automatically.
  if not exists (
    select 1 from public.gc_server_bans
    where server_id = official_server_id and user_id = new.id
  ) then
    insert into public.gc_server_members(server_id, user_id, role)
    values (official_server_id, new.id, 'member')
    on conflict (server_id, user_id) do nothing;
  end if;

  return new;
end;
$function$;

-- Backfill existing accounts as well as handling future signups.
insert into public.gc_server_members(server_id, user_id, role)
select s.id, u.id, 'member'
from public.gc_servers s
cross join auth.users u
where lower(btrim(s.name)) = 'globechat | official server'
  and not exists (
    select 1 from public.gc_server_bans b
    where b.server_id = s.id and b.user_id = u.id
  )
on conflict (server_id, user_id) do nothing;
