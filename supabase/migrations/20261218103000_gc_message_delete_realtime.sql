-- Include channel_id in DELETE change payloads so filtered channel subscriptions receive deletions.
alter table public.gc_messages replica identity full;
