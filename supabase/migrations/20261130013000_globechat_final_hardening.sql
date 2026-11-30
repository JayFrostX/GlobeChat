-- Final GlobeChat hardening: exact usernames, private join helper, optimized indexes and RLS.
create or replace function public.gc_handle_new_user()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare base_name text; safe_name text; final_name text;
begin
 base_name:=coalesce(new.raw_user_meta_data->>'username',split_part(new.email,'@',1),'member');
 safe_name:=lower(regexp_replace(base_name,'[^a-zA-Z0-9_]','','g'));
 if length(safe_name)<2 then safe_name:='member'; end if;
 final_name:=left(safe_name,32);
 insert into public.gc_profiles(id,username,display_name) values(new.id,final_name,coalesce(nullif(new.raw_user_meta_data->>'display_name',''),base_name)) on conflict(username) do nothing;
 if not found then
  final_name:=left(safe_name,24)||'_'||substr(replace(new.id::text,'-',''),1,7);
  insert into public.gc_profiles(id,username,display_name) values(new.id,final_name,coalesce(nullif(new.raw_user_meta_data->>'display_name',''),base_name)) on conflict(id) do nothing;
 end if;
 return new;
end; $$;
revoke all on function public.gc_handle_new_user() from public,anon,authenticated;
create or replace function private.gc_join_server(p_invite_code text)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare sid uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 select id into sid from public.gc_servers where invite_code=upper(trim(p_invite_code));
 if sid is null then raise exception 'Invalid invite code'; end if;
 insert into public.gc_server_members(server_id,user_id) values(sid,auth.uid()) on conflict do nothing;
 return sid;
end; $$;
revoke all on function private.gc_join_server(text) from public,anon;
grant execute on function private.gc_join_server(text) to authenticated;
create or replace function public.gc_join_server(p_invite_code text)
returns uuid language sql security invoker set search_path=public,pg_temp as $$ select private.gc_join_server(p_invite_code); $$;
revoke all on function public.gc_join_server(text) from public,anon;
grant execute on function public.gc_join_server(text) to authenticated;
drop policy if exists gc_profiles_update on public.gc_profiles;
create policy gc_profiles_update on public.gc_profiles for update to authenticated using(id=(select auth.uid())) with check(id=(select auth.uid()));
drop policy if exists gc_friendships_read on public.gc_friendships;
create policy gc_friendships_read on public.gc_friendships for select to authenticated using(requester_id=(select auth.uid()) or addressee_id=(select auth.uid()));
drop policy if exists gc_friendships_insert on public.gc_friendships;
create policy gc_friendships_insert on public.gc_friendships for insert to authenticated with check(requester_id=(select auth.uid()));
drop policy if exists gc_members_delete on public.gc_server_members;
create policy gc_members_delete on public.gc_server_members for delete to authenticated using(user_id=(select auth.uid()) or exists(select 1 from public.gc_servers s where s.id=server_id and s.owner_id=(select auth.uid())));
create index if not exists gc_channels_server_id_idx on public.gc_channels(server_id);
create index if not exists gc_dm_members_user_id_idx on public.gc_dm_members(user_id);
create index if not exists gc_dm_messages_user_id_idx on public.gc_dm_messages(user_id);
create index if not exists gc_friendships_addressee_id_idx on public.gc_friendships(addressee_id);
create index if not exists gc_message_reactions_user_id_idx on public.gc_message_reactions(user_id);
create index if not exists gc_messages_user_id_idx on public.gc_messages(user_id);
create index if not exists gc_messages_reply_to_idx on public.gc_messages(reply_to);
create index if not exists gc_server_members_user_id_idx on public.gc_server_members(user_id);
create index if not exists gc_servers_owner_id_idx on public.gc_servers(owner_id);
