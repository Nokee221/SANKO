-- Ispravke iz izvještaja ručnog testiranja grane nacin-rada (07.12.2026.), treći dio.
--
-- Bug 14: broj narudžbe se računao po kalendarskom danu, pa je poslije ponoći šank imao
--         dvije „Narudžba 1”. Sada narudžba dok je smjena otvorena dobija dan te smjene
--         (business_date smjene), pa brojevi idu dalje do kraja smjene. Jedinstvenost
--         (lokal, dan, broj) ostaje ista. Statistika konobara (po danu) narudžbu poslije
--         ponoći sada broji u dan smjene, isto kao obračun.
--
-- Bug 9 na serveru: waiter_orders sa p_mine (stara „Moje narudžbe”, i u a963945) dok je
--         smjena otvorena vraća narudžbe konobara od početka te smjene, a ne od ponoći.
--         Bez otvorene smjene: od danas, kao prije. Šank (p_mine = false) ostaje isti.
--
-- Bug 11: nova funkcija bar_cancelled: šank pita koje su narudžbe stornirane od zadnje
--         provjere, da šanker dobije poruku sa razlogom. Samo čita; a963945 je ne zove.
--
-- Mire (a963945): brojevi narudžbi i „Moje narudžbe” se ponašaju bolje u smjeni koja pređe
-- ponoć (namjerna promjena); ostalo isto. Funkcije se zamjenjuju ili su nove, pa se skripta
-- može pokrenuti ponovo.

-- ---------------------------------------------------------------------------
-- Bug 14: broj narudžbe po danu smjene
-- ---------------------------------------------------------------------------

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

  -- Bug 14: narudžba dobija dan otvorene smjene, pa brojevi idu dalje i poslije ponoći
  -- (ne kreću opet od 1 dok smjena traje). Bez otvorene smjene: današnji dan, kao prije.
  select s.business_date into v_date from public.shifts s
  where s.venue_id = v_venue.id and s.closed_at is null;
  if v_date is null then
    v_date := (now() at time zone v_venue.timezone)::date;
  end if;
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

-- ---------------------------------------------------------------------------
-- Bug 9: „Moje narudžbe” po smjeni i na serveru
-- ---------------------------------------------------------------------------

create or replace function public.waiter_orders(p_token text, p_mine boolean)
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
begin
  select * into v_venue from public.venues v where v.id = v_session.venue_id;
  if p_mine then
    select * into v_shift from public.shifts s
    where s.venue_id = v_venue.id and s.closed_at is null;
    return coalesce((
      select jsonb_agg(private.order_json(o) order by o.created_at desc)
      from public.orders o
      where o.venue_id = v_venue.id
        and o.worker_id = v_session.worker_id
        and case when v_shift.id is null
          then o.business_date = (now() at time zone v_venue.timezone)::date
          else o.created_at >= v_shift.opened_at end
    ), '[]'::jsonb);
  end if;
  return coalesce((
    select jsonb_agg(private.order_json(o) order by o.created_at)
    from public.orders o
    where o.venue_id = v_venue.id
      and o.done_at is null
      and o.cancelled_at is null
      and o.created_at > now() - interval '1 day'
  ), '[]'::jsonb);
end;
$$;

-- ---------------------------------------------------------------------------
-- Bug 11: šank saznaje za storno
-- ---------------------------------------------------------------------------

-- Narudžbe stornirane poslije p_since (zadnjih dan), najstarije prve.
create or replace function public.bar_cancelled(p_token text, p_since timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
begin
  return coalesce((
    select jsonb_agg(private.order_json(o) order by o.cancelled_at)
    from public.orders o
    where o.venue_id = v_session.venue_id
      and o.cancelled_at > greatest(coalesce(p_since, now()), now() - interval '1 day')
  ), '[]'::jsonb);
end;
$$;
revoke execute on function public.bar_cancelled(text, timestamptz) from public;
grant execute on function public.bar_cancelled(text, timestamptz) to anon, authenticated;
