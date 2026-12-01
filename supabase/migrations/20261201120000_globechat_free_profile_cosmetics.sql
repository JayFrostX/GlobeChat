-- Free Nitro-inspired profile customization for every GlobeChat member.
alter table public.gc_profiles
  add column if not exists profile_theme text not null default 'midnight',
  add column if not exists profile_decoration text not null default 'none',
  add column if not exists profile_effect text not null default 'none',
  add column if not exists profile_nameplate text not null default 'classic';

alter table public.gc_profiles
  drop constraint if exists gc_profiles_profile_theme_check,
  drop constraint if exists gc_profiles_profile_decoration_check,
  drop constraint if exists gc_profiles_profile_effect_check,
  drop constraint if exists gc_profiles_profile_nameplate_check;

alter table public.gc_profiles
  add constraint gc_profiles_profile_theme_check
    check (profile_theme in ('midnight','ocean','sunset','forest','rose','neon','aurora')),
  add constraint gc_profiles_profile_decoration_check
    check (profile_decoration in ('none','halo','crown','orbit','flame','petals','sparkle')),
  add constraint gc_profiles_profile_effect_check
    check (profile_effect in ('none','shimmer','aurora','starlight','embers','pulse')),
  add constraint gc_profiles_profile_nameplate_check
    check (profile_nameplate in ('classic','gradient','glass','neon','gold'));
