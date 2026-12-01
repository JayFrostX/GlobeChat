create or replace function public.gc_platform_manage_admin(p_username text,p_add boolean)
returns boolean language plpgsql security definer set search_path=''
as $$
declare target uuid;
begin
 if (select auth.uid()) <> 'f6a4d70d-67c1-47eb-86ce-4afa671dbbfd'::uuid then
  raise exception 'Only the primary GlobeChat owner can appoint or remove platform administrators';
 end if;
 select id into target from public.gc_profiles where lower(username)=lower(trim(p_username)) limit 1;
 if target is null then raise exception 'No account found with that username'; end if;
 if target='f6a4d70d-67c1-47eb-86ce-4afa671dbbfd'::uuid and not p_add then raise exception 'The primary owner cannot be removed'; end if;
 if p_add then
  insert into private.gc_platform_admins(user_id,granted_by) values(target,(select auth.uid())) on conflict do nothing;
  insert into private.gc_platform_audit(actor_id,action,target_type,target_id,details) values((select auth.uid()),'admin.grant','user',target::text,jsonb_build_object('username',p_username));
 else
  delete from private.gc_platform_admins where user_id=target;
  insert into private.gc_platform_audit(actor_id,action,target_type,target_id,details) values((select auth.uid()),'admin.revoke','user',target::text,jsonb_build_object('username',p_username));
 end if;
 return true;
end $$;
revoke all on function public.gc_platform_manage_admin(text,boolean) from public,anon;
grant execute on function public.gc_platform_manage_admin(text,boolean) to authenticated;