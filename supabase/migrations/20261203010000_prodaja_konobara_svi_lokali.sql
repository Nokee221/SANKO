-- Prodaja po konobaru i u lokalu sa jednim konobarom u smjeni: gazda vidi šta je
-- konobar prodao, po artiklu, broj narudžbi i prosječnu narudžbu.
--
-- Do sada je admin_shift_workers vraćao samo smjene lokala sa više konobara. Sada
-- vraća i svaku smjenu u kojoj su kucane narudžbe. Lokal koji ne kuca narudžbe
-- (samo obračun) i dalje ne dobija ništa. Funkciju poziva samo nova aplikacija
-- gazde, pa se kod Mira ništa ne mijenja.

create or replace function public.admin_shift_workers(p_shift_ids uuid[])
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
      and (exists (select 1 from public.shift_members m where m.shift_id = s.id)
        or exists (select 1 from public.venues v where v.id = s.venue_id and v.kasa_mode)
        or exists (
          select 1 from public.orders o
          where o.venue_id = s.venue_id
            and o.created_at >= s.opened_at
            and (s.closed_at is null or o.created_at <= s.closed_at)))
  ), '{}'::jsonb);
end;
$$;
