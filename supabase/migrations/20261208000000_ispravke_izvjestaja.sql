-- Ispravke iz izvještaja ručnog testiranja grane nacin-rada (07.–08.12.2026.).
--
-- Bug 1: u načinu rada kasa narudžba poslana kad nema otvorene smjene (npr. gazda ili
--        šef je upravo zaključio smjenu, a konobar još kuca) nije ulazila ni u jednu
--        smjenu: ni pare ni roba se nisu brojale. Sada je server odbija (SK021).
--        Red smjene se zaključava (for share), pa narudžba i zaključenje u istom
--        trenutku ne mogu proći oboje.
--        Način rada obracun ostaje kao prije: tamo se roba broji na kraju smjene.
--        Važi i za Mireta (a963945, kasa): narudžba poslije zaključenja javi poruku
--        servera umjesto da se izgubi; konobar započne novu smjenu.
--
-- Bug 2: konobar je mogao stornirati narudžbu koju je šank već završio (poslužena,
--        naplaćena). Sada poslije „Gotovo” stornira samo šef otvorene smjene (u lokalu
--        sa jednim konobarom to je taj konobar); gazda takvo storno vidi kao storno
--        poslije posluživanja (done_at ostaje upisan). Šef smjene sada može stornirati
--        i narudžbu drugog konobara iz svoje smjene. Ademova a963945 nema storno, pa
--        se kod Mira ništa ne mijenja.
--
-- Funkcije se samo zamjenjuju (create or replace), dozvole ostaju. Može se pokrenuti
-- ponovo.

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

  -- Način rada kasa: narudžba pripada otvorenoj smjeni; bez nje se ne prima (bug 1).
  -- for share čeka zaključenje koje je u toku i tada ga vidi.
  if v_venue.work_mode = 'kasa' then
    select * into v_shift from public.shifts s
    where s.venue_id = v_venue.id and s.closed_at is null
    for share;
    if not found then
      raise exception 'Smjena je zaključena, narudžba nije primljena. Započnite novu smjenu, pa pošaljite narudžbu ponovo.'
        using errcode = 'SK021';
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

  return private.order_json(v_order);
end;
$$;

-- Storno: svoju narudžbu iz smjene u toku dok je šank nije završio; šef otvorene
-- smjene bilo koju narudžbu svoje smjene, i poslije „Gotovo” (bug 2). Narudžbu iz
-- zaključene smjene ispravlja gazda ispravkom obračuna. Ponovljeno storno samo vraća
-- narudžbu.
create or replace function public.cancel_order(p_token text, p_order_id uuid, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_order public.orders;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
  v_name text;
  v_shift public.shifts;
  v_chief boolean;
begin
  select * into v_order from public.orders o
  where o.id = p_order_id and o.venue_id = v_session.venue_id
  for update;
  if not found then
    raise exception 'Narudžba ne postoji.' using errcode = 'P0002';
  end if;
  if v_order.cancelled_at is not null then
    return private.order_json(v_order);
  end if;

  select * into v_shift from public.shifts s
  where s.venue_id = v_order.venue_id and s.closed_at is null
    and s.opened_at <= v_order.created_at;
  if not found then
    raise exception 'Smjena te narudžbe je zaključena. Storno sada može uraditi samo gazda ispravkom obračuna.'
      using errcode = 'P0001';
  end if;
  v_chief := v_shift.worker_id = v_session.worker_id;

  if v_order.worker_id is distinct from v_session.worker_id and not v_chief then
    raise exception 'Stornirati može samo konobar koji je narudžbu kucao ili šef smjene.'
      using errcode = '42501';
  end if;
  if v_order.done_at is not null and not v_chief then
    raise exception 'Narudžba je već poslužena. Stornirati je može samo šef smjene.'
      using errcode = 'P0001';
  end if;
  if v_reason is null then
    raise exception 'Upišite razlog storna.' using errcode = 'P0001';
  end if;
  if length(v_reason) > 200 then
    raise exception 'Razlog je predug.' using errcode = 'P0001';
  end if;

  select w.name into v_name from public.workers w where w.id = v_session.worker_id;
  update public.orders o
  set cancelled_at = now(),
      cancelled_by = v_session.worker_id,
      cancelled_by_name = v_name,
      cancel_reason = v_reason
  where o.id = v_order.id
  returning * into v_order;
  return private.order_json(v_order);
end;
$$;
