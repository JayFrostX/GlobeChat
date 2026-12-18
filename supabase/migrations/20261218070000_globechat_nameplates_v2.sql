alter table public.gc_profiles drop constraint if exists gc_profiles_profile_nameplate_check;
alter table public.gc_profiles add constraint gc_profiles_profile_nameplate_check check (profile_nameplate = any (array['classic','gradient','glass','neon','gold','inferno','ocean','emerald','celestial','sakura','obsidian','arcade']::text[]));
