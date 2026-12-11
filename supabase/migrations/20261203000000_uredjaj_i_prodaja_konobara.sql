-- Kasa način, dopune:
--  1. Radnik koji je u otvorenoj smjeni ne može se prijaviti na drugom uređaju dok je
--     prijavljen na prvom. Odjava sa uređaja briše prijavu na serveru; gazda može
--     odjaviti radnika sa svih uređaja (npr. kad mu se telefon pokvari).
--  2. Konobar u smjeni bez šanka: telefon zna ima li lokal šankera.
--  3. Gazda vidi šta je koji konobar prodao, po artiklu, i broj narudžbi.
--
-- Prijava radi kao prije u lokalima bez kasa načina (Mire); ostalo su nove funkcije
-- i nova polja u odgovorima koje stara aplikacija ne čita.

-- ---------------------------------------------------------------------------
-- 1. Jedan uređaj po radniku u smjeni
-- ---------------------------------------------------------------------------

-- Radnik vodi otvorenu smjenu lokala, ili je u njoj i još je nije završio.
create function private.worker_in_open_shift(p_venue_id uuid, p_worker_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.shifts s
    where s.venue_id = p_venue_id and s.closed_at is null
      and (s.worker_id = p_worker_id or exists (
        select 1 from public.shift_members m
        where m.shift_id = s.id and m.worker_id = p_worker_id and m.finished_at is null)));
$$;
revoke execute on function private.worker_in_open_shift(uuid, uuid) from public, anon, authenticated;

-- Okidač prije upisa prijave, pa waiter_login ostaje isti. Greška poništava cijelu
-- prijavu, pa uređaj zadržava prijavu koju je imao.
create function private.worker_sessions_before_insert_single()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.venues v where v.id = new.venue_id and v.kasa_mode) then
    return new;
  end if;
  if not private.worker_in_open_shift(new.venue_id, new.worker_id) then
    return new;
  end if;
  if exists (
    select 1 from private.worker_sessions s
    where s.worker_id = new.worker_id and s.device_id <> new.device_id
  ) then
    raise exception 'Već ste prijavljeni u ovoj smjeni na drugom uređaju. Odjavite se tamo, '
      'ili neka gazda u Radnicima klikne „Odjavi sa uređaja”.'
      using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger worker_sessions_before_insert_single
  before insert on private.worker_sessions
  for each row execute function private.worker_sessions_before_insert_single();

