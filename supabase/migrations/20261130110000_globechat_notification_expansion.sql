-- Expand GlobeChat notifications to cover social events and support inbox items without a message row.
alter table public.gc_notifications alter column message_id drop not null;
alter table public.gc_notifications drop constraint if exists gc_notifications_kind_check;
alter table public.gc_notifications add constraint gc_notifications_kind_check
  check (kind = any (array['message'::text,'mention'::text,'dm'::text,'friend'::text]));

create index if not exists gc_notifications_recipient_unread_created_idx
  on public.gc_notifications (recipient_id, created_at desc)
  where read_at is null;

create or replace function public.gc_notify_friend_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor_name text;
begin
  if new.status <> 'pending' then
    return new;
  end if;
  select coalesce(p.display_name,p.username,'Someone')
    into v_actor_name
    from public.gc_profiles p
   where p.id = new.requester_id;
  insert into public.gc_notifications
    (recipient_id,actor_id,kind,title,body)
  values
    (new.addressee_id,new.requester_id,'friend',
     coalesce(v_actor_name,'Someone') || ' sent you a friend request',
     'Open Friends to accept or ignore this request.');
  return new;
end;
$function$;

drop trigger if exists gc_notify_friend_request_insert on public.gc_friendships;
create trigger gc_notify_friend_request_insert
after insert on public.gc_friendships
for each row execute function public.gc_notify_friend_request();

revoke all on function public.gc_notify_friend_request() from public, anon, authenticated;
