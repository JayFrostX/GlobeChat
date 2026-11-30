-- Custom Discord-style server roles and branded server assets.
create table if not exists public.gc_server_roles(
 id uuid primary key default gen_random_uuid(),
 server_id uuid not null references public.gc_servers(id) on delete cascade,
 name text not null check(char_length(name) between 2 and 32),
 color text not null default '#99aab5' check(color ~ '^#[0-9A-Fa-f]{6}$'),
 position integer not null default 0,
 permissions jsonb not null default '{"manage_channels":false,"manage_messages":false,"kick_members":false,"ban_members":false,"manage_nicknames":false,"mention_everyone":false}'::jsonb,
 hoist boolean not null default false,
 mentionable boolean not null default false,
 created_at timestamptz not null default now(),
 unique(server_id,name), unique(id,server_id)
);
alter table public.gc_server_members add column if not exists role_id uuid references public.gc_server_roles(id) on delete set null;
alter table public.gc_servers add column if not exists banner_url text;
alter table public.gc_server_roles enable row level security;
drop policy if exists gc_server_roles_read on public.gc_server_roles;
create policy gc_server_roles_read on public.gc_server_roles for select to authenticated using(private.gc_is_server_member(server_id));
drop policy if exists gc_server_roles_insert on public.gc_server_roles;
create policy gc_server_roles_insert on public.gc_server_roles for insert to authenticated with check(exists(select 1 from public.gc_server_members m where m.server_id=gc_server_roles.server_id and m.user_id=(select auth.uid()) and m.role in ('owner','admin')));
drop policy if exists gc_server_roles_update on public.gc_server_roles;
create policy gc_server_roles_update on public.gc_server_roles for update to authenticated using(exists(select 1 from public.gc_server_members m where m.server_id=gc_server_roles.server_id and m.user_id=(select auth.uid()) and m.role in ('owner','admin'))) with check(exists(select 1 from public.gc_server_members m where m.server_id=gc_server_roles.server_id and m.user_id=(select auth.uid()) and m.role in ('owner','admin')));
drop policy if exists gc_server_roles_delete on public.gc_server_roles;
create policy gc_server_roles_delete on public.gc_server_roles for delete to authenticated using(exists(select 1 from public.gc_server_members m where m.server_id=gc_server_roles.server_id and m.user_id=(select auth.uid()) and m.role in ('owner','admin')));
create or replace function public.gc_server_assign_role(p_server_id uuid,p_user_id uuid,p_role_id uuid)
returns void language plpgsql security invoker set search_path=public,pg_temp as $$
declare actor_role text; target_role text;
begin
 select role into actor_role from public.gc_server_members where server_id=p_server_id and user_id=auth.uid();
 select role into target_role from public.gc_server_members where server_id=p_server_id and user_id=p_user_id;
 if actor_role not in ('owner','admin') then raise exception 'Only owners and admins can assign roles'; end if;
 if target_role is null or target_role='owner' or (actor_role='admin' and target_role='admin') then raise exception 'You cannot change this member'; end if;
 if p_role_id is not null and not exists(select 1 from public.gc_server_roles where id=p_role_id and server_id=p_server_id) then raise exception 'Role does not belong to this server'; end if;
 update public.gc_server_members set role_id=p_role_id,role='member' where server_id=p_server_id and user_id=p_user_id;