-- Odjava sa uređaja: briše prijavu ovog uređaja. Bez greške i kad je već nema.
create function public.waiter_logout(p_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from private.worker_sessions s
  where s.token_hash = private.token_hash(coalesce(p_token, ''));
$$;
revoke execute on function public.waiter_logout(text) from public;
grant execute on function public.waiter_logout(text) to anon, authenticated;

-- Gazda odjavljuje radnika sa svih uređaja. Vraća broj odjavljenih uređaja.
create function public.admin_worker_logout(p_worker_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_worker public.workers;
  v_count integer;
begin
  select * into v_worker from public.workers w where w.id = p_worker_id;
  if not found or not private.is_venue_admin(v_worker.venue_id) then
    raise exception 'Nemate pristup ovom radniku' using errcode = '42501';
  end if;
  delete from private.worker_sessions s where s.worker_id = p_worker_id;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;
revoke execute on function public.admin_worker_logout(uuid) from public, anon;
grant execute on function public.admin_worker_logout(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Ima li lokal šankera: bez njega konobar sam označava narudžbe kao gotove
-- ---------------------------------------------------------------------------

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
  v_bar boolean;
begin
  select * into v_venue from public.venues v where v.id = v_session.venue_id;
  v_bar := exists (
    select 1 from public.workers w
    where w.venue_id = v_venue.id and w.active and w.role = 'sank');
  select * into v_shift from public.shifts s
  where s.venue_id = v_venue.id and s.closed_at is null;
  if not found then
    return jsonb_build_object('kasa_mode', v_venue.kasa_mode, 'can_lead', v_lead,
      'has_bar', v_bar, 'shift', null, 'chief', false, 'member', null);
  end if;
  select * into v_member from public.shift_members m
  where m.shift_id = v_shift.id and m.worker_id = v_session.worker_id;
  return jsonb_build_object(
    'kasa_mode', v_venue.kasa_mode,
    'can_lead', v_lead,
    'has_bar', v_bar,
    'shift', jsonb_build_object(
      'id', v_shift.id, 'worker_name', v_shift.worker_name, 'opened_at', v_shift.opened_at,
      'seq', v_shift.seq, 'stand_in', v_shift.stand_in),
    'chief', v_shift.worker_id = v_session.worker_id,
    'member', case when v_member.shift_id is null then null else jsonb_build_object(
      'joined_at', v_member.joined_at, 'finished_at', v_member.finished_at) end
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Prodaja po konobaru i artiklu
-- ---------------------------------------------------------------------------

-- Šta je konobar prodao u smjeni, po artiklu: [{item_id, item_name, qty, amount}],
-- bez storna, najprodavaniji prvi.
create function private.worker_items(p_shift public.shifts, p_worker_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'item_id', x.item_id, 'item_name', x.item_name, 'qty', x.qty, 'amount', x.amount)
    order by x.qty desc, x.item_name), '[]'::jsonb)
  from (
    select l.item_id, max(l.item_name) as item_name,
      sum(l.qty)::integer as qty, sum(l.qty * l.price)::integer as amount
    from public.orders o
    join public.order_lines l on l.order_id = o.id
    where o.venue_id = p_shift.venue_id
      and o.worker_id = p_worker_id
      and o.cancelled_at is null
      and o.created_at >= p_shift.opened_at
      and (p_shift.closed_at is null or o.created_at <= p_shift.closed_at)
    group by l.item_id
  ) x;
$$;

-- Broj narudžbi konobara u smjeni, bez storna.
create function private.worker_order_count(p_shift public.shifts, p_worker_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer
  from public.orders o
  where o.venue_id = p_shift.venue_id
    and o.worker_id = p_worker_id
    and o.cancelled_at is null
    and o.created_at >= p_shift.opened_at
    and (p_shift.closed_at is null or o.created_at <= p_shift.closed_at);
$$;

revoke execute on function private.worker_items(public.shifts, uuid) from public, anon, authenticated;
revoke execute on function private.worker_order_count(public.shifts, uuid) from public, anon, authenticated;

-- Konobari smjene sa prodajom, brojem narudžbi i artiklima.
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
      'orders', private.worker_order_count(p_shift, p_shift.worker_id),
      'items', private.worker_items(p_shift, p_shift.worker_id),
      'finished_at', null) as j
    union all
    select 1, m.joined_at, jsonb_build_object(
      'worker_id', m.worker_id, 'worker_name', m.worker_name, 'chief', false,
      'sold', private.worker_sold(p_shift, m.worker_id),
      'orders', private.worker_order_count(p_shift, m.worker_id),
      'items', private.worker_items(p_shift, m.worker_id),
      'finished_at', m.finished_at)
    from public.shift_members m
    where m.shift_id = p_shift.id
  ) w;
$$;

-- Gazda: konobari svake smjene lokala sa više konobara, i kad je šef bio sam.
create or replace function public.admin_shift_workers(p_shift_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  return coalesce((
    select jsonb_object_agg(s.id, private.shift_workers_json(s))
    from public.shifts s
    where s.id = any(p_shift_ids)
      and private.is_venue_admin(s.venue_id)
      and (exists (select 1 from public.shift_members m where m.shift_id = s.id)
        or exists (select 1 from public.venues v where v.id = s.venue_id and v.kasa_mode))
  ), '{}'::jsonb);
end;
$$;
