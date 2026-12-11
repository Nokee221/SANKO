-- Kuhinja: jela i namirnice (grana kuhinja, 09.12.2026.)
--
-- Jelo je artikal koji konobar kuca (npr. ĆEVAPI 10). Nema svoje stanje i ne ulazi u
-- stavke smjene. Namirnica je zaliha kuhinje (meso u gramima, lepinje na komad). Ne
-- prodaje se i ne broji svaku smjenu: prodano jelo je skida po normativu (recipe_lines),
-- a server joj sam računa ostatak u smjeni. Gazda povremeno prebroji namirnice
-- (ispravka smjene) i vidi razliku.
--
-- Lokal sa uključenom kuhinjom (venues.kitchen_mode, uključuje prodavac) dobija jela u
-- meniju konobara, a iznos kuhinje u smjeni se računa iz kucanih jela umjesto da ga
-- konobar upisuje. Lokal bez kuhinje radi kao prije.
--
-- Stara aplikacija ne zna vrste „jelo” i „namirnica”. Kuhinja se zato uključuje tek
-- kad su svi uređaji lokala na novoj verziji; prije toga gazda ih ne može ni dodati.
--
-- Može se pokrenuti ponovo.

alter type public.item_kind add value if not exists 'jelo';
alter type public.item_kind add value if not exists 'namirnica';

-- Namirnica može biti i na komad (lepinja, jaje).
alter table public.items drop constraint if exists items_unit_check;
alter table public.items
  add constraint items_unit_check check (unit in ('g', 'ml', 'kom'));
alter table public.shift_lines drop constraint if exists shift_lines_unit_check;
alter table public.shift_lines
  add constraint shift_lines_unit_check check (unit in ('g', 'ml', 'kom'));

alter table public.venues
  add column if not exists kitchen_mode boolean not null default false;

-- ---------------------------------------------------------------------------
-- Normativ: koliko koje namirnice ide u jedno jelo (u jedinici namirnice).
-- ---------------------------------------------------------------------------

create table if not exists public.recipe_lines (
  dish_id uuid not null references public.items (id) on delete cascade,
  ingredient_id uuid not null references public.items (id) on delete cascade,
  venue_id uuid not null references public.venues (id) on delete cascade,
  qty integer not null check (qty > 0),
  primary key (dish_id, ingredient_id)
);
create index if not exists recipe_lines_ingredient_idx on public.recipe_lines (ingredient_id);

alter table public.recipe_lines enable row level security;

drop policy if exists recipe_lines_select on public.recipe_lines;
create policy recipe_lines_select on public.recipe_lines
  for select to authenticated using (private.is_venue_admin(venue_id));
drop policy if exists recipe_lines_insert on public.recipe_lines;
create policy recipe_lines_insert on public.recipe_lines
  for insert to authenticated with check (private.is_venue_admin(venue_id));
drop policy if exists recipe_lines_update on public.recipe_lines;
create policy recipe_lines_update on public.recipe_lines
  for update to authenticated
  using (private.is_venue_admin(venue_id)) with check (private.is_venue_admin(venue_id));
drop policy if exists recipe_lines_delete on public.recipe_lines;
create policy recipe_lines_delete on public.recipe_lines
  for delete to authenticated using (private.is_venue_admin(venue_id));

grant select, insert, update, delete on public.recipe_lines to authenticated;

-- ---------------------------------------------------------------------------
-- Jelo nema stanje, pa ne ulazi u stavke smjene (ni pri otvaranju, ni kad se doda
-- usred smjene). Ostalo je kao u 20261129000000_toceno_ml.sql.
-- ---------------------------------------------------------------------------

create or replace function private.shift_lines_before_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.kind::text = 'jelo' then
    return null;
  end if;
  select i.portion, i.cost, i.unit, i.pack
  into new.portion, new.cost, new.unit, new.pack
  from public.items i where i.id = new.item_id;
  new.portion := coalesce(new.portion, 1);
  new.unit := coalesce(new.unit, 'g');
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Ostatak namirnica u smjeni: početno + zaključeni ulazi − potrošeno po normativu
-- za nestornirana jela kucana od otvaranja smjene do [p_until]. Ne ide ispod nule.
-- ---------------------------------------------------------------------------