end; $$;
revoke all on function public.gc_server_assign_role(uuid,uuid,uuid) from public,anon;
grant execute on function public.gc_server_assign_role(uuid,uuid,uuid) to authenticated;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('gc-server-assets','gc-server-assets',true,8388608,array['image/png','image/jpeg','image/webp','image/gif'])
on conflict(id) do update set public=true,file_size_limit=8388608,allowed_mime_types=array['image/png','image/jpeg','image/webp','image/gif'];
drop policy if exists gc_server_assets_read on storage.objects;
create policy gc_server_assets_read on storage.objects for select to public using(bucket_id='gc-server-assets');
drop policy if exists gc_server_assets_insert_staff on storage.objects;
create policy gc_server_assets_insert_staff on storage.objects for insert to authenticated with check(bucket_id='gc-server-assets' and exists(select 1 from public.gc_server_members m where m.server_id=((storage.foldername(name))[1])::uuid and m.user_id=(select auth.uid()) and m.role in ('owner','admin')));
drop policy if exists gc_server_assets_update_staff on storage.objects;
create policy gc_server_assets_update_staff on storage.objects for update to authenticated using(bucket_id='gc-server-assets' and exists(select 1 from public.gc_server_members m where m.server_id=((storage.foldername(name))[1])::uuid and m.user_id=(select auth.uid()) and m.role in ('owner','admin'))) with check(bucket_id='gc-server-assets' and exists(select 1 from public.gc_server_members m where m.server_id=((storage.foldername(name))[1])::uuid and m.user_id=(select auth.uid()) and m.role in ('owner','admin')));
drop policy if exists gc_server_assets_delete_staff on storage.objects;
create policy gc_server_assets_delete_staff on storage.objects for delete to authenticated using(bucket_id='gc-server-assets' and exists(select 1 from public.gc_server_members m where m.server_id=((storage.foldername(name))[1])::uuid and m.user_id=(select auth.uid()) and m.role in ('owner','admin')));
create or replace function private.gc_has_server_permission(p_server_id uuid,p_permission text)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.gc_server_members m where m.server_id=p_server_id and m.user_id=(select auth.uid()) and
 (m.role in ('owner','admin') or coalesce((select (r.permissions->>p_permission)::boolean from public.gc_server_roles r where r.id=m.role_id and r.server_id=m.server_id),false)));
$$;
revoke all on function private.gc_has_server_permission(uuid,text) from public,anon;
grant execute on function private.gc_has_server_permission(uuid,text) to authenticated;
drop policy if exists gc_channels_insert on public.gc_channels;
create policy gc_channels_insert on public.gc_channels for insert to authenticated with check(private.gc_has_server_permission(server_id,'manage_channels'));
drop policy if exists gc_channels_update on public.gc_channels;
create policy gc_channels_update on public.gc_channels for update to authenticated using(private.gc_has_server_permission(server_id,'manage_channels')) with check(private.gc_has_server_permission(server_id,'manage_channels'));
drop policy if exists gc_channels_delete on public.gc_channels;
create policy gc_channels_delete on public.gc_channels for delete to authenticated using(private.gc_has_server_permission(server_id,'manage_channels'));
drop policy if exists gc_messages_update on public.gc_messages;
create policy gc_messages_update on public.gc_messages for update to authenticated using(user_id=(select auth.uid()) or exists(select 1 from public.gc_channels c where c.id=channel_id and private.gc_has_server_permission(c.server_id,'manage_messages'))) with check(user_id=(select auth.uid()) or exists(select 1 from public.gc_channels c where c.id=channel_id and private.gc_has_server_permission(c.server_id,'manage_messages')));
drop policy if exists gc_messages_delete on public.gc_messages;
create policy gc_messages_delete on public.gc_messages for delete to authenticated using(user_id=(select auth.uid()) or exists(select 1 from public.gc_channels c where c.id=channel_id and private.gc_has_server_permission(c.server_id,'manage_messages')));
drop policy if exists gc_server_bans_admin_insert on public.gc_server_bans;
create policy gc_server_bans_admin_insert on public.gc_server_bans for insert to authenticated with check(banned_by=(select auth.uid()) and private.gc_has_server_permission(server_id,'ban_members'));
drop policy if exists gc_members_delete on public.gc_server_members;
create policy gc_members_delete on public.gc_server_members for delete to authenticated using(user_id=(select auth.uid()) or (private.gc_has_server_permission(server_id,'kick_members') and role<>'owner'));
create or replace function public.gc_server_remove_member(p_server_id uuid,p_user_id uuid,p_reason text default '')
returns void language plpgsql security invoker set search_path=public,pg_temp as $$
declare target_role text;
begin
 if not private.gc_has_server_permission(p_server_id,'kick_members') then raise exception 'Missing kick-members permission'; end if;
 select role into target_role from public.gc_server_members where server_id=p_server_id and user_id=p_user_id;
 if target_role is null then raise exception 'Member not found'; end if;
 if target_role='owner' then raise exception 'The owner cannot be removed'; end if;
 delete from public.gc_server_members where server_id=p_server_id and user_id=p_user_id;
