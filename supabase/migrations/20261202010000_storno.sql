-- Storno narudžbe: konobar koji je pogrešno ukucao narudžbu je stornira sa razlogom.
-- Stornirana narudžba ne ulazi u prodano (roba se vraća na stanje), nestaje sa šanka,
-- a gazda u obračunu vidi svako storno: ko, kada, zašto i koliko.
--
-- Samo dodaje: prazne kolone, nova polja u narudžbi i funkciju cancel_order. Šank i
-- prodano iz narudžbi preskaču stornirane narudžbe; narudžbe koje stara aplikacija
-- pravi nikad nisu stornirane, pa za nju sve ostaje isto.

alter table public.orders
  add column cancelled_at timestamptz,
  add column cancelled_by uuid references public.workers (id) on delete set null,
  add column cancelled_by_name text,
  add column cancel_reason text;

-- Narudžba za telefon nosi i storno.
create or replace function private.order_json(p_order public.orders)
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
          'price', l.price, 'qty', l.qty)
        order by l.sort_order, l.item_name, l.variant)
      from public.order_lines l
      where l.order_id = p_order.id
    ), '[]'::jsonb)
  );
$$;

-- Konobar stornira svoju narudžbu iz smjene koja je u toku. Narudžbu iz zaključene
-- smjene ispravlja gazda ispravkom obračuna. Ponovljeno storno samo vraća narudžbu.
create function public.cancel_order(p_token text, p_order_id uuid, p_reason text)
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
  if v_order.worker_id is distinct from v_session.worker_id then
    raise exception 'Stornirati može samo konobar koji je narudžbu kucao.' using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'Upišite razlog storna.' using errcode = 'P0001';
  end if;
  if length(v_reason) > 200 then
    raise exception 'Razlog je predug.' using errcode = 'P0001';
  end if;
  if not exists (
    select 1 from public.shifts s
    where s.venue_id = v_order.venue_id and s.closed_at is null
      and s.opened_at <= v_order.created_at
  ) then
    raise exception 'Smjena te narudžbe je zaključena. Storno sada može uraditi samo gazda ispravkom obračuna.'
      using errcode = 'P0001';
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

revoke execute on function public.cancel_order(text, uuid, text) from public;
grant execute on function public.cancel_order(text, uuid, text) to anon, authenticated;

-- Šank ne vidi stornirane narudžbe; konobar u „Moje” vidi i njih, označene.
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
begin
  select * into v_venue from public.venues v where v.id = v_session.venue_id;
  if p_mine then
    return coalesce((
      select jsonb_agg(private.order_json(o) order by o.created_at desc)
      from public.orders o
      where o.venue_id = v_venue.id
        and o.worker_id = v_session.worker_id
        and o.business_date = (now() at time zone v_venue.timezone)::date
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

-- Prodano iz narudžbi bez storniranih.
create or replace function public.shift_ordered(p_token text, p_shift_id uuid)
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
  -- {item_id: količina}; kafa sa izborom (duža, sa mlijekom) je isti artikal.
  return coalesce((
    select jsonb_object_agg(t.item_id, t.qty)
    from (
      select l.item_id, sum(l.qty)::integer as qty
      from public.orders o
      join public.order_lines l on l.order_id = o.id
      where o.venue_id = v_shift.venue_id
        and o.cancelled_at is null
        and o.created_at >= v_shift.opened_at
        and (v_shift.closed_at is null or o.created_at <= v_shift.closed_at)
      group by l.item_id
    ) t
  ), '{}'::jsonb);
end;
$$;

-- Stornirana narudžba se ne preuzima.
create or replace function public.claim_order(p_token text, p_order_id uuid, p_claim boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_order public.orders;
  v_name text;
begin
  select * into v_order from public.orders o
  where o.id = p_order_id and o.venue_id = v_session.venue_id
  for update;
  if not found then
    raise exception 'Narudžba ne postoji.' using errcode = 'P0002';
  end if;

  if p_claim then
    if v_order.cancelled_at is not null then
      raise exception 'Narudžba je stornirana.' using errcode = 'P0001';
    end if;
    if v_order.done_at is not null then
      raise exception 'Narudžba je već gotova.' using errcode = 'P0001';
    end if;
    if v_order.claimed_by is not null and v_order.claimed_by <> v_session.worker_id then
      raise exception 'Narudžbu već sprema %.', v_order.claimed_by_name using errcode = 'P0001';
    end if;
    select w.name into v_name from public.workers w where w.id = v_session.worker_id;
    update public.orders o
    set claimed_by = v_session.worker_id,
        claimed_by_name = v_name,
        claimed_at = coalesce(o.claimed_at, now())
    where o.id = v_order.id
    returning * into v_order;
  elsif v_order.claimed_by = v_session.worker_id then
    update public.orders o
    set claimed_by = null, claimed_by_name = null, claimed_at = null
    where o.id = v_order.id
    returning * into v_order;
  end if;

  return private.order_json(v_order);
end;
$$;
