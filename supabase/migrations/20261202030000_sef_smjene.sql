-- Šef smjene u kasa načinu. Pare broji samo šef; ostali konobari na kraju samo
-- završe svoju smjenu (potvrde šta su prodali), bez brojanja novca.
--
-- Gazda u Radnicima označi ko može biti šef smjene (dozvola, ne raspored). U kasa
-- načinu smjenu otvara samo takav radnik; lokal bez ijednog označenog radi kao prije
-- (otvara bilo ko). Ako je smjenu otvorio jedan označeni, a šef je danas drugi, pravi
-- šef je preuzme: od tada on vodi stanje i broji pare, a prvi postaje konobar u smjeni.
--
-- Konobar koji je kliknuo „Ja sam u sljedećoj smjeni” ne ulazi u otvorenu smjenu;
-- u kasa načinu narudžbu može kucati samo šef ili konobar koji je ušao u smjenu i
-- još je nije završio.
--
-- Sve važi samo za lokale sa uključenim kasa načinom; ostali rade kao prije.

alter table public.workers add column can_lead boolean not null default false;
alter table public.shift_members add column finished_at timestamptz;

-- Smjenu je otvorila zamjena šefa: konobar koji nije označen kao šef, kad šefa nema.
-- Važi samo za tu smjenu; kad pravi šef preuzme smjenu, oznaka nestaje.
alter table public.shifts add column stand_in boolean not null default false;

