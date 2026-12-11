-- Kuhinja, drugi dio: uloga kuhar i ekran kuhinje (grana kuhinja, vidi KUHINJA_PLAN.md).
--
-- Kad lokal ima uključenu kuhinju i bar jednog aktivnog kuhara, jela iz narudžbe idu
-- na ekran kuhinje, a pića na šank. Bez kuhara sve ide na šank, kao do sada.
-- Šank i kuhinja svako završava svoj dio; narudžba je gotova (done_at) kad su oba
-- dijela gotova. Lokal bez kuhinje (Mire) radi potpuno isto kao prije: nijedna
-- stavka ne ide u kuhinju, pa šank odmah završava cijelu narudžbu.
-- Kuhar može označiti jelo sa „Nema danas”; konobar ga tog dana ne može kucati.
-- Može se pokrenuti ponovo.

-- ---------------------------------------------------------------------------
-- Uloga kuhar
-- ---------------------------------------------------------------------------

alter table public.workers drop constraint if exists workers_role_check;
alter table public.workers
  add constraint workers_role_check check (role in ('konobar', 'sank', 'kuhar'));

create or replace function public.admin_save_worker(
  p_venue_id uuid,
  p_name text,
  p_pin text default null,
  p_worker_id uuid default null,
  p_role text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid := p_worker_id;
begin
  if not private.is_venue_admin(p_venue_id) then
    raise exception 'Nemate pristup ovom lokalu' using errcode = '42501';
  end if;
  if length(trim(coalesce(p_name, ''))) = 0 then
    raise exception 'Unesite ime radnika.' using errcode = 'P0001';
  end if;
  if p_role is not null and p_role not in ('konobar', 'sank', 'kuhar') then
    raise exception 'Nepoznata uloga radnika.' using errcode = 'P0001';
  end if;
  -- Kuhar postoji samo u lokalu sa uključenom kuhinjom (stara aplikacija ga ne zna).
  if p_role = 'kuhar' and not exists (
    select 1 from public.venues v where v.id = p_venue_id and v.kitchen_mode
  ) then
    raise exception 'Uloga kuhar je samo za lokal sa kuhinjom.' using errcode = 'P0001';
  end if;
  if p_pin is null and v_id is null then
    raise exception 'Unesite PIN.' using errcode = 'P0001';
  end if;
  if p_pin is not null then
    if p_pin !~ '^\d{4}$' then
      raise exception 'PIN mora imati tačno 4 cifre.' using errcode = 'P0001';
    end if;
    if exists (
      select 1
      from public.workers w
      join private.worker_secrets s on s.worker_id = w.id
      where w.venue_id = p_venue_id
        and w.active
        and w.id is distinct from v_id
        and s.pin_hash = extensions.crypt(p_pin, s.pin_hash)
    ) then
      raise exception 'Taj PIN već koristi drugi radnik.' using errcode = 'P0001';
    end if;
  end if;

  if v_id is null then
    insert into public.workers (venue_id, name, role)
    values (p_venue_id, trim(p_name), coalesce(p_role, 'konobar'))
    returning id into v_id;
  else
    update public.workers w
    set name = trim(p_name), role = coalesce(p_role, w.role)
    where w.id = v_id and w.venue_id = p_venue_id and w.active;
    if not found then
      raise exception 'Radnik ne postoji.' using errcode = 'P0002';
    end if;
    -- Promjena uloge odjavljuje radnika, da telefon otvori pravi ekran.
    if p_role is not null then
      delete from private.worker_sessions s where s.worker_id = v_id;
    end if;
  end if;

  if p_pin is not null then
    insert into private.worker_secrets (worker_id, pin_hash)
    values (v_id, extensions.crypt(p_pin, extensions.gen_salt('bf')))
    on conflict (worker_id) do update set pin_hash = excluded.pin_hash;
    -- Novi PIN odjavljuje radnika sa svih telefona.
    delete from private.worker_sessions s where s.worker_id = v_id;
  end if;

  return v_id;
end;
$$;

revoke execute on function public.admin_save_worker(uuid, text, text, uuid, text) from public, anon;
grant execute on function public.admin_save_worker(uuid, text, text, uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Stavke za kuhinju i stanje narudžbe po mjestu
-- ---------------------------------------------------------------------------

-- Stavka ide u kuhinju; određuje se kad je narudžba kucana, da se stare narudžbe
-- ne premještaju kad se kuhar doda ili obriše.
alter table public.order_lines
  add column if not exists to_kitchen boolean not null default false;

-- Šank je završio svoj dio (pića); kuhinja svoj (jela).
alter table public.orders
  add column if not exists bar_done_at timestamptz,
  add column if not exists kitchen_done_at timestamptz,
  add column if not exists kitchen_done_by uuid references public.workers (id) on delete set null;

-- Jelo koje kuhinja danas nema; konobar ga tog dana ne može kucati.
alter table public.items
  add column if not exists sold_out_on date;

-- Lokal dijeli narudžbe na šank i kuhinju: kuhinja uključena i ima aktivnog kuhara.
create or replace function private.kitchen_routed(p_venue_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.venues v
    where v.id = p_venue_id and v.kitchen_mode
      and exists (
        select 1 from public.workers w
        where w.venue_id = v.id and w.active and w.role = 'kuhar'
      )
  );
$$;

create or replace function private.order_lines_before_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_venue uuid;
begin
  select o.venue_id into v_venue from public.orders o where o.id = new.order_id;
  new.to_kitchen := exists (
      select 1 from public.items i where i.id = new.item_id and i.kind = 'jelo'
    ) and private.kitchen_routed(v_venue);
  return new;
end;
$$;

drop trigger if exists order_lines_before_insert on public.order_lines;
create trigger order_lines_before_insert
  before insert on public.order_lines
  for each row execute function private.order_lines_before_insert();

-- Narudžba za telefon; p_kitchen: null sve stavke, true samo jela za kuhinju,
-- false samo ono što ide na šank.
create or replace function private.order_json_for(p_order public.orders, p_kitchen boolean)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', p_order.id,
    'number', p_order.number,
    'worker_id', p_order.worker_id,
    'worker_name', p_order.worker_name,
    'table_name', p_order.table_name,
    'note', p_order.note,
    'created_at', p_order.created_at,
    'done_at', p_order.done_at,
    'bar_done_at', p_order.bar_done_at,
    'kitchen_done_at', p_order.kitchen_done_at,
    'claimed_by', p_order.claimed_by,
    'claimed_by_name', p_order.claimed_by_name,
    'claimed_at', p_order.claimed_at,
    'cancelled_at', p_order.cancelled_at,
    'cancelled_by_name', p_order.cancelled_by_name,
    'cancel_reason', p_order.cancel_reason,
    'lines', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'item_id', l.item_id, 'name', l.item_name, 'variant', l.variant,
          'price', l.price, 'qty', l.qty, 'kitchen', l.to_kitchen)
        order by l.sort_order, l.item_name, l.variant)
      from public.order_lines l
      where l.order_id = p_order.id
        and (p_kitchen is null or l.to_kitchen = p_kitchen)
    ), '[]'::jsonb)
  );
