-- Expand GlobeChat's free profile decoration and effect catalog.
-- Keep existing cosmetic values valid for all existing profiles.
alter table public.gc_profiles
  drop constraint if exists gc_profiles_profile_decoration_check;

alter table public.gc_profiles
  add constraint gc_profiles_profile_decoration_check
  check (profile_decoration = any (array[
    'none','halo','crown','orbit','flame','petals','sparkle',
    'bitrush','signal','prism','frost','void','circuit','solar','monarch'
  ]::text[]));

alter table public.gc_profiles
  drop constraint if exists gc_profiles_profile_effect_check;

alter table public.gc_profiles
  add constraint gc_profiles_profile_effect_check
  check (profile_effect = any (array[
    'none','shimmer','aurora','starlight','embers','pulse',
    'scanline','hologram','glitch','electric','comet','petals','matrix','flare'
  ]::text[]));
