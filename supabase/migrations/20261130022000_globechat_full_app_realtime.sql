-- Enable Supabase Realtime for all GlobeChat shared application tables.
-- RLS remains responsible for which rows each signed-in member can receive.
do $$
declare t text;
begin
  foreach t in array array[
    'gc_profiles',
    'gc_servers',
    'gc_server_members',
    'gc_channels',
    'gc_dm_conversations',
    'gc_dm_members'
  ] loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname='supabase_realtime'
        and schemaname='public'
        and tablename=t
    ) then
      execute format('alter publication supabase_realtime add table public.%I',t);
    end if;
  end loop;
end $$;
