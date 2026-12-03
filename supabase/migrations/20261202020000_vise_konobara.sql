-- Kasa način lokala: više konobara u jednoj smjeni i provjera stanja na serveru.
--
-- Sve novo radi samo kad je lokalu uključen venues.kasa_mode (zadano isključeno).
-- Lokal sa isključenim kasa načinom (npr. lokal na staroj aplikaciji) radi tačno
-- kao prije: ista pravila smjene, narudžbe bez provjere stanja.
--
-- Više konobara: smjenu otvara i zaključuje šef smjene (kao do sada). Ostali konobari
-- se pridruže njegovoj smjeni, kucaju narudžbe i na kraju predaju svoj pazar
-- (gotovina, kartice) šefu. Gazda u obračunu vidi red za svakog konobara.
--
-- Provjera stanja: narudžba koja traži više nego što je ostalo u smjeni se odbija.
-- Narudžbe istog lokala se obrađuju jedna po jedna (zaključan red lokala), pa dva
-- konobara ne mogu u istom trenutku prodati istu zadnju kolu.

alter table public.venues add column kasa_mode boolean not null default false;

-- Konobar koji se pridružio smjeni šefa, sa svojom predajom.
create table public.shift_members (
  shift_id uuid not null references public.shifts (id) on delete cascade,
  worker_id uuid not null references public.workers (id),
  venue_id uuid not null references public.venues (id) on delete cascade,
  worker_name text not null,
  joined_at timestamptz not null default now(),
  cash integer check (cash >= 0),
  card integer check (card >= 0),
  handed_at timestamptz,
  primary key (shift_id, worker_id)
);
create index shift_members_worker_idx on public.shift_members (worker_id);

alter table public.shift_members enable row level security;
create policy shift_members_select on public.shift_members
  for select to authenticated using (private.is_venue_admin(venue_id));
revoke all on public.shift_members from anon, authenticated;
grant select on public.shift_members to authenticated;

-- ---------------------------------------------------------------------------
-- Stanje smjene u toku
-- ---------------------------------------------------------------------------

-- Koliko je porcija svakog artikla ostalo u smjeni: početno + primljeno − naručeno
-- (bez storna), kroz porciju. Isto kao STANJE na telefonu šefa.
create function private.shift_portions_left(p_shift_id uuid)
returns table (item_id uuid, item_name text, units_left integer, portions_left integer)
language sql
stable
security definer
set search_path = ''
as $$
  select l.item_id, l.item_name,
    (l.opening_qty + r.received - o.ordered * l.portion)::integer,
    floor((l.opening_qty + r.received - o.ordered * l.portion)::numeric / l.portion)::integer
  from public.shift_lines l
  join public.shifts s on s.id = l.shift_id
  cross join lateral (
    select coalesce(sum(rl.qty), 0) as received
    from public.receipt_lines rl
    join public.receipts rc on rc.id = rl.receipt_id
    where rc.shift_id = s.id and rc.closed_at is not null and rl.item_id = l.item_id
  ) r
  cross join lateral (
    select coalesce(sum(ol.qty), 0) as ordered
    from public.orders od
    join public.order_lines ol on ol.order_id = od.id
    where od.venue_id = s.venue_id
      and od.cancelled_at is null
      and od.created_at >= s.opened_at
      and (s.closed_at is null or od.created_at <= s.closed_at)
      and ol.item_id = l.item_id
  ) o
  where l.shift_id = p_shift_id;
$$;
revoke execute on function private.shift_portions_left(uuid) from public, anon, authenticated;

-- Stanje za telefone u kasa načinu: {item_id: koliko porcija je ostalo}. Prazno kad
-- lokal nije u kasa načinu ili nema otvorene smjene; tada telefon ne provjerava.
create function public.waiter_stock(p_token text)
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
    select 1 from public.venues v where v.id = v_session.venue_id and v.kasa_mode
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
revoke execute on function public.waiter_stock(text) from public;
grant execute on function public.waiter_stock(text) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Narudžba sa provjerom stanja (samo kasa način)
-- ---------------------------------------------------------------------------

