-- Master settings (and actions inside Backend pages) that staff other than $YSTEM may change. Each one
-- comes with a staff permission (Backend > Staff > Edit > Permissions), given by anyone with Manage Staff.
-- Page permissions (pg_…) are on unless set to No; the others are off until ticked, and a Global Admin has
-- them all. Switching a feature on or off stays $YSTEM's alone. Keep in step with GRANT_PERMS in
-- backend.html. (The function keeps its old name, nipos_has_master_grant, so nothing calling it changes.)
-- Safe to run more than once.

create or replace function public.nipos_has_master_grant(p_key text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare p jsonb; ga boolean; needs text[];
begin
  select u.data->'perms' into p from public.staff_users u where u.id = auth.uid()::text;
  ga := coalesce((p->>'globalAdmin')::boolean, false);
  -- Backend Access: ticked, or a Global Admin (who can always use the Backend).
  if p is null or not coalesce((p->>'active')::boolean, true) or not (ga or coalesce((p->>'backendAccess')::boolean, false)) then return false; end if;
  needs := case
    when p_key = 'stopItems' then array['productsOnStop']
    when p_key in ('editProducts', 'deleteProducts', 'manageCategories', 'dietTags', 'drinkOptions') then array['productConfig']
    when p_key in ('editDeals', 'dealsNow', 'customOffers', 'dealOverlap', 'discounts') then array['pg_discounts']
    when p_key in ('addStaff', 'editStaff', 'deleteStaff') then array['pg_users']
    when p_key in ('staffSignoutGroups', 'staffSounds') then array['systemConfig']
    when p_key in ('zreadBackend', 'zReminder', 'dailySummary') then array['pg_zreads']
    when p_key in ('pauseOrders', 'quickNotes', 'lateOrders', 'tableRules', 'managerApproval', 'reasons', 'remote') then array['pg_notifications']
    when p_key in ('addDeleteVenues', 'copyVenue', 'discordSettings', 'openingHours', 'siteName') then array['pg_venues']
    when p_key in ('scheduledStops', 'schedulePrices') then array['pg_products']
    when p_key = 'setStockLeft' then array['pg_products', 'stocktaker']
    when p_key = 'stockCounts' then array['stocktaker']
    when p_key = 'closeTabs' then array['pg_tabs']
    when p_key in ('testWebhooks', 'sessionTimeouts', 'cashButtons', 'bigText', 'deviceHealth', 'personal', 'alertSettings', 'serviceWording') then array['systemConfig']
    when p_key = 'training' then array['trainingMode']
    when p_key = 'roleTemplates' then array['globalAdmin']
    when p_key = 'kitchenScreen' then array['editKitchenScreen']
    when p_key = 'maintenance' then array['editMaintenance']
    when p_key = 'announcements' then array['sendAnnouncements']
    when p_key = 'takingsTarget' then array['pg_dashboard']
    when p_key = 'exportData' then array['pg_reports']
    when p_key = 'activityLog' then array['pg_activity']
    else array[]::text[] end;
  return exists (select 1 from unnest(needs) k where
    case when k like 'pg\_%' then coalesce((p->>k)::boolean, true) else ga or coalesce((p->>k)::boolean, false) end);
end $$;

-- One Master settings feature's options (or Name for all venues), for someone whose permissions allow it.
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

-- The master theme: $YSTEM only now (no permission gives "masterTheme"), kept so older pages get a clear no.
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

-- The till layout: $YSTEM only now (no permission gives "tillLayout"), kept so older pages get a clear no.
create or replace function public.nipos_staff_set_pos_layout(p_layout text) returns text
language plpgsql volatile security definer set search_path = public as $$
begin
  if not public.nipos_has_master_grant('tillLayout') then return 'no_permission'; end if;
  if p_layout not in ('classic', 'tiles', 'colour', 'list', 'pubtill', 'dock') then return 'bad_layout'; end if;
  update public.system_theme set layout = p_layout, ts = (extract(epoch from now()) * 1000)::bigint, set_by = auth.uid()::text where id = 'current';
  return 'ok';
end $$;

-- Notify everyone (same as master_themes.sql). Pop-ups need Notify Specific Users.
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
    can_popup := coalesce((me->'perms'->>'notifySpecificUsers')::boolean, false);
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
