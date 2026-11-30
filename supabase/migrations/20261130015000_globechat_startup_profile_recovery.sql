create or replace function public.gc_ensure_profile()
returns void language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare uid uuid:=auth.uid(); account_email text; base_name text; safe_name text; final_name text;
begin
 if uid is null then raise exception 'Authentication required'; end if;
 if exists(select 1 from public.gc_profiles where id=uid) then return; end if;
 select email,raw_user_meta_data->>'username' into account_email,base_name from auth.users where id=uid;
 base_name:=coalesce(nullif(base_name,''),split_part(coalesce(account_email,'member'),'@',1),'member');
 safe_name:=lower(regexp_replace(base_name,'[^a-zA-Z0-9_]','','g'));
 if length(safe_name)<2 then safe_name:='member'; end if;
 final_name:=left(safe_name,32);
 insert into public.gc_profiles(id,username,display_name) values(uid,final_name,coalesce(nullif(base_name,''),'Member')) on conflict(id) do nothing;
 if not found then return; end if;
exception when unique_violation then
 final_name:=left(safe_name,23)||'_'||substr(replace(uid::text,'-',''),1,8);
 insert into public.gc_profiles(id,username,display_name) values(uid,final_name,coalesce(nullif(base_name,''),'Member')) on conflict(id) do nothing;
end;
$$;
revoke all on function public.gc_ensure_profile() from public,anon;
grant execute on function public.gc_ensure_profile() to authenticated;