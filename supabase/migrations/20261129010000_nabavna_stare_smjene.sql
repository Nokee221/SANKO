-- Nabavna cijena upisana naknadno važi i za ranije smjene koje je nisu imale, da obračun,
-- izvještaj i prosjek pokažu zaradu i za dane prije nego što je gazda upisao nabavne cijene.
-- Smjena koja je već imala nabavnu cijenu je zadržava: poskupljenje ne mijenja staru zaradu.

create or replace function private.items_cost_to_open_shift()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Otvorena smjena uvijek dobija novu nabavnu cijenu.
  update public.shift_lines l set cost = new.cost
  from public.shifts s
  where s.id = l.shift_id and s.closed_at is null and l.item_id = new.id;
  -- Zaključena smjena samo ako je nije imala.
  if new.cost is not null then
    update public.shift_lines l set cost = new.cost
    from public.shifts s
    where s.id = l.shift_id and s.closed_at is not null
      and l.item_id = new.id and l.cost is null;
  end if;
  return new;
end;
$$;

-- Artikli koji već imaju nabavnu cijenu: dopuni zaključene smjene bez nje.
update public.shift_lines l set cost = i.cost
from public.items i
where i.id = l.item_id and i.cost is not null and l.cost is null;
