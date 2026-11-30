-- Publish friendship changes so requests and acceptances update both clients live.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname='supabase_realtime'
      and schemaname='public'
      and tablename='gc_friendships'
  ) then
    alter publication supabase_realtime add table public.gc_friendships;
  end if;
end $$;
notify pgrst, 'reload schema';
