-- Discord-style server channel categories and category assignment.
create table if not exists public.gc_channel_categories (
 id uuid primary key default gen_random_uuid(),
 server_id uuid not null references public.gc_servers(id) on delete cascade,
 name text not null check(char_length(name) between 1 and 50),
 position integer not null default 0,
 created_at timestamptz not null default now()
);
alter table public.gc_channels add column if not exists category_id uuid references public.gc_channel_categories(id) on delete set null;
create index if not exists gc_channel_categories_server_position_idx on public.gc_channel_categories(server_id,position);
create index if not exists gc_channels_category_position_idx on public.gc_channels(category_id,position);
alter table public.gc_channel_categories enable row level security;
drop policy if exists gc_channel_categories_read on public.gc_channel_categories;
create policy gc_channel_categories_read on public.gc_channel_categories for select to authenticated using(private.gc_is_server_member(server_id));
drop policy if exists gc_channel_categories_insert on public.gc_channel_categories;
create policy gc_channel_categories_insert on public.gc_channel_categories for insert to authenticated with check(private.gc_has_server_permission(server_id,'manage_channels'));
drop policy if exists gc_channel_categories_update on public.gc_channel_categories;
create policy gc_channel_categories_update on public.gc_channel_categories for update to authenticated using(private.gc_has_server_permission(server_id,'manage_channels')) with check(private.gc_has_server_permission(server_id,'manage_channels'));
drop policy if exists gc_channel_categories_delete on public.gc_channel_categories;
create policy gc_channel_categories_delete on public.gc_channel_categories for delete to authenticated using(private.gc_has_server_permission(server_id,'manage_channels'));
grant select,insert,update,delete on public.gc_channel_categories to authenticated;
