-- Master settings given to staff ("Edit <setting>": its options, never its on/off switch), one setting at a time, by $YSTEM (Backend > Staff > Edit > Permissions >
-- Master settings, only shown to $YSTEM). Kept in system_theme.settings.masterGrants as
-- { "<staff user id>": ["kitchenScreen", "masterTheme", ...] }, which only $YSTEM can write (through
-- nipos_set_system_setting, with the password), so nobody can give themselves one by editing their own
-- staff record. Someone holding a grant changes just that setting with these functions, no password.
-- Safe to run more than once.

create or replace function public.nipos_has_master_grant(p_key text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.system_theme t join public.staff_users u on u.id = auth.uid()::text
    where t.id = 'current'
      and coalesce((u.data->'perms'->>'active')::boolean, true)
      and coalesce((u.data->'perms'->>'backendAccess')::boolean, false)
      and coalesce(t.settings->'masterGrants'->(auth.uid()::text), '[]'::jsonb) ? p_key
  );
$$;

-- One Master settings feature (or Payment badges / Name for all venues), for someone granted it.
create or replace function public.nipos_staff_set_setting(p_key text, p_value jsonb) returns text
language plpgsql volatile security definer set search_path = public as $$
begin
  if p_key is null or p_key !~ '^[a-zA-Z][a-zA-Z0-9]{1,40}$' or p_key in ('announcementPosts', 'masterGrants', 'backup', 'staffTakings', 'reportHeader', 'scheduledPrices', 'favourites', 'setStockLeft', 'schedulePrices', 'tabs', 'clockInOut', 'closeTabs', 'testWebhooks', 'resendOrder', 'splitBill', 'customerDisplay', 'receipts', 'venueColours', 'layoutGroups', 'loginBranding', 'tabTitles', 'formats', 'paymentColours', 'privateMessages', 'pushChoice', 'stopItems', 'editProducts', 'deleteProducts', 'manageCategories', 'editDeals', 'dealsNow', 'customOffers', 'dealOverlap', 'addStaff', 'editStaff', 'deleteStaff', 'staffSignoutGroups', 'zreadBackend', 'pauseOrders', 'staffSounds', 'addDeleteVenues') then return 'bad_key'; end if;
  if not public.nipos_has_master_grant(p_key) then return 'no_permission'; end if;
  -- Switching a feature on or off is $YSTEM's alone: whatever is sent, it keeps its current switch.
  if jsonb_typeof(p_value) = 'object' then
    p_value := p_value - 'enabled' || jsonb_build_object('enabled', coalesce((select (settings->p_key->>'enabled')::boolean from public.system_theme where id = 'current'), false));
  end if;
  update public.system_theme set settings = jsonb_set(settings, array[p_key], coalesce(p_value, 'null'::jsonb), true),
    ts = (extract(epoch from now()) * 1000)::bigint, set_by = auth.uid()::text where id = 'current';
  return 'ok';
end $$;

-- The master theme, for someone granted "masterTheme".
create or replace function public.nipos_staff_set_master_theme(p_theme text) returns text
language plpgsql volatile security definer set search_path = public as $$
begin
  if not public.nipos_has_master_grant('masterTheme') then return 'no_permission'; end if;
  if p_theme not in ('classic', 'neon-nights', 'classic-pub', 'modern-loft', 'electric-night', 'lounge-sunset', 'coastal-breeze',
                     'speakeasy', 'copper-oak', 'gin-garden', 'midnight-velvet', 'tiki-bar', 'craft-brewery', 'rose-terrace',
                     'arcade', 'nordic-frost', 'sunlight') then
    return 'bad_theme';
  end if;
  update public.system_theme set theme = p_theme, ts = (extract(epoch from now()) * 1000)::bigint, set_by = auth.uid()::text where id = 'current';
  return 'ok';
end $$;

-- The till layout, for someone granted "tillLayout".
create or replace function public.nipos_staff_set_pos_layout(p_layout text) returns text
language plpgsql volatile security definer set search_path = public as $$
begin
  if not public.nipos_has_master_grant('tillLayout') then return 'no_permission'; end if;
  if p_layout not in ('classic', 'tiles', 'colour', 'list', 'pubtill', 'dock') then return 'bad_layout'; end if;
  update public.system_theme set layout = p_layout, ts = (extract(epoch from now()) * 1000)::bigint, set_by = auth.uid()::text where id = 'current';
  return 'ok';
end $$;

-- Notify everyone, for someone given the card by $YSTEM (same as master_themes.sql, with that added).
create or replace function public.nipos_set_announcement(p_venue text, p_text text, p_style text) returns text
language plpgsql volatile security definer set search_path = public as $$
declare me jsonb; s jsonb; k text := coalesce(p_venue, '*'); st text := case when p_style = 'popup' then 'popup' else 'banner' end;
  can_banner boolean; can_popup boolean;
  bucket text := case when p_style = 'popup' then 'announcementPopups' else 'announcementPosts' end;
begin
  select data into me from public.staff_users where id = auth.uid()::text;
  if me is null then return 'not_signed_in'; end if;
  select settings into s from public.system_theme where id = 'current';
  if not coalesce((s->'announcements'->>'enabled')::boolean, false) then return 'off'; end if;
  if not public.is_system_user() then
    -- Given the Notify everyone card by $YSTEM counts the same as Send Announcements plus pop-ups.
    can_popup := coalesce((me->'perms'->>'notifySpecificUsers')::boolean, false) or public.nipos_has_master_grant('announcements');
    can_banner := can_popup or coalesce((me->'perms'->>'sendAnnouncements')::boolean, false);
    if not can_banner or (st = 'popup' and not can_popup) then return 'no_permission'; end if;
    if p_venue is null and not coalesce((me->'perms'->>'globalAdmin')::boolean, false) then return 'no_permission'; end if;
    if p_venue is not null and not (coalesce((me->'perms'->>'globalAdmin')::boolean, false) or (me->'venueIds') ? p_venue) then return 'no_permission'; end if;
  end if;
  -- Banners and pop-ups are kept apart, so an urgent pop-up never knocks a banner down.
  if coalesce(btrim(p_text), '') = '' then
    update public.system_theme set settings = settings #- array[bucket, k] where id = 'current';
  else
    update public.system_theme set settings = jsonb_set(
      case when settings ? bucket then settings else settings || jsonb_build_object(bucket, '{}'::jsonb) end,
      array[bucket, k],
      jsonb_build_object('text', left(btrim(p_text), 280), 'by', me->>'name', 'byId', auth.uid()::text, 'style', st,
        'id', 'a' || (extract(epoch from clock_timestamp()) * 1000)::bigint, 'ts', (extract(epoch from now()) * 1000)::bigint), true)
    where id = 'current';
  end if;
  return 'ok';
end $$;

revoke all on function public.nipos_has_master_grant(text) from public, anon;
revoke all on function public.nipos_staff_set_setting(text, jsonb) from public, anon;
revoke all on function public.nipos_staff_set_master_theme(text) from public, anon;
revoke all on function public.nipos_staff_set_pos_layout(text) from public, anon;
grant execute on function public.nipos_has_master_grant(text) to authenticated, service_role;
grant execute on function public.nipos_staff_set_setting(text, jsonb) to authenticated, service_role;
grant execute on function public.nipos_staff_set_master_theme(text) to authenticated, service_role;
grant execute on function public.nipos_staff_set_pos_layout(text) to authenticated, service_role;
