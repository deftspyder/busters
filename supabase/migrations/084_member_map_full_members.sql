-- Dec 1 (Bill): the member map is only for full members. Rookies and people still waiting don't get the
-- Google My Maps id or the member map points; full (active) members, crew admins and app admins do.
create or replace function public.is_full_member(p_crew uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.people p where p.crew_id = p_crew and p.user_id = auth.uid() and p.status = 'active')
      or public.can(p_crew, 'crew_admin') or public.is_app_admin();
$$;
revoke all on function public.is_full_member(uuid) from public, anon;
grant execute on function public.is_full_member(uuid) to authenticated;

create or replace function public.crew_settings(p_crew uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('members_map_mid', case when public.is_full_member(p_crew) then c.members_map_mid end,
                            'donate_codes', c.donate_codes, 'pack_monitor', c.pack_monitor)
  from public.crews c where c.id = p_crew and public.in_crew(p_crew);
$$;

create or replace function public.member_map(p_crew uuid)
returns table(person_id uuid, city text, lat double precision, lng double precision)
language sql stable security definer set search_path = '' as $$
  select p.id, initcap(trim(p.city)), g.lat, g.lng
  from public.people p join public.city_geo g on g.city_key = lower(trim(p.city))
  where p.crew_id = p_crew and p.show_on_map and p.status in ('active','rookie')
    and g.lat is not null and public.in_crew(p_crew) and public.is_full_member(p_crew);
$$;