-- Isto kao do sada; jedino u kasa načinu, poslije upisa stavki, provjeri da nijedan
-- artikal iz narudžbe nije otišao ispod nule. Ako jeste, cijela narudžba se poništi.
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

  -- Kasa način: stanje smjene, sa ovom narudžbom, ne smije pasti ispod nule.
  if v_venue.kasa_mode then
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
-- Više konobara u smjeni
-- ---------------------------------------------------------------------------

-- Smjena lokala kako je vidi konobar: ko je vodi, je li on šef ili se pridružio, i
-- njegova predaja. {kasa_mode, shift: {id, worker_name, opened_at} | null,
-- chief: bool, member: {joined_at, cash, card, handed_at} | null}
create function public.venue_shift(p_token text)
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
begin
  select * into v_venue from public.venues v where v.id = v_session.venue_id;
  select * into v_shift from public.shifts s
  where s.venue_id = v_venue.id and s.closed_at is null;
  if not found then
    return jsonb_build_object('kasa_mode', v_venue.kasa_mode, 'shift', null,
      'chief', false, 'member', null);
  end if;
  select * into v_member from public.shift_members m
  where m.shift_id = v_shift.id and m.worker_id = v_session.worker_id;
  return jsonb_build_object(
    'kasa_mode', v_venue.kasa_mode,
    'shift', jsonb_build_object(
      'id', v_shift.id, 'worker_name', v_shift.worker_name, 'opened_at', v_shift.opened_at),
    'chief', v_shift.worker_id = v_session.worker_id,
    'member', case when v_member.shift_id is null then null else jsonb_build_object(
      'joined_at', v_member.joined_at, 'cash', v_member.cash, 'card', v_member.card,
      'handed_at', v_member.handed_at) end
  );
end;
$$;