-- Može li radnik otvoriti ili preuzeti smjenu: označen je, ili lokal nema označenih.
create function private.worker_can_lead(p_worker_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select w.can_lead or not exists (
    select 1 from public.workers o
    where o.venue_id = w.venue_id and o.active and o.can_lead)
  from public.workers w where w.id = p_worker_id;
$$;
revoke execute on function private.worker_can_lead(uuid) from public, anon, authenticated;

-- Gazda označava ko može biti šef smjene.
create function public.admin_set_worker_lead(p_worker_id uuid, p_lead boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_worker public.workers;
begin
  select * into v_worker from public.workers w where w.id = p_worker_id;
  if not found or not private.is_venue_admin(v_worker.venue_id) then
    raise exception 'Nemate pristup ovom radniku' using errcode = '42501';
  end if;
  -- Šef smjene postoji samo u lokalu sa više konobara u smjeni; to uključuje prodavac.
  if coalesce(p_lead, false) and not exists (
    select 1 from public.venues v where v.id = v_worker.venue_id and v.kasa_mode
  ) then
    raise exception 'Šef smjene se postavlja samo u lokalu sa više konobara u smjeni.'
      using errcode = 'P0001';
  end if;
  update public.workers w set can_lead = coalesce(p_lead, false) where w.id = p_worker_id;
end;
$$;
revoke execute on function public.admin_set_worker_lead(uuid, boolean) from public, anon;
grant execute on function public.admin_set_worker_lead(uuid, boolean) to authenticated;

-- Otvaranje smjene: u kasa načinu samo radnik koji može biti šef. Okidač prije
-- upisa nove smjene, pa start_shift ostaje isti.
create function private.shifts_before_insert_lead()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_kasa boolean;
begin
  select v.kasa_mode into v_kasa from public.venues v where v.id = new.venue_id;
  if v_kasa and not private.worker_can_lead(new.worker_id) then
    -- Zamjena šefa: start_shift_stand_in je izričito tražio otvaranje bez šefa.
    if current_setting('sanko.stand_in', true) = 'on' then
      new.stand_in := true;
    else
      raise exception 'Smjenu otvara šef smjene. Sačekajte da je otvori, pa uđite u nju.'
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;
create trigger shifts_before_insert_lead
  before insert on public.shifts
  for each row execute function private.shifts_before_insert_lead();

-- Zamjena šefa: šefa nema (ni gazde da ga označi), pa smjenu otvara konobar koji
-- nije označen. Isto kao start_shift, uz oznaku zamjene na smjeni.
create function public.start_shift_stand_in(p_token text, p_shift_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform set_config('sanko.stand_in', 'on', true);
  return public.start_shift(p_token, p_shift_id);
end;
$$;
revoke execute on function public.start_shift_stand_in(text, uuid) from public;
grant execute on function public.start_shift_stand_in(text, uuid) to anon, authenticated;

-- Šef smjene je preuzima: on od sada vodi stanje i broji pare (njegov telefon), a
-- dosadašnji šef ostaje u smjeni kao konobar. Telefon novog šefa odmah zatim zove
-- start_shift, koji mu predaje smjenu.
create function public.take_over_shift(p_token text, p_shift_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_shift public.shifts;
  v_worker public.workers;
begin
  select * into v_shift from public.shifts s
  where s.id = p_shift_id and s.venue_id = v_session.venue_id
  for update;
  if not found or v_shift.closed_at is not null then
    raise exception 'Smjena više nije otvorena.' using errcode = 'P0001';
  end if;
  if not exists (
    select 1 from public.venues v where v.id = v_shift.venue_id and v.kasa_mode
  ) then
    raise exception 'Ovaj lokal radi sa jednim konobarom u smjeni.' using errcode = 'P0001';
  end if;
  if v_shift.worker_id = v_session.worker_id then
    return;
  end if;
  if not private.worker_can_lead(v_session.worker_id) then
    raise exception 'Šefa smjene može preuzeti samo radnik kojeg je gazda označio kao šefa.'
      using errcode = '42501';
  end if;
  select * into v_worker from public.workers w where w.id = v_session.worker_id;

  -- Dosadašnji šef postaje konobar u smjeni, od početka smjene.
  insert into public.shift_members (shift_id, worker_id, venue_id, worker_name, joined_at)
  values (v_shift.id, v_shift.worker_id, v_shift.venue_id, v_shift.worker_name, v_shift.opened_at)
  on conflict (shift_id, worker_id) do nothing;
  delete from public.shift_members m
  where m.shift_id = v_shift.id and m.worker_id = v_worker.id;

  update public.shifts s
  set worker_id = v_worker.id, worker_name = v_worker.name,
      device_id = v_session.device_id, stand_in = false, updated_at = now()
  where s.id = v_shift.id;
end;
$$;
revoke execute on function public.take_over_shift(text, uuid) from public;
grant execute on function public.take_over_shift(text, uuid) to anon, authenticated;

-- Konobar završava svoju smjenu: potvrđuje šta je prodao, bez brojanja para.
-- Poslije toga više ne kuca narudžbe u toj smjeni.
create function public.member_finish(p_token text, p_shift_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
begin
  update public.shift_members m
  set finished_at = coalesce(m.finished_at, now())
  where m.shift_id = p_shift_id and m.worker_id = v_session.worker_id
    and m.venue_id = v_session.venue_id;
  if not found then
    raise exception 'Niste u ovoj smjeni.' using errcode = '42501';
  end if;
end;
$$;
revoke execute on function public.member_finish(text, uuid) from public;
grant execute on function public.member_finish(text, uuid) to anon, authenticated;

-- Narudžba u kasa načinu: samo šef ili konobar koji je u smjeni i nije je završio.
-- Okidač prije upisa narudžbe, pa place_order ostaje isti.
create function private.orders_before_insert_member()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shift public.shifts;
  v_member public.shift_members;
begin
  if not exists (select 1 from public.venues v where v.id = new.venue_id and v.kasa_mode) then
    return new;
  end if;
  select * into v_shift from public.shifts s
  where s.venue_id = new.venue_id and s.closed_at is null;
  if not found or v_shift.worker_id = new.worker_id then
    return new;
  end if;
  select * into v_member from public.shift_members m
  where m.shift_id = v_shift.id and m.worker_id = new.worker_id;
  if not found then
    raise exception 'Prvo uđite u smjenu koju vodi %.', v_shift.worker_name using errcode = 'P0001';
  end if;
  if v_member.finished_at is not null then
    raise exception 'Završili ste svoju smjenu; narudžbe više ne možete kucati.'
      using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger orders_before_insert_member
  before insert on public.orders
  for each row execute function private.orders_before_insert_member();

-- Smjena za konobara: i može li on biti šef, i redni broj smjene u danu.
create or replace function public.venue_shift(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_venue public.venues;
  v_shift public.shifts;
  v_member public.shift_members;
  v_lead boolean := private.worker_can_lead(v_session.worker_id);
begin
  select * into v_venue from public.venues v where v.id = v_session.venue_id;
  select * into v_shift from public.shifts s
  where s.venue_id = v_venue.id and s.closed_at is null;
  if not found then
    return jsonb_build_object('kasa_mode', v_venue.kasa_mode, 'can_lead', v_lead,
      'shift', null, 'chief', false, 'member', null);
  end if;
  select * into v_member from public.shift_members m
  where m.shift_id = v_shift.id and m.worker_id = v_session.worker_id;
  return jsonb_build_object(
    'kasa_mode', v_venue.kasa_mode,
    'can_lead', v_lead,
    'shift', jsonb_build_object(
      'id', v_shift.id, 'worker_name', v_shift.worker_name, 'opened_at', v_shift.opened_at,
      'seq', v_shift.seq, 'stand_in', v_shift.stand_in),
    'chief', v_shift.worker_id = v_session.worker_id,
    'member', case when v_member.shift_id is null then null else jsonb_build_object(
      'joined_at', v_member.joined_at, 'finished_at', v_member.finished_at) end
  );
end;
$$;

-- Konobari smjene: prodaja i je li završio; bez predaje para (pare broji šef).
create or replace function private.shift_workers_json(p_shift public.shifts)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(w.j order by w.ord, w.joined_at), '[]'::jsonb)
  from (
    select 0 as ord, p_shift.opened_at as joined_at, jsonb_build_object(
      'worker_id', p_shift.worker_id, 'worker_name', p_shift.worker_name, 'chief', true,
      'sold', private.worker_sold(p_shift, p_shift.worker_id),
      'finished_at', null) as j
    union all
    select 1, m.joined_at, jsonb_build_object(
      'worker_id', m.worker_id, 'worker_name', m.worker_name, 'chief', false,
      'sold', private.worker_sold(p_shift, m.worker_id),
      'finished_at', m.finished_at)
    from public.shift_members m
    where m.shift_id = p_shift.id
  ) w;
$$;

-- Predaja para po konobaru se više ne koristi: pare broji samo šef.
drop function public.member_handover(text, uuid, integer, integer);
alter table public.shift_members drop column cash, drop column card, drop column handed_at;

-- ---------------------------------------------------------------------------
-- Panel superadmina: prekidač „Više konobara u smjeni” (kasa način) po lokalu
-- ---------------------------------------------------------------------------

-- {venue_id: kasa_mode} za sve lokale; vendor_overview ostaje isti.
create function public.vendor_kasa_modes()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_vendor();
  return coalesce((select jsonb_object_agg(v.id, v.kasa_mode) from public.venues v), '{}'::jsonb);
end;
$$;

create function public.vendor_set_kasa_mode(p_venue_id uuid, p_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_vendor();
  update public.venues v set kasa_mode = coalesce(p_on, false) where v.id = p_venue_id;
  if not found then
    raise exception 'Lokal ne postoji' using errcode = 'P0002';
  end if;
end;
$$;

revoke execute on function public.vendor_kasa_modes() from public, anon;
revoke execute on function public.vendor_set_kasa_mode(uuid, boolean) from public, anon;
grant execute on function public.vendor_kasa_modes() to authenticated;
grant execute on function public.vendor_set_kasa_mode(uuid, boolean) to authenticated;
