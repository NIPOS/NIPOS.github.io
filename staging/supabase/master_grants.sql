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
  if p_key is null or p_key !~ '^[a-zA-Z][a-zA-Z0-9]{1,40}$' or p_key in ('announcementPosts', 'masterGrants', 'backup', 'staffTakings', 'reportHeader', 'scheduledPrices', 'favourites', 'setStockLeft', 'schedulePrices', 'tabs', 'clockInOut', 'closeTabs', 'testWebhooks') then return 'bad_key'; end if;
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

revoke all on function public.nipos_has_master_grant(text) from public, anon;
revoke all on function public.nipos_staff_set_setting(text, jsonb) from public, anon;
revoke all on function public.nipos_staff_set_master_theme(text) from public, anon;
revoke all on function public.nipos_staff_set_pos_layout(text) from public, anon;
grant execute on function public.nipos_has_master_grant(text) to authenticated, service_role;
grant execute on function public.nipos_staff_set_setting(text, jsonb) to authenticated, service_role;
grant execute on function public.nipos_staff_set_master_theme(text) to authenticated, service_role;
grant execute on function public.nipos_staff_set_pos_layout(text) to authenticated, service_role;
