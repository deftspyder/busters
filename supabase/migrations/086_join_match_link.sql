-- Dec 2 (Bill): existing members who sign in with an email Busters doesn't have land in Waiting as a duplicate
-- (Mike Milanich as "Mike Travis", Dewey as a second "Dwight Blanche"). Personnel now sees "Looks like <member>"
-- on the request with a Link button. Busters only suggests; a person with Personnel taps Link to merge.

-- Suggested matches for every join request in the crew. A match is a current member who has never signed in and:
--   same name; or same first name with their callsign as the last name; or a known nickname; or whose last name
--   appears in the sign-in email.
create or replace function public.join_matches(p_crew uuid)
returns table(pending_id uuid, member_id uuid, member_name text, member_status text, reason text)
language sql stable security definer set search_path = '' as $$
  with pend as (
    select p.id, lower(regexp_replace(trim(p.full_name), '\s+', ' ', 'g')) nm, lower(coalesce(u.email, pp.email, '')) em
    from public.people p left join auth.users u on u.id = p.user_id left join public.people_private pp on pp.person_id = p.id
    where p.crew_id = p_crew and p.status = 'pending'),
  mem as (
    select m.id, m.full_name, m.status, lower(regexp_replace(trim(m.full_name), '\s+', ' ', 'g')) nm, lower(coalesce(m.callsign, '')) cs
    from public.people m where m.crew_id = p_crew and m.status in ('active', 'rookie') and m.user_id is null),
  hits as (
    select pend.id pid, mem.id mid, mem.full_name, mem.status, 1 rk, 'Same name' why from pend join mem on mem.nm = pend.nm
    union all
    select pend.id, mem.id, mem.full_name, mem.status, 2, 'Their callsign is ' || initcap(mem.cs)
      from pend join mem on mem.cs <> '' and split_part(pend.nm, ' ', 1) = split_part(mem.nm, ' ', 1)
       and pend.nm = split_part(mem.nm, ' ', 1) || ' ' || mem.cs
    union all
    select pend.id, mem.id, mem.full_name, mem.status, 3, 'Known nickname'
      from pend join public.name_aliases a on a.crew_id = p_crew and lower(trim(a.alias)) = pend.nm join mem on mem.id = a.person_id
    union all
    select pend.id, mem.id, mem.full_name, mem.status, 4, 'Email has ' || initcap(split_part(mem.nm, ' ', -1))
      from pend join mem on length(split_part(mem.nm, ' ', -1)) >= 4
       and split_part(pend.em, '@', 1) like '%' || replace(split_part(mem.nm, ' ', -1), '''', '') || '%')
  select distinct on (pid, mid) pid, mid, full_name, status, why from hits
  where public.can(p_crew, 'approve_members') or public.can(p_crew, 'manage_recruits')
  order by pid, mid, rk;
$$;
revoke all on function public.join_matches(uuid) from public, anon;
grant execute on function public.join_matches(uuid) to authenticated;

-- Link a join request to the existing member: the sign-in moves onto the member, the request is removed.
create or replace function public.link_join(p_pending uuid, p_member uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare j public.people; m public.people; em text; uid uuid;
begin
  select * into j from public.people where id = p_pending;
  select * into m from public.people where id = p_member;
  if j.id is null or m.id is null or j.crew_id <> m.crew_id then raise exception 'not found'; end if;
  if not (public.can(j.crew_id, 'approve_members') or public.can(j.crew_id, 'manage_recruits')) then raise exception 'not allowed'; end if;
  if j.status <> 'pending' then raise exception 'that request was already decided'; end if;
  if m.status not in ('active', 'rookie') then raise exception 'pick a current member or rookie'; end if;
  if m.user_id is not null then raise exception '% already signs in with another account', m.full_name; end if;
  uid := j.user_id;
  select pp.email into em from public.people_private pp where pp.person_id = j.id;
  if em is null and uid is not null then select u.email into em from auth.users u where u.id = uid; end if;
  update public.action_log set actor_id = m.id where actor_id = j.id;
  update public.people set user_id = null where id = j.id;
  delete from public.people_private where person_id = j.id;
  delete from public.people where id = j.id;
  update public.people set user_id = uid, updated_at = now() where id = m.id;
  if em is not null then
    insert into public.people_private (person_id, crew_id, email) values (m.id, m.crew_id, em)
      on conflict (person_id) do update set email = coalesce(nullif(trim(public.people_private.email), ''), excluded.email);
  end if;
  -- Keep the name they typed as a nickname, so Discord and the sheet can match it later.
  if lower(trim(j.full_name)) <> lower(trim(m.full_name)) then
    insert into public.name_aliases (crew_id, alias, person_id) values (m.crew_id, trim(j.full_name), m.id) on conflict do nothing;
  end if;
  perform public.log_action(m.crew_id, 'linked', 'person', m.id,
    'Linked the sign-in ' || coalesce(em, '') || ' (asked to join as ' || j.full_name || ') to ' || m.full_name);
end $$;
revoke all on function public.link_join(uuid, uuid) from public, anon;
grant execute on function public.link_join(uuid, uuid) to authenticated;
