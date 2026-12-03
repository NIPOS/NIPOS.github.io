-- NIPOS: Cash Office and System Configuration (3 December 2026). Run after master_grants.sql.
-- * X and Z Reads are a manager's job in Backend > Cash Office: past Z Reads are readable with Access Cash
--   Office (the till no longer has an X and Z Read permission or Z Read button).
-- * The Sign-out and sounds page (idle sign-out time, uploaded sounds, sign-out groups) and locking staff
--   sounds need System Configuration (or a Global Admin, or $YSTEM).
-- Safe to run more than once. Deletes nothing.

-- Past Z Reads: Access Cash Office (page permission, on unless set to No) with Backend Access, at their venues.
create or replace function public.has_xzread()
returns boolean language sql stable security definer set search_path to 'public' as $$
  select coalesce((data->'perms'->>'active')::boolean, true)
     and (coalesce((data->'perms'->>'backendAccess')::boolean, false) or coalesce((data->'perms'->>'globalAdmin')::boolean, false))
     and coalesce((data->'perms'->>'pg_zreads')::boolean, true)
  from public.staff_users where id = auth.uid()::text
$$;

-- Sign-out groups.
drop policy if exists "global admin writes groups" on public.staff_groups;
drop policy if exists "global admin updates groups" on public.staff_groups;
drop policy if exists "global admin deletes groups" on public.staff_groups;
drop policy if exists "system configuration writes groups" on public.staff_groups;
drop policy if exists "system configuration updates groups" on public.staff_groups;
drop policy if exists "system configuration deletes groups" on public.staff_groups;
create policy "system configuration writes groups" on public.staff_groups for insert to authenticated
  with check (public.is_global_admin() or public.is_system_user() or public.nipos_has_master_grant('staffSignoutGroups'));
create policy "system configuration updates groups" on public.staff_groups for update to authenticated
  using (public.is_global_admin() or public.is_system_user() or public.nipos_has_master_grant('staffSignoutGroups'))
  with check (public.is_global_admin() or public.is_system_user() or public.nipos_has_master_grant('staffSignoutGroups'));
create policy "system configuration deletes groups" on public.staff_groups for delete to authenticated
  using (public.is_global_admin() or public.is_system_user() or public.nipos_has_master_grant('staffSignoutGroups'));

-- Uploaded notification sounds.
drop policy if exists "global admin uploads notification sounds" on storage.objects;
drop policy if exists "global admin deletes notification sounds" on storage.objects;
drop policy if exists "system configuration uploads notification sounds" on storage.objects;
drop policy if exists "system configuration deletes notification sounds" on storage.objects;
create policy "system configuration uploads notification sounds" on storage.objects for insert to authenticated
  with check (bucket_id = 'notification-sounds' and (public.is_global_admin() or public.is_system_user() or public.nipos_has_master_grant('staffSounds')));
create policy "system configuration deletes notification sounds" on storage.objects for delete to authenticated
  using (bucket_id = 'notification-sounds' and (public.is_global_admin() or public.is_system_user() or public.nipos_has_master_grant('staffSounds')));

-- Idle sign-out time (app_settings stays Global Admin only for everything else).
create or replace function public.nipos_set_session_timeout(p_minutes int) returns text
language plpgsql volatile security definer set search_path = public as $$
begin
  if not (public.is_global_admin() or public.is_system_user() or public.nipos_has_master_grant('staffSignoutGroups')) then return 'no_permission'; end if;
  if p_minutes is not null and (p_minutes < 1 or p_minutes > 1440) then return 'bad_minutes'; end if;
  update public.app_settings set data = jsonb_set(coalesce(data, '{}'::jsonb), '{sessionTimeoutMinutes}', coalesce(to_jsonb(p_minutes), 'null'::jsonb), true),
    ts = (extract(epoch from now()) * 1000)::bigint where id = 'global';
  return 'ok';
end $$;
revoke all on function public.nipos_set_session_timeout(int) from public, anon;
grant execute on function public.nipos_set_session_timeout(int) to authenticated, service_role;
