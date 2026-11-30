-- Create each GlobeChat profile automatically when a Supabase Auth user registers.
-- This keeps ordinary email/password signup independent of startup-time repair logic.
create or replace function public.gc_handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  base_name text;
  safe_name text;
  chosen_name text;
begin
  base_name := coalesce(
    nullif(new.raw_user_meta_data->>'username', ''),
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
    left(coalesce(nullif(new.raw_user_meta_data->>'display_name', ''), base_name, 'New member'), 48)
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created_gc_profile on auth.users;
create trigger on_auth_user_created_gc_profile
after insert on auth.users
for each row execute function public.gc_handle_new_user();

revoke all on function public.gc_handle_new_user() from public, anon, authenticated;
drop function if exists public.gc_ensure_profile();