create or replace function private.fill_ingredients(p_shift_id uuid, p_until timestamptz)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.shift_lines sl
  set closing_qty = greatest(0,
    sl.opening_qty
    + coalesce((
        select sum(rl.qty)
        from public.receipt_lines rl
        join public.receipts r on r.id = rl.receipt_id
        where r.shift_id = sl.shift_id and r.closed_at is not null
          and rl.item_id = sl.item_id), 0)
    - coalesce((
        select sum(ol.qty * rc.qty)
        from public.orders o
        join public.order_lines ol on ol.order_id = o.id
        join public.recipe_lines rc
          on rc.dish_id = ol.item_id and rc.ingredient_id = sl.item_id
        where o.venue_id = sl.venue_id and o.cancelled_at is null
          and o.created_at >= s.opened_at and o.created_at <= p_until), 0))
  from public.shifts s
  where s.id = sl.shift_id and sl.shift_id = p_shift_id and sl.kind::text = 'namirnica';
end;
$$;

-- Iznos kuhinje: kucana nestornirana jela u vremenu smjene.
create or replace function private.kitchen_amount(
  p_venue_id uuid, p_from timestamptz, p_until timestamptz)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(sum(ol.price * ol.qty), 0)::integer
  from public.orders o
  join public.order_lines ol on ol.order_id = o.id
  join public.items i on i.id = ol.item_id
  where o.venue_id = p_venue_id and o.cancelled_at is null
    and i.kind::text = 'jelo'
    and o.created_at >= p_from and o.created_at <= p_until;
$$;

-- ---------------------------------------------------------------------------
-- sync_shift: kao u 20261024000000_ispravke_sinhronizacije.sql, plus:
--  * telefon ne šalje ostatak namirnica; server ga računa po normativu,
--  * lokal sa kuhinjom dobija iznos kuhinje iz kucanih jela.
-- ---------------------------------------------------------------------------

