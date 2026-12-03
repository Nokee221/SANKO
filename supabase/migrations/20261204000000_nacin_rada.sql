-- Način rada lokala, bira se pri otvaranju kafića (panel superadmina):
--  obracun  stara verzija: narudžba ide samo na šank i ne dira stanje; na kraju smjene
--           šef smjene (ili konobar kad je sam) prebroji robu i upiše koliko je ostalo.
--  kasa     narudžba odmah skida robu sa stanja (server ne pušta narudžbu bez robe);
--           na kraju smjene stanje je već popunjeno, šef ga samo pregleda i preda pare.
-- Više konobara u smjeni (venues.kasa_mode) je odvojena postavka i radi u oba načina.
--
-- Zadano je obracun, pa Mire i svi postojeći lokali rade kao do sada. Lokali koji su
-- već imali uključen kasa_mode (samo na DEV) dobijaju kasa način, da rade kao prije.
-- place_order radi isto za lokal u načinu obracun bez kasa_mode (Mire): provjera
-- stanja se nikad ne radi, kao ni do sada.

alter table public.venues add column work_mode text not null default 'obracun'
  check (work_mode in ('obracun', 'kasa'));
update public.venues set work_mode = 'kasa' where kasa_mode;

-- ---------------------------------------------------------------------------
-- Stanje i provjera stanja pri narudžbi idu po načinu rada, ne po više konobara
-- ---------------------------------------------------------------------------

