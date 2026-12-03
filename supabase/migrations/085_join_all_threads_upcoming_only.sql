-- Dec 2 (Bill): adding someone to an archived Discord thread brings it back up in #rookies. When Amy got
-- "join all threads", Busters added her to past events' threads (Miller, Holiday in the Park) and they reappeared.
-- People with join-all now only get added to threads of events that haven't ended yet, same as event workers.
create or replace function public.dc_thread_sync() returns integer
language plpgsql security definer set search_path = '' as $function$
declare r record; n int := 0; st int; today date := (now() at time zone 'America/Los_Angeles')::date;
begin
  for r in
    with th as (
      select t.event_id, t.crew_id, t.thread_id, coalesce(e.end_date, e.event_date) as last_day, e.status
      from public.discord_threads t join public.events e on e.id = t.event_id
        join public.crew_discord d on d.crew_id = t.crew_id and d.bot_token is not null
      where e.status = 'scheduled' and not e.date_tbd and coalesce(e.end_date, e.event_date) >= today),
    want as (
      select th.event_id, th.crew_id, th.thread_id, pp.discord_user_id
      from th cross join lateral public.event_workers(th.event_id) w
        join public.people_private pp on pp.person_id = w and pp.discord_user_id is not null
      union
      select th.event_id, th.crew_id, th.thread_id, pp.discord_user_id
      from th join public.people p on p.crew_id = th.crew_id and p.status in ('active', 'rookie')
          and (p.abilities && array['webmaster', 'crew_admin', 'edit_events'] or exists (select 1 from auth.users u join public.app_admin_emails a on lower(a.email) = lower(u.email) where u.id = p.user_id))
        join public.people_private pp on pp.person_id = p.id and pp.discord_user_id is not null and pp.join_all_threads)
    select * from want w
    where not exists (select 1 from public.discord_thread_members m where m.event_id = w.event_id and m.discord_user_id = w.discord_user_id)
    limit 20 loop
    st := public.dc_http(r.crew_id, 'PUT', '/channels/' || r.thread_id || '/thread-members/' || r.discord_user_id, null);
    if st between 200 and 299 then
      insert into public.discord_thread_members (event_id, discord_user_id) values (r.event_id, r.discord_user_id) on conflict do nothing;
      n := n + 1;
    end if;
  end loop;
  return n;
end $function$;
