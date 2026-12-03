-- NIPOS: sales can't be deleted (3 December 2026). Sales, refunds, tips and abandoned orders can be read, added
-- and updated by their venue's staff as before, but only $YSTEM can delete them. Staff can still clear rows
-- marked as test data (Backend > Maintenance > Clear test data). Safe to run more than once. Deletes nothing.
do $$ declare t text; begin
  foreach t in array array['sales', 'refunds', 'gratuities', 'abandoned'] loop
    execute format('drop policy if exists "venue members full access" on public.%I', t);
    execute format('drop policy if exists "venue members read" on public.%I', t);
    execute format('drop policy if exists "venue members add" on public.%I', t);
    execute format('drop policy if exists "venue members update" on public.%I', t);
    execute format('drop policy if exists "only system deletes" on public.%I', t);
    execute format('create policy "venue members read" on public.%I for select to authenticated using (public.is_global_admin() or public.is_member_of_venue(venue_id))', t);
    execute format('create policy "venue members add" on public.%I for insert to authenticated with check (public.is_global_admin() or public.is_member_of_venue(venue_id))', t);
    execute format('create policy "venue members update" on public.%I for update to authenticated using (public.is_global_admin() or public.is_member_of_venue(venue_id)) with check (public.is_global_admin() or public.is_member_of_venue(venue_id))', t);
    execute format('create policy "only system deletes" on public.%I for delete to authenticated using (public.is_system_user() or ((public.is_global_admin() or public.is_member_of_venue(venue_id)) and coalesce(data->>''isTest'', '''') = ''true''))', t);
  end loop;
end $$;
-- Clear History on Orders is $YSTEM only now: nobody keeps the old permission.
update public.staff_users set data = jsonb_set(data, '{perms,clearHistory}', 'false') where coalesce((data->'perms'->>'clearHistory')::boolean, false);