create or replace function public.waiter_stock(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_shift public.shifts;
begin
  if not exists (
    select 1 from public.venues v where v.id = v_session.venue_id and v.work_mode = 'kasa'
  ) then
    return '{}'::jsonb;
  end if;
  select * into v_shift from public.shifts s
  where s.venue_id = v_session.venue_id and s.closed_at is null;
  if not found then
    return '{}'::jsonb;
  end if;
  return coalesce((
    select jsonb_object_agg(p.item_id, greatest(p.portions_left, 0))
    from private.shift_portions_left(v_shift.id) p
  ), '{}'::jsonb);
end;
$$;

create or replace function public.place_order(p_token text, p_order jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_id uuid := (p_order ->> 'id')::uuid;
  v_table_id uuid := nullif(p_order ->> 'table_id', '')::uuid;
  v_note text := nullif(trim(coalesce(p_order ->> 'note', '')), '');
  v_lines jsonb := coalesce(p_order -> 'lines', '[]'::jsonb);
  v_venue public.venues;
  v_worker public.workers;
  v_table public.venue_tables;
  v_date date;
  v_order public.orders;
  v_line jsonb;
  v_item public.items;
  v_qty integer;
  v_variant text;
  v_shift public.shifts;
  v_short text;
begin
  select * into v_order from public.orders o where o.id = v_id;
  if found then
    if v_order.venue_id <> v_session.venue_id then
      raise exception 'Narudžba ne pripada ovom lokalu.' using errcode = '42501';
    end if;
    return private.order_json(v_order);
  end if;

  -- Zaključavanje reda lokala daje redne brojeve bez preklapanja.
  select * into v_venue from public.venues v where v.id = v_session.venue_id for update;
  if not private.venue_is_paid(v_venue) then
    raise exception 'Pretplata za ovaj lokal je istekla.' using errcode = 'P0001';
  end if;
  select * into v_worker from public.workers w where w.id = v_session.worker_id;
  if jsonb_typeof(v_lines) <> 'array' or jsonb_array_length(v_lines) = 0 then
    raise exception 'Narudžba je prazna.' using errcode = 'P0001';
  end if;
  if v_note is not null and length(v_note) > 200 then
    raise exception 'Napomena je preduga.' using errcode = 'P0001';
  end if;
  if v_table_id is not null then
    select * into v_table from public.venue_tables t
    where t.id = v_table_id and t.venue_id = v_venue.id and t.active;
    if not found then
      raise exception 'Taj sto više ne postoji. Osvježite stolove.' using errcode = 'P0001';
    end if;
  end if;

  v_date := (now() at time zone v_venue.timezone)::date;
  insert into public.orders (
    id, venue_id, business_date, number, worker_id, worker_name, table_id, table_name, note)
  values (
    v_id, v_venue.id, v_date,
    coalesce((select max(o.number) from public.orders o
              where o.venue_id = v_venue.id and o.business_date = v_date), 0) + 1,
    v_worker.id, v_worker.name, v_table.id, v_table.name, v_note)
  returning * into v_order;

  for v_line in select * from jsonb_array_elements(v_lines) loop
    v_qty := (v_line ->> 'qty')::integer;
    v_variant := left(trim(coalesce(v_line ->> 'variant', '')), 120);
    if v_qty is null or v_qty <= 0 or v_qty > 999 then
      raise exception 'Neispravna količina u narudžbi.' using errcode = 'P0001';
    end if;
    select * into v_item from public.items i
    where i.id = (v_line ->> 'item_id')::uuid and i.venue_id = v_venue.id and i.active;
    if not found then
      raise exception 'Artikal više ne postoji. Osvježite artikle.' using errcode = 'P0001';
    end if;
    insert into public.order_lines (order_id, item_id, variant, item_name, price, qty, sort_order)
    values (v_order.id, v_item.id, v_variant, v_item.name, v_item.price, v_qty, v_item.sort_order)
    on conflict (order_id, item_id, variant) do update
      set qty = public.order_lines.qty + excluded.qty;
  end loop;

  -- Način rada kasa: stanje smjene, sa ovom narudžbom, ne smije pasti ispod nule.
  if v_venue.work_mode = 'kasa' then
    select * into v_shift from public.shifts s
    where s.venue_id = v_venue.id and s.closed_at is null;
    if found then
      select string_agg(
          p.item_name || ' (još ' || greatest(
            p.portions_left + (
              select sum(ol.qty) from public.order_lines ol
              where ol.order_id = v_order.id and ol.item_id = p.item_id), 0) || ')',
          ', ' order by p.item_name)
      into v_short
      from private.shift_portions_left(v_shift.id) p
      where p.units_left < 0
        and exists (
          select 1 from public.order_lines ol
          where ol.order_id = v_order.id and ol.item_id = p.item_id);
      if v_short is not null then
        raise exception 'Nema dovoljno na stanju: %.', v_short using errcode = 'SK020';
      end if;
    end if;
  end if;

  return private.order_json(v_order);
end;
$$;

-- ---------------------------------------------------------------------------
-- Telefon zna način rada lokala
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
      'has_bar', v_bar, 'work_mode', v_venue.work_mode, 'shift', null, 'chief', false, 'member', null);
  end if;
  select * into v_member from public.shift_members m
  where m.shift_id = v_shift.id and m.worker_id = v_session.worker_id;
  return jsonb_build_object(
    'kasa_mode', v_venue.kasa_mode,
    'can_lead', v_lead,
    'has_bar', v_bar, 'work_mode', v_venue.work_mode,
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
-- Panel superadmina: način rada po lokalu
-- ---------------------------------------------------------------------------

-- {venue_id: work_mode} za sve lokale.
create function public.vendor_work_modes()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_vendor();
  return coalesce((select jsonb_object_agg(v.id, v.work_mode) from public.venues v), '{}'::jsonb);
end;
$$;

-- Mijenja način rada lokala; ne dok je smjena otvorena, da se jedna smjena ne
-- računa na dva načina.
create function public.vendor_set_work_mode(p_venue_id uuid, p_mode text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_vendor();
  if p_mode is null or p_mode not in ('obracun', 'kasa') then
    raise exception 'Nepoznat način rada' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.venues v where v.id = p_venue_id) then
    raise exception 'Lokal ne postoji' using errcode = 'P0002';
  end if;
  if exists (
    select 1 from public.venues v
    where v.id = p_venue_id and v.work_mode <> p_mode
      and exists (select 1 from public.shifts s where s.venue_id = v.id and s.closed_at is null)
  ) then
    raise exception 'Lokal ima otvorenu smjenu. Način rada se mijenja kad se smjena zaključi.'
      using errcode = 'P0001';
  end if;
  update public.venues v set work_mode = p_mode where v.id = p_venue_id;
end;
$$;

revoke execute on function public.vendor_work_modes() from public, anon;
revoke execute on function public.vendor_set_work_mode(uuid, text) from public, anon;
grant execute on function public.vendor_work_modes() to authenticated;
grant execute on function public.vendor_set_work_mode(uuid, text) to authenticated;
