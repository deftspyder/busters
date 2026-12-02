-- Dec 1: Busters is open to everyone, so Discord posts can link to the app now.
-- Event cards get a second row with an "Open in Busters" link button (the first row is full at 5 buttons).
-- The private Details reply's title links to the event in Busters.
create or replace function public.dc_buttons(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $function$
declare addr text; r jsonb;
begin
  select coalesce(pp.address, pp.name) into addr from public.dc_primary_place(p_event) pp;
  -- Row 1: Going / Maybe / Can't, then icon-only Navigate and Details (Discord allows 5 buttons per row).
  r := jsonb_build_array(
    jsonb_build_object('type', 2, 'style', 3, 'label', 'Going', 'custom_id', 'rsvp:' || p_event || ':going'),
    jsonb_build_object('type', 2, 'style', 2, 'label', 'Maybe', 'custom_id', 'rsvp:' || p_event || ':maybe'),
    jsonb_build_object('type', 2, 'style', 4, 'label', 'Can''t', 'custom_id', 'rsvp:' || p_event || ':no'));
  if addr is not null then
    r := r || jsonb_build_object('type', 2, 'style', 5, 'emoji', jsonb_build_object('name', '🧭'),
      'url', 'https://www.google.com/maps/search/?api=1&query=' || replace(replace(replace(replace(replace(replace(addr, '%', '%25'), '+', '%2B'), '&', '%26'), '?', '%3F'), '#', '%23'), ' ', '+'));
  end if;
  r := r || jsonb_build_object('type', 2, 'style', 2, 'emoji', jsonb_build_object('name', 'ℹ️'), 'custom_id', 'details:' || p_event);
  -- Row 2: open the event in the app.
  return jsonb_build_array(
    jsonb_build_object('type', 1, 'components', r),
    jsonb_build_object('type', 1, 'components', jsonb_build_array(
      jsonb_build_object('type', 2, 'style', 5, 'label', 'Open in Busters', 'url', 'https://busters.app/#event/' || p_event))));
end $function$;

do $$
declare d text;
begin
  d := pg_get_functiondef('public.discord_details'::regproc);
  d := replace(d, 'jsonb_build_object(''color'', 3519208, ''title'', left(e.title, 250), ''fields'', f)',
                  'jsonb_build_object(''color'', 3519208, ''title'', left(e.title, 250), ''url'', ''https://busters.app/#event/'' || e.id, ''fields'', f)');
  if position('busters.app/#event' in d) = 0 then raise exception 'discord_details not patched'; end if;
  execute d;
end $$;
