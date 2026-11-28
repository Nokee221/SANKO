-- Nabavna cijena artikla, da gazda vidi zaradu: prodano po prodajnoj minus prodano po nabavnoj.
-- Artikal na komad: nabavna cijena jednog komada. Kafa i nes (u gramima): cijena 1 kg,
-- pa porcija košta gramaža × cijena / 1000. Iznosi su u feninzima, kao prodajna cijena.
-- Bez nabavne cijene (null) artikal se ne računa u zaradu, a obračun javlja da je nema.
--
-- Nabavna cijena se kopira u stavku smjene kao prodajna, pa promjena ne mijenja zaključene
-- smjene. Telefon nabavnu cijenu nikad ne dobija.

alter table public.items add column cost integer check (cost >= 0);
alter table public.shift_lines add column cost integer check (cost >= 0);

grant update (cost) on public.items to authenticated;

-- Stavka smjene dobija gramažu i nabavnu cijenu artikla.
create or replace function private.shift_lines_before_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  select i.portion, i.cost into new.portion, new.cost from public.items i where i.id = new.item_id;
  new.portion := coalesce(new.portion, 1);
  return new;
end;
$$;

-- Promjena nabavne cijene važi i za smjenu koja je još otvorena; zaključene ostaju kakve su.
create function private.items_cost_to_open_shift()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.shift_lines l set cost = new.cost
  from public.shifts s
  where s.id = l.shift_id and s.closed_at is null and l.item_id = new.id;
  return new;
end;
$$;

create trigger items_cost_to_open_shift
  after update of cost on public.items
  for each row when (old.cost is distinct from new.cost)
  execute function private.items_cost_to_open_shift();

-- Smjena za telefon: bez nabavne cijene.
create or replace function private.shift_json(p_shift_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select to_jsonb(s) || jsonb_build_object(
    'shift_lines', coalesce((
      select jsonb_agg(
        (to_jsonb(l) - 'cost') || jsonb_build_object('image_id', i.image_id)
        order by l.sort_order, l.item_name)
      from public.shift_lines l
      join public.items i on i.id = l.item_id
      where l.shift_id = s.id), '[]'::jsonb),
    'receipts', coalesce((
      select jsonb_agg(
        to_jsonb(r) || jsonb_build_object('receipt_lines', coalesce((
          select jsonb_agg(to_jsonb(rl))
          from public.receipt_lines rl where rl.receipt_id = r.id), '[]'::jsonb))
        order by r.created_at)
      from public.receipts r where r.shift_id = s.id), '[]'::jsonb),
    'expenses', coalesce((
      select jsonb_agg(to_jsonb(e) order by e.created_at)
      from public.expenses e where e.shift_id = s.id), '[]'::jsonb)
  )
  from public.shifts s
  where s.id = p_shift_id;
$$;

-- Nabavna vrijednost prodanog u jednoj stavci, u feninzima; null bez nabavne cijene.
create function private.line_purchase(p_consumed integer, p_portion integer, p_kind text, p_cost integer)
returns bigint
language sql
immutable
set search_path = ''
as $$
  select case
    when p_cost is null then null
    when p_kind = 'counter' then round(p_consumed::numeric * p_portion * p_cost / 1000)::bigint
    else p_consumed::bigint * p_cost
  end;
$$;

-- Zbir smjene sa nabavnom vrijednošću prodanog.
create or replace function private.shift_summary(p_shift public.shifts)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'shift_id', p_shift.id,
    'business_date', p_shift.business_date,
    'seq', p_shift.seq,
    'worker_id', p_shift.worker_id,
    'worker_name', p_shift.worker_name,
    'opened_at', p_shift.opened_at,
    'closed_at', p_shift.closed_at,
    'closed_by_admin', p_shift.closed_by_admin,
    'sank', coalesce(sum(t.consumed * t.price), 0),
    -- Nabavna vrijednost prodanog i prodajna vrijednost artikala koji je imaju.
    'purchase', coalesce(sum(t.purchase), 0),
    'sank_with_cost', coalesce(sum(t.consumed * t.price) filter (where t.purchase is not null), 0),
    'missing_cost', count(*) filter (where t.purchase is null and t.consumed <> 0),
    'kitchen', p_shift.kitchen,
    'expenses', (select coalesce(sum(e.amount), 0) from public.expenses e where e.shift_id = p_shift.id),
    'cash', p_shift.cash,
    'card', p_shift.card,
    -- Prebrojano više nego što je moglo biti, i kad je višak manji od jedne porcije.
    'anomalies', coalesce(jsonb_agg(
      jsonb_build_object('item_name', t.item_name, 'expected', t.expected, 'counted', t.closing_qty)
      order by t.sort_order) filter (where t.closing_qty > t.expected), '[]'::jsonb)
  )
  from (
    select u.*, private.line_purchase(u.consumed, u.portion, u.kind, u.cost) as purchase
    from (
      select l.item_name, l.price, l.sort_order, l.closing_qty, l.portion, l.kind::text as kind,
        l.cost,
        l.opening_qty + r.received as expected,
        (l.opening_qty + r.received - l.closing_qty) / l.portion as consumed
      from public.shift_lines l
      cross join lateral (
        select coalesce(sum(rl.qty), 0)::integer as received
        from public.receipt_lines rl
        join public.receipts rc on rc.id = rl.receipt_id
        where rc.shift_id = p_shift.id and rc.closed_at is not null and rl.item_id = l.item_id
      ) r
      where l.shift_id = p_shift.id and l.closing_qty is not null
    ) u
  ) t;
$$;

-- Statistika po artiklu sa nabavnom cijenom i gramažom.
create or replace function public.admin_stat_lines(p_venue_id uuid, p_from date, p_to date)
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
  if p_to - p_from > 400 then
    raise exception 'Period može biti najviše godinu dana.' using errcode = '22023';
  end if;

  return coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'item_id', l.item_id,
        'item_name', l.item_name,
        'kind', l.kind,
        'price', l.price,
        'cost', l.cost,
        'portion', l.portion,
        'sort_order', l.sort_order,
        'business_date', s.business_date,
        'shift_id', s.id,
        'seq', s.seq,
        'worker_name', s.worker_name,
        'received', r.received,
        'consumed', (l.opening_qty + r.received - l.closing_qty) / l.portion
      )
      order by s.business_date, s.seq, l.sort_order
    )
    from public.shifts s
    join public.shift_lines l on l.shift_id = s.id
    cross join lateral (
      select coalesce(sum(rl.qty), 0)::integer as received
      from public.receipt_lines rl
      join public.receipts rc on rc.id = rl.receipt_id
      where rc.shift_id = s.id and rc.closed_at is not null and rl.item_id = l.item_id
    ) r
    where s.venue_id = p_venue_id
      and s.closed_at is not null
      and s.business_date between p_from and p_to
  ), '[]'::jsonb);
end;
$$;