$$;

create or replace function private.order_json(p_order public.orders)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select private.order_json_for(p_order, null);
$$;

revoke execute on function private.kitchen_routed(uuid) from public, anon, authenticated;
revoke execute on function private.order_json_for(public.orders, boolean) from public, anon, authenticated;
revoke execute on function private.order_json(public.orders) from public, anon, authenticated;

-- Šank: narudžbe koje imaju šta za šank, bez jela koja idu u kuhinju.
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
    select jsonb_agg(private.order_json_for(o, false) order by o.created_at)
    from public.orders o
    where o.venue_id = v_venue.id
      and o.done_at is null
      and o.bar_done_at is null
      and o.cancelled_at is null
      and o.created_at > now() - interval '1 day'
      and exists (
        select 1 from public.order_lines l
        where l.order_id = o.id and not l.to_kitchen
      )
  ), '[]'::jsonb);
end;
$$;

-- Šank (ili konobar bez šankera) završava pića; narudžba je gotova kad je gotova
-- i kuhinja. p_done = false vraća narudžbu ako je povučena greškom.
create or replace function public.set_order_done(p_token text, p_order_id uuid, p_done boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
begin
  update public.orders o
  set bar_done_at = case when p_done then coalesce(o.bar_done_at, now()) end,
      done_at = case
        when not p_done then null
        when o.kitchen_done_at is not null or not exists (
          select 1 from public.order_lines l where l.order_id = o.id and l.to_kitchen
        ) then coalesce(o.done_at, now())
      end,
      done_by = case when p_done then coalesce(o.done_by, v_session.worker_id) end
  where o.id = p_order_id and o.venue_id = v_session.venue_id;
  if not found then
    raise exception 'Narudžba ne postoji.' using errcode = 'P0002';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Ekran kuhinje
-- ---------------------------------------------------------------------------

-- Narudžbe sa jelima koja kuhinja još nije završila, najstarije prve; samo jela.
create or replace function public.kitchen_orders(p_token text)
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
    select jsonb_agg(private.order_json_for(o, true) order by o.created_at)
    from public.orders o
    where o.venue_id = v_session.venue_id
      and o.kitchen_done_at is null
      and o.cancelled_at is null
      and o.created_at > now() - interval '1 day'
      and exists (
        select 1 from public.order_lines l
        where l.order_id = o.id and l.to_kitchen
      )
  ), '[]'::jsonb);