create or replace function public.sync_shift(p_token text, p_shift jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_id uuid := (p_shift ->> 'id')::uuid;
  v_closed_at timestamptz := (p_shift ->> 'closed_at')::timestamptz;
  v_receipts jsonb := coalesce(p_shift -> 'receipts', '[]'::jsonb);
  v_shift public.shifts;
  v_missing text;
  v_kitchen_mode boolean;
begin
  select * into v_shift from public.shifts s where s.id = v_id for update;
  if not found or v_shift.worker_id <> v_session.worker_id then
    raise exception 'Smjena ne postoji ili nije vaša' using errcode = '42501';
  end if;
  if v_shift.closed_at is not null and v_shift.closed_by_admin then
    raise exception 'Smjenu je zaključio gazda. Unosi koji tada nisu bili poslani nisu uračunati.'
      using errcode = 'SK001';
  end if;
  if v_shift.device_id is not null and v_shift.device_id <> v_session.device_id then
    raise exception 'Ova smjena je nastavljena na drugom telefonu.' using errcode = 'SK002';
  end if;
  -- Ponovljeno slanje već zaključene smjene (npr. odgovor se izgubio) ne mijenja ništa.
  if v_shift.closed_at is not null then
    return;
  end if;

  delete from public.receipts r where r.shift_id = v_id;
  insert into public.receipts (id, shift_id, venue_id, created_at, closed_at)
  select (r ->> 'id')::uuid, v_id, v_shift.venue_id,
    (r ->> 'created_at')::timestamptz, (r ->> 'closed_at')::timestamptz
  from jsonb_array_elements(v_receipts) r;

  -- Spajanje sa stavkama smjene odbacuje artikle koji joj ne pripadaju.
  insert into public.receipt_lines (receipt_id, item_id, venue_id, qty)
  select (r ->> 'id')::uuid, sl.item_id, v_shift.venue_id, (l ->> 'qty')::integer
  from jsonb_array_elements(v_receipts) r
  cross join lateral jsonb_array_elements(coalesce(r -> 'lines', '[]'::jsonb)) l
  join public.shift_lines sl on sl.shift_id = v_id and sl.item_id = (l ->> 'item_id')::uuid;

  delete from public.expenses e where e.shift_id = v_id;
  insert into public.expenses (id, shift_id, venue_id, description, amount, created_at)
  select (e ->> 'id')::uuid, v_id, v_shift.venue_id, e ->> 'description',
    (e ->> 'amount')::integer, (e ->> 'created_at')::timestamptz
  from jsonb_array_elements(coalesce(p_shift -> 'expenses', '[]'::jsonb)) e;

  update public.shift_lines sl
  set closing_qty = (
    select c.closing_qty
    from jsonb_to_recordset(coalesce(p_shift -> 'counts', '[]'::jsonb))
      as c (item_id uuid, closing_qty integer)
    where c.item_id = sl.item_id
    limit 1
  )
  where sl.shift_id = v_id and sl.kind::text <> 'namirnica';

  perform private.fill_ingredients(v_id, coalesce(least(v_closed_at, now()), now()));

  if v_closed_at is not null then
    select string_agg(sl.item_name, ', ' order by sl.sort_order) into v_missing
    from public.shift_lines sl where sl.shift_id = v_id and sl.closing_qty is null;
    if v_missing is not null then
      raise exception 'Nije uneseno stanje za: %. Unesite ga i ponovo zaključite smjenu.', v_missing
        using errcode = 'SK003';
    end if;
    if exists (
      select 1 from public.receipts r
      join public.receipt_lines rl on rl.receipt_id = r.id
      where r.shift_id = v_id and r.closed_at is null
    ) then
      raise exception 'Postoji ULAZ koji nije zaključen.' using errcode = 'P0001';
    end if;
  end if;

  select v.kitchen_mode into v_kitchen_mode from public.venues v where v.id = v_shift.venue_id;

  update public.shifts s
  -- least() preskače null, pa bi bez provjere otvorena smjena bila zaključena.
  set closed_at = case when v_closed_at is not null then least(v_closed_at, now()) end,
      kitchen = case
        when v_kitchen_mode then private.kitchen_amount(
          v_shift.venue_id, v_shift.opened_at, coalesce(least(v_closed_at, now()), now()))
        else (p_shift ->> 'kitchen')::integer end,
      cash = (p_shift ->> 'cash')::integer,
      card = (p_shift ->> 'card')::integer,
      updated_at = now()
  where s.id = v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- admin_close_shift: kao u 20261022000000_kafa_grami.sql, plus namirnice i kuhinja.
-- ---------------------------------------------------------------------------

create or replace function public.admin_close_shift(p_shift_id uuid, p_counts jsonb, p_handover jsonb default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_shift public.shifts;
  v_kitchen_mode boolean;
begin
  select * into v_shift from public.shifts s where s.id = p_shift_id for update;
  if not found or not private.is_venue_admin(v_shift.venue_id) then
    raise exception 'Smjena ne postoji ili nemate pristup' using errcode = '42501';
  end if;
  if v_shift.closed_at is not null then
    return;
  end if;

  update public.shift_lines sl
  set closing_qty = c.closing_qty
  from jsonb_to_recordset(coalesce(p_counts, '[]'::jsonb)) as c (item_id uuid, closing_qty integer)
  where sl.shift_id = p_shift_id and sl.item_id = c.item_id and sl.kind::text <> 'namirnica';

  perform private.fill_ingredients(p_shift_id, now());

  if exists (
    select 1 from public.shift_lines sl where sl.shift_id = p_shift_id and sl.closing_qty is null
  ) then
    raise exception 'Nije uneseno stanje za sve artikle.' using errcode = 'P0001';
  end if;

  delete from public.receipts r where r.shift_id = p_shift_id and r.closed_at is null;

  select v.kitchen_mode into v_kitchen_mode from public.venues v where v.id = v_shift.venue_id;

  update public.shifts s
  set closed_at = now(), closed_by_admin = true, updated_at = now(),
      kitchen = case
        when v_kitchen_mode then private.kitchen_amount(v_shift.venue_id, v_shift.opened_at, now())
        else (p_handover ->> 'kitchen')::integer end,
      cash = (p_handover ->> 'cash')::integer,
      card = (p_handover ->> 'card')::integer
  where s.id = p_shift_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Meni konobara: namirnice nikad, jela samo kad lokal ima kuhinju.
-- Kao u 20261021000000_narudzbe.sql.
-- ---------------------------------------------------------------------------

create or replace function public.waiter_menu(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_kitchen boolean;
begin
  select v.kitchen_mode into v_kitchen from public.venues v where v.id = v_session.venue_id;
  return jsonb_build_object(
    'items', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'id', i.id, 'name', i.name, 'kind', i.kind, 'price', i.price,
          'sort_order', i.sort_order, 'image_id', i.image_id)
        order by i.sort_order, i.name)
      from public.items i
      where i.venue_id = v_session.venue_id and i.active
        and i.kind::text <> 'namirnica'
        and (v_kitchen or i.kind::text <> 'jelo')
    ), '[]'::jsonb),
    'tables', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name) order by t.sort_order, t.name)
      from public.venue_tables t
      where t.venue_id = v_session.venue_id and t.active
    ), '[]'::jsonb)
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Trenutna zaliha: kao u 20261018000000_current_stock.sql, plus namirnice, kojima se
-- u otvorenoj smjeni oduzima potrošeno po normativu.
-- ---------------------------------------------------------------------------

