-- Dodaj na stanje za artikal koji još nema zaključenu smjenu, npr. artikal koji je gazda
-- dodao usred smjene. Količina se sabira sa početnim stanjem artikla i sa početnim
-- stanjem smjene u toku; telefon novo stanje preuzme pri osvježavanju.
-- Artikal sa zaključenom smjenom dobija robu preko ispravke zadnje zaključene smjene
-- (admin_correct_shift), pa ova funkcija za njega javlja grešku.

create or replace function public.admin_add_opening_stock(p_item_id uuid, p_qty integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item public.items;
begin
  select * into v_item from public.items i where i.id = p_item_id for update;
  if not found or not private.is_venue_admin(v_item.venue_id) then
    raise exception 'Artikal ne postoji ili nemate pristup' using errcode = '42501';
  end if;
  if p_qty is null or p_qty <= 0 then
    raise exception 'Količina mora biti veća od nule.' using errcode = 'P0001';
  end if;
  if exists (
    select 1 from public.shift_lines l
    join public.shifts s on s.id = l.shift_id
    where l.item_id = p_item_id and s.closed_at is not null
  ) then
    raise exception 'Artikal već ima zaključenu smjenu; osvježite stranicu i pokušajte ponovo.'
      using errcode = 'P0001';
  end if;

  update public.items i set initial_qty = i.initial_qty + p_qty where i.id = p_item_id;
  update public.shift_lines l set opening_qty = l.opening_qty + p_qty
  from public.shifts s
  where s.id = l.shift_id and s.closed_at is null and l.item_id = p_item_id;
  update public.shifts s set updated_at = now()
  where s.closed_at is null
    and exists (select 1 from public.shift_lines l where l.shift_id = s.id and l.item_id = p_item_id);
end;
$$;

revoke execute on function public.admin_add_opening_stock(uuid, integer) from public, anon;
grant execute on function public.admin_add_opening_stock(uuid, integer) to authenticated;

-- Supabase odmah vidi novu funkciju.
notify pgrst, 'reload schema';