-- Konobar se pridružuje smjeni koju vodi šef. Ponovljeno pridruživanje ne mijenja ništa.
create function public.join_shift(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_venue public.venues;
  v_shift public.shifts;
  v_worker public.workers;
begin
  select * into v_venue from public.venues v where v.id = v_session.venue_id;
  if not v_venue.kasa_mode then
    raise exception 'Ovaj lokal radi sa jednim konobarom u smjeni.' using errcode = 'P0001';
  end if;
  if not private.venue_is_paid(v_venue) then
    raise exception 'Pretplata za ovaj lokal je istekla.' using errcode = 'P0001';
  end if;
  select * into v_shift from public.shifts s
  where s.venue_id = v_venue.id and s.closed_at is null;
  if not found then
    raise exception 'Nema otvorene smjene. Šef smjene je prvo otvara.' using errcode = 'P0002';
  end if;
  if v_shift.worker_id = v_session.worker_id then
    return public.venue_shift(p_token);
  end if;
  select * into v_worker from public.workers w where w.id = v_session.worker_id;
  insert into public.shift_members (shift_id, worker_id, venue_id, worker_name)
  values (v_shift.id, v_worker.id, v_venue.id, v_worker.name)
  on conflict (shift_id, worker_id) do nothing;
  return public.venue_shift(p_token);
end;
$$;

-- Konobar predaje svoj pazar šefu: gotovina i kartice u feninzima. Može ponoviti
-- (ispravka) dok traje smjena i još dan poslije, ako je šef već zaključio.
create function public.member_handover(p_token text, p_shift_id uuid, p_cash integer, p_card integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_shift public.shifts;
begin
  if p_cash is null or p_cash < 0 or coalesce(p_card, 0) < 0 then
    raise exception 'Neispravan iznos.' using errcode = 'P0001';
  end if;
  select * into v_shift from public.shifts s
  where s.id = p_shift_id and s.venue_id = v_session.venue_id;
  if not found then
    raise exception 'Smjena ne postoji.' using errcode = 'P0002';
  end if;
  if v_shift.closed_at is not null and v_shift.closed_at < now() - interval '1 day' then
    raise exception 'Smjena je zaključena prije više od dan. Predaju sada upisuje gazda.'
      using errcode = 'P0001';
  end if;
  update public.shift_members m
  set cash = p_cash, card = coalesce(p_card, 0), handed_at = now()
  where m.shift_id = v_shift.id and m.worker_id = v_session.worker_id;
  if not found then
    raise exception 'Niste u ovoj smjeni.' using errcode = '42501';
  end if;
end;
$$;

-- Narudžbe konobara u smjeni lokala (otvorenoj, ili datoj), najnovije prve; za
-- „Moja prodaja” i predaju. Za razliku od „danas”, smjena može preći ponoć.
create function public.my_shift_orders(p_token text, p_shift_id uuid)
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
  select * into v_shift from public.shifts s
  where s.id = p_shift_id and s.venue_id = v_session.venue_id;
  if not found then
    raise exception 'Smjena ne postoji.' using errcode = 'P0002';
  end if;
  return coalesce((
    select jsonb_agg(private.order_json(o) order by o.created_at desc)
    from public.orders o
    where o.venue_id = v_shift.venue_id
      and o.worker_id = v_session.worker_id
      and o.created_at >= v_shift.opened_at
      and (v_shift.closed_at is null or o.created_at <= v_shift.closed_at)
  ), '[]'::jsonb);
end;
$$;

-- Šef smjene vidi konobare u svojoj smjeni: ko je predao, koliko je prodao.
create function public.shift_members_status(p_token text, p_shift_id uuid)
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
  select * into v_shift from public.shifts s
  where s.id = p_shift_id and s.venue_id = v_session.venue_id;
  if not found then
    raise exception 'Smjena ne postoji.' using errcode = 'P0002';
  end if;
  return private.shift_workers_json(v_shift);
end;
$$;

-- Prodaja konobara u smjeni iz narudžbi, bez storna, u feninzima.
create function private.worker_sold(p_shift public.shifts, p_worker_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(l.qty * l.price), 0)::integer
  from public.orders o
  join public.order_lines l on l.order_id = o.id
  where o.venue_id = p_shift.venue_id
    and o.worker_id = p_worker_id
    and o.cancelled_at is null
    and o.created_at >= p_shift.opened_at
    and (p_shift.closed_at is null or o.created_at <= p_shift.closed_at);
$$;

-- Konobari smjene sa prodajom iz narudžbi: šef pa ostali po redu pridruživanja.
-- {worker_name, chief, sold, cash, card, handed_at}; sold je zbir narudžbi bez storna.
create function private.shift_workers_json(p_shift public.shifts)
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
      'cash', null, 'card', null, 'handed_at', null) as j
    union all
    select 1, m.joined_at, jsonb_build_object(
      'worker_id', m.worker_id, 'worker_name', m.worker_name, 'chief', false,
      'sold', private.worker_sold(p_shift, m.worker_id),
      'cash', m.cash, 'card', m.card, 'handed_at', m.handed_at)
    from public.shift_members m
    where m.shift_id = p_shift.id
  ) w;
$$;


-- Gazda: konobari svake smjene sa prodajom i predajom. {shift_id: [...]}
create function public.admin_shift_workers(p_shift_ids uuid[])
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
      and exists (select 1 from public.shift_members m where m.shift_id = s.id)
  ), '{}'::jsonb);
end;
$$;

revoke execute on function private.shift_workers_json(public.shifts) from public, anon, authenticated;
revoke execute on function private.worker_sold(public.shifts, uuid) from public, anon, authenticated;
revoke execute on function public.venue_shift(text) from public;
revoke execute on function public.join_shift(text) from public;
revoke execute on function public.member_handover(text, uuid, integer, integer) from public;
revoke execute on function public.my_shift_orders(text, uuid) from public;
revoke execute on function public.shift_members_status(text, uuid) from public;
revoke execute on function public.admin_shift_workers(uuid[]) from public, anon;
grant execute on function public.venue_shift(text) to anon, authenticated;
grant execute on function public.join_shift(text) to anon, authenticated;
grant execute on function public.member_handover(text, uuid, integer, integer) to anon, authenticated;
grant execute on function public.my_shift_orders(text, uuid) to anon, authenticated;
grant execute on function public.shift_members_status(text, uuid) to anon, authenticated;
grant execute on function public.admin_shift_workers(uuid[]) to authenticated;