create or replace function public.admin_current_stock(p_venue_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.is_venue_admin(p_venue_id) then
    raise exception 'Nemate pristup ovom lokalu' using errcode = '42501';
  end if;

  return coalesce((
    select jsonb_agg(
      jsonb_build_object('item_id', i.id, 'name', i.name, 'sort_order', i.sort_order, 'stock', st.stock)
      order by i.sort_order)
    from public.items i
    cross join lateral (
      select
        coalesce(
          (select l.closing_qty
           from public.shift_lines l
           join public.shifts s on s.id = l.shift_id
           where l.item_id = i.id and s.closed_at is not null
           order by s.opened_at desc
           limit 1),
          i.initial_qty)
        + coalesce(
          (select sum(rl.qty)
           from public.receipt_lines rl
           join public.receipts r on r.id = rl.receipt_id
           join public.shifts s on s.id = r.shift_id
           where rl.item_id = i.id and s.closed_at is null and r.closed_at is not null),
          0)::integer
        - case when i.kind::text = 'namirnica' then coalesce(
          (select sum(ol.qty * rc.qty)
           from public.shifts s
           join public.orders o on o.venue_id = s.venue_id and o.created_at >= s.opened_at
           join public.order_lines ol on ol.order_id = o.id
           join public.recipe_lines rc on rc.dish_id = ol.item_id and rc.ingredient_id = i.id
           where s.venue_id = i.venue_id and s.closed_at is null and o.cancelled_at is null),
          0)::integer else 0 end as stock
    ) st
    where i.venue_id = p_venue_id and i.active and i.kind::text in ('stock', 'namirnica')
  ), '[]'::jsonb);
end;
$$;

-- ---------------------------------------------------------------------------
-- Prodavac uključuje kuhinju lokalu (kao „Više konobara u smjeni”).
-- ---------------------------------------------------------------------------

create or replace function public.vendor_kitchen_modes()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_vendor();
  return coalesce((select jsonb_object_agg(v.id, v.kitchen_mode) from public.venues v), '{}'::jsonb);
end;
$$;

create or replace function public.vendor_set_kitchen_mode(p_venue_id uuid, p_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_vendor();
  if not exists (select 1 from public.venues v where v.id = p_venue_id) then
    raise exception 'Lokal ne postoji' using errcode = 'P0002';
  end if;
  if exists (
    select 1 from public.venues v
    where v.id = p_venue_id and v.kitchen_mode <> coalesce(p_on, false)
      and exists (select 1 from public.shifts s where s.venue_id = v.id and s.closed_at is null)
  ) then
    raise exception 'Lokal ima otvorenu smjenu. Kuhinja se uključuje kad se smjena zaključi.'
      using errcode = 'P0001';
  end if;
  update public.venues v set kitchen_mode = coalesce(p_on, false) where v.id = p_venue_id;
end;
$$;

revoke execute on function public.vendor_kitchen_modes() from public, anon;
revoke execute on function public.vendor_set_kitchen_mode(uuid, boolean) from public, anon;
grant execute on function public.vendor_kitchen_modes() to authenticated;
grant execute on function public.vendor_set_kitchen_mode(uuid, boolean) to authenticated;
