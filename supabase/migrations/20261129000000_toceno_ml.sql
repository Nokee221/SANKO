-- Točeno piće (rakija, viski, točeno pivo...) u mililitrima. Računa se kao kafa u
-- gramima: zaliha je u mililitrima, konobar upisuje prodane porcije, a svaka porcija
-- skida svoju količinu (npr. 0,03 l = 30 ml). Nabavna cijena je za 1 l, kao za kafu 1 kg,
-- pa obračun, zarada i statistika ostaju isti; jedinica služi za prikaz i unos.
--
-- Flaša (ili bure) je veličina pakovanja u mililitrima, npr. 700 za flašu od 0,7 l.
-- Sa njom konobar prima robu na flaše, a u ulaz se upisuju mililitri.
--
-- Jedinica i flaša se kopiraju u stavku smjene, kao gramaža i cijena. Jedinica se ne
-- mijenja poslije, a promjena flaše važi i za smjenu koja je još otvorena.

alter table public.items
  add column unit text not null default 'g' check (unit in ('g', 'ml')),
  add column pack integer check (pack > 0);
alter table public.shift_lines
  add column unit text not null default 'g' check (unit in ('g', 'ml')),
  add column pack integer check (pack > 0);

grant update (pack) on public.items to authenticated;

-- Stavka smjene dobija gramažu, nabavnu cijenu, jedinicu i flašu artikla.
create or replace function private.shift_lines_before_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  select i.portion, i.cost, i.unit, i.pack
  into new.portion, new.cost, new.unit, new.pack
  from public.items i where i.id = new.item_id;
  new.portion := coalesce(new.portion, 1);
  new.unit := coalesce(new.unit, 'g');
  return new;
end;
$$;

-- Promjena flaše važi i za smjenu koja je još otvorena; zaključene ostaju kakve su.
create function private.items_pack_to_open_shift()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.shift_lines l set pack = new.pack
  from public.shifts s
  where s.id = l.shift_id and s.closed_at is null and l.item_id = new.id;
  return new;
end;
$$;

create trigger items_pack_to_open_shift
  after update of pack on public.items
  for each row when (old.pack is distinct from new.pack)
  execute function private.items_pack_to_open_shift();

-- Statistika po artiklu sa jedinicom, da prosjek pokaže ulaz u gramima ili mililitrima.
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
        'unit', l.unit,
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
