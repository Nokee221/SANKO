-- Statistika jednog konobara za gazdu (Radnici → klik na konobara): prodaja iz
-- narudžbi u periodu, broj narudžbi i smjena, storna, prodaja po danu i po satu,
-- artikli i udio u prodaji lokala.
--
-- Samo nova funkcija koju poziva nova aplikacija gazde; kod Mira se ništa ne mijenja.

create function public.admin_worker_stats(p_worker_id uuid, p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_worker public.workers;
  v_tz text;
begin
  select * into v_worker from public.workers w where w.id = p_worker_id;
  if not found or not private.is_venue_admin(v_worker.venue_id) then
    raise exception 'Nemate pristup ovom radniku' using errcode = '42501';
  end if;
  select v.timezone into v_tz from public.venues v where v.id = v_worker.venue_id;

  return (
    with o as (
      select o.id, o.business_date, o.created_at, o.cancelled_at,
        (select coalesce(sum(l.qty * l.price), 0) from public.order_lines l
         where l.order_id = o.id)::integer as total
      from public.orders o
      where o.venue_id = v_worker.venue_id
        and o.worker_id = p_worker_id
        and o.business_date between p_from and p_to
    ),
    sold as (select * from o where o.cancelled_at is null)
    select jsonb_build_object(
      'sold', (select coalesce(sum(total), 0) from sold),
      'orders', (select count(*) from sold),
      'cancelled', (select count(*) from o where o.cancelled_at is not null),
      'cancelled_amount', (select coalesce(sum(total), 0) from o where o.cancelled_at is not null),
      'venue_sold', (
        select coalesce(sum(l.qty * l.price), 0)
        from public.orders x
        join public.order_lines l on l.order_id = x.id
        where x.venue_id = v_worker.venue_id
          and x.cancelled_at is null
          and x.business_date between p_from and p_to),
      'shifts', (
        select count(*) from public.shifts s
        where s.venue_id = v_worker.venue_id
          and s.business_date between p_from and p_to
          and (s.worker_id = p_worker_id or exists (
            select 1 from public.shift_members m
            where m.shift_id = s.id and m.worker_id = p_worker_id))),
      'days', (
        select coalesce(jsonb_agg(jsonb_build_object(
          'date', d.business_date, 'sold', d.sold, 'orders', d.orders)
          order by d.business_date), '[]'::jsonb)
        from (
          select business_date, sum(total)::integer as sold, count(*)::integer as orders
          from sold group by business_date) d),
      'hours', (
        select coalesce(jsonb_agg(jsonb_build_object(
          'hour', h.hour, 'sold', h.sold, 'orders', h.orders) order by h.hour), '[]'::jsonb)
        from (
          select extract(hour from created_at at time zone v_tz)::integer as hour,
            sum(total)::integer as sold, count(*)::integer as orders
          from sold group by 1) h),
      'items', (
        select coalesce(jsonb_agg(jsonb_build_object(
          'item_id', x.item_id, 'item_name', x.item_name, 'qty', x.qty, 'amount', x.amount)
          order by x.qty desc, x.item_name), '[]'::jsonb)
        from (
          select l.item_id, max(l.item_name) as item_name,
            sum(l.qty)::integer as qty, sum(l.qty * l.price)::integer as amount
          from sold
          join public.order_lines l on l.order_id = sold.id
          group by l.item_id) x)
    )
  );
end;
$$;
revoke execute on function public.admin_worker_stats(uuid, date, date) from public, anon;
grant execute on function public.admin_worker_stats(uuid, date, date) to authenticated;
