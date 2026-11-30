-- Add explicit profile relationships so PostgREST can embed requester/addressee profiles.
-- Keep the auth.users foreign keys as well; these profile keys support the UI joins.
alter table public.gc_friendships
  add constraint gc_friendships_requester_profile_fkey
    foreign key (requester_id) references public.gc_profiles(id) on delete cascade,
  add constraint gc_friendships_addressee_profile_fkey
    foreign key (addressee_id) references public.gc_profiles(id) on delete cascade;

notify pgrst, 'reload schema';
