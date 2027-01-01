-- Alerte « désengagement » : quand quelqu'un qui avait répondu « Présent » à une prestation à venir
-- passe à « Absent » ou « Peut-être », les admins reçoivent une notification.
create function public.notify_response_change() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.response = 'present' and new.response in ('absent', 'peut_etre')
     and exists (select 1 from public.events e
                 where e.id = new.event_id and e.kind = 'prestation' and e.starts_at > now()) then
    perform public.send_notifications(jsonb_build_object(
      'type', 'desengagement', 'event_id', new.event_id, 'profile_id', new.profile_id,
      'response', new.response::text));
  end if;
  return new;
end;
$$;
create trigger event_participants_desengagement after update of response on public.event_participants
  for each row execute function public.notify_response_change();
