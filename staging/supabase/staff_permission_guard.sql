-- NIPOS: staff permission safety net (3 December 2026).
-- Nobody can give (or take away) a permission they don't hold themselves; only the $YSTEM accounts can
-- change any permission. Nobody but $YSTEM can mark a staff record as a system account.
-- A Global Admin holds every permission except Backend pages set to No on their own record.
-- Writes made by NIPOS's own server functions (the service role, no signed-in person) aren't checked
-- here; manage-staff checks those itself. Safe to run more than once. Deletes nothing.

-- Does this person's permission list hold permission k? (Page permissions pg_… are on unless set to No.)
create or replace function public.nipos_perm_held(p jsonb, k text) returns boolean
language sql immutable as $$
  select case
    when k like 'pg\_%' then coalesce((p->>k)::boolean, true)
    when k = 'globalAdmin' then coalesce((p->>'globalAdmin')::boolean, false)
    else coalesce((p->>'globalAdmin')::boolean, false) or coalesce((p->>k)::boolean, false)
  end;
$$;

-- The value stored on a record for permission k (no Global Admin rule: what the record itself says).
create or replace function public.nipos_perm_value(p jsonb, k text) returns boolean
language sql immutable as $$
  select case when k like 'pg\_%' then coalesce((p->>k)::boolean, true) else coalesce((p->>k)::boolean, false) end;
$$;

create or replace function public.nipos_guard_staff_perms() returns trigger
language plpgsql security definer set search_path = public as $$
declare me jsonb; mine jsonb; old_p jsonb; new_p jsonb; k text; blocked text[] := array[]::text[];
begin
  if auth.uid() is null then return new; end if;                 -- NIPOS's own server functions
  select data into me from public.staff_users where id = auth.uid()::text;
  if coalesce((me->>'system')::boolean, false) then return new; end if;  -- the $YSTEM accounts
  if coalesce((new.data->>'system')::boolean, false) is distinct from
     (case when tg_op = 'UPDATE' then coalesce((old.data->>'system')::boolean, false) else false end) then
    raise exception 'Only $YSTEM can make or change a system account' using errcode = '42501';
  end if;
  mine := coalesce(me->'perms', '{}'::jsonb);
  old_p := case when tg_op = 'UPDATE' then coalesce(old.data->'perms', '{}'::jsonb) else '{}'::jsonb end;
  new_p := coalesce(new.data->'perms', '{}'::jsonb);
  for k in select jsonb_object_keys(old_p) union select jsonb_object_keys(new_p) loop
    continue when k = 'active';                                   -- Account Active isn't a permission
    if public.nipos_perm_value(old_p, k) is distinct from public.nipos_perm_value(new_p, k)
       and not public.nipos_perm_held(mine, k) then
      blocked := blocked || k;
    end if;
  end loop;
  if array_length(blocked, 1) > 0 then
    raise exception 'You can''t give or take away permissions you don''t have yourself: %', array_to_string(blocked, ', ') using errcode = '42501';
  end if;
  return new;
end $$;

drop trigger if exists nipos_guard_staff_perms on public.staff_users;
create trigger nipos_guard_staff_perms before insert or update on public.staff_users
  for each row execute function public.nipos_guard_staff_perms();

revoke all on function public.nipos_guard_staff_perms() from public, anon, authenticated;
