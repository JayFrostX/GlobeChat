create or replace function public.gc_notify_server_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_server_id uuid;
  v_server_name text;
  v_channel_name text;
  v_actor_name text;
  v_message text;
begin
  v_message := lower(coalesce(new.content, ''));
  select c.server_id, s.name, c.name
    into v_server_id, v_server_name, v_channel_name
    from public.gc_channels c
    join public.gc_servers s on s.id = c.server_id
   where c.id = new.channel_id;
  select coalesce(p.display_name, p.username, 'Someone')
    into v_actor_name
    from public.gc_profiles p
   where p.id = new.user_id;
  if v_server_id is null then return new; end if;
  insert into public.gc_notifications
    (recipient_id, actor_id, kind, server_id, channel_id, message_id, title, body)
  select sm.user_id, new.user_id,
    case
      when v_message ~ '(^|[^[:alnum:]_])@(everyone|here)([^[:alnum:]_]|$)'
        or position('<@' || sm.user_id::text || '>' in v_message) > 0
        or position('<@!' || sm.user_id::text || '>' in v_message) > 0
        or (p.username is not null and position('@' || lower(p.username) in v_message) > 0)
        or (p.display_name is not null and length(trim(p.display_name)) > 0
            and position('@' || lower(trim(p.display_name)) in v_message) > 0)
        or exists (
          select 1 from public.gc_server_roles r
          where r.id = sm.role_id and r.server_id = v_server_id
            and r.mentionable = true and length(trim(r.name)) > 0
            and position('@' || lower(trim(r.name)) in v_message) > 0
        )
      then 'mention' else 'message'
    end,
    v_server_id, new.channel_id, new.id,
    coalesce(v_actor_name, 'Someone') || ' in #' || coalesce(v_channel_name, 'channel'),
    left(coalesce(new.content, 'Sent an attachment'), 180)
  from public.gc_server_members sm
  left join public.gc_profiles p on p.id = sm.user_id
  where sm.server_id = v_server_id and sm.user_id <> new.user_id;
  return new;
end;
$function$;