end;
$$;

-- Kuhinja završava jela; narudžba je gotova kad je gotov i šank (ili šanka nema
-- u narudžbi). p_done = false vraća narudžbu u kuhinju.
create or replace function public.set_kitchen_done(p_token text, p_order_id uuid, p_done boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
begin
  update public.orders o
  set kitchen_done_at = case when p_done then coalesce(o.kitchen_done_at, now()) end,
      kitchen_done_by = case when p_done then coalesce(o.kitchen_done_by, v_session.worker_id) end,
      done_at = case
        when not p_done then null
        when o.bar_done_at is not null or not exists (
          select 1 from public.order_lines l where l.order_id = o.id and not l.to_kitchen
        ) then coalesce(o.done_at, now())
      end,
      done_by = case when p_done then coalesce(o.done_by, v_session.worker_id) end
  where o.id = p_order_id and o.venue_id = v_session.venue_id;
  if not found then
    raise exception 'Narudžba ne postoji.' using errcode = 'P0002';
  end if;
end;
$$;

-- Jela koja kuhinja danas nema (po danu lokala).
create or replace function public.sold_out_items(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_today date;
begin
  select (now() at time zone v.timezone)::date into v_today
  from public.venues v where v.id = v_session.venue_id;
  return coalesce((
    select jsonb_agg(i.id)
    from public.items i
    where i.venue_id = v_session.venue_id and i.sold_out_on = v_today
  ), '[]'::jsonb);
end;
$$;

-- Kuhar označava jelo sa „Nema danas” ili ga vraća.
create or replace function public.set_sold_out(p_token text, p_item_id uuid, p_sold_out boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
begin
  update public.items i
  set sold_out_on = case when p_sold_out
    then (select (now() at time zone v.timezone)::date
          from public.venues v where v.id = v_session.venue_id) end
  where i.id = p_item_id and i.venue_id = v_session.venue_id and i.kind = 'jelo';
  if not found then
    raise exception 'Jelo ne postoji.' using errcode = 'P0002';
  end if;
end;
$$;

revoke execute on function public.waiter_orders(text, boolean) from public;
revoke execute on function public.set_order_done(text, uuid, boolean) from public;
revoke execute on function public.kitchen_orders(text) from public;
revoke execute on function public.set_kitchen_done(text, uuid, boolean) from public;
revoke execute on function public.sold_out_items(text) from public;
revoke execute on function public.set_sold_out(text, uuid, boolean) from public;
grant execute on function public.waiter_orders(text, boolean) to anon, authenticated;
grant execute on function public.set_order_done(text, uuid, boolean) to anon, authenticated;
grant execute on function public.kitchen_orders(text) to anon, authenticated;
grant execute on function public.set_kitchen_done(text, uuid, boolean) to anon, authenticated;
grant execute on function public.sold_out_items(text) to anon, authenticated;
grant execute on function public.set_sold_out(text, uuid, boolean) to anon, authenticated;