end; $$;
revoke all on function public.gc_server_remove_member(uuid,uuid,text) from public,anon;
grant execute on function public.gc_server_remove_member(uuid,uuid,text) to authenticated;
create or replace function public.gc_server_ban_member(p_server_id uuid,p_user_id uuid,p_reason text default '')
returns void language plpgsql security invoker set search_path=public,pg_temp as $$
declare target_role text;
begin
 if not private.gc_has_server_permission(p_server_id,'ban_members') then raise exception 'Missing ban-members permission'; end if;
 select role into target_role from public.gc_server_members where server_id=p_server_id and user_id=p_user_id;
 if target_role is null then raise exception 'Member not found'; end if;
 if target_role='owner' then raise exception 'The owner cannot be banned'; end if;
 insert into public.gc_server_bans(server_id,user_id,banned_by,reason) values(p_server_id,p_user_id,auth.uid(),left(coalesce(p_reason,''),500))
 on conflict(server_id,user_id) do update set banned_by=excluded.banned_by,reason=excluded.reason,created_at=now();
 delete from public.gc_server_members where server_id=p_server_id and user_id=p_user_id;
end; $$;
revoke all on function public.gc_server_ban_member(uuid,uuid,text) from public,anon;
grant execute on function public.gc_server_ban_member(uuid,uuid,text) to authenticated;

create or replace function public.gc_create_channel(p_server_id uuid,p_name text,p_type text default 'text')
returns uuid language plpgsql security invoker set search_path=public,pg_temp as $$
declare cid uuid;
begin
 if not private.gc_has_server_permission(p_server_id,'manage_channels') then raise exception 'Missing manage-channels permission'; end if;
 if p_type not in ('text','voice','announcement') then raise exception 'Invalid channel type'; end if;
 insert into public.gc_channels(server_id,name,channel_type,position)
 values(p_server_id,lower(regexp_replace(trim(p_name),'[^a-zA-Z0-9-]','-','g')),p_type,coalesce((select max(position)+1 from public.gc_channels where server_id=p_server_id),0))
 returning id into cid;
 return cid;
end; $$;
revoke all on function public.gc_create_channel(uuid,text,text) from public,anon;
grant execute on function public.gc_create_channel(uuid,text,text) to authenticated;

create or replace function public.gc_set_member_role(p_server_id uuid,p_user_id uuid,p_role text)
returns void language plpgsql security invoker set search_path=public,pg_temp as $$
declare actor_role text; target_role text;
begin
 select role into actor_role from public.gc_server_members where server_id=p_server_id and user_id=auth.uid();
 select role into target_role from public.gc_server_members where server_id=p_server_id and user_id=p_user_id;
 if actor_role not in ('owner','admin') then raise exception 'Only server owners and admins can manage roles'; end if;
 if target_role='owner' then raise exception 'The owner role cannot be changed'; end if;
 if p_role not in ('admin','moderator','member') then raise exception 'Invalid role'; end if;
 if actor_role='admin' and (target_role='admin' or p_role='admin') then raise exception 'Admins cannot promote another admin'; end if;
 update public.gc_server_members set role=p_role,role_id=null where server_id=p_server_id and user_id=p_user_id;
end; $$;
revoke all on function public.gc_set_member_role(uuid,uuid,text) from public,anon;
grant execute on function public.gc_set_member_role(uuid,uuid,text) to authenticated;
