-- Read-only checks. Run on source and destination while writes are paused.
select 'products' as table_name, count(*) as rows from public.products
union all select 'movements', count(*) from public.movements
union all select 'location_products', count(*) from public.location_products
union all select 'location_movements', count(*) from public.location_movements
union all select 'auth.users', count(*) from auth.users
union all select 'auth.identities', count(*) from auth.identities
order by table_name;

select sum(opening) as opening, sum(received) as received,
       sum(shipped) as shipped, sum(opening + received - shipped) as available
from public.products;

select sum(storage) as storage, sum(clinic) as clinic from public.location_products;

select type, count(*) as rows, sum(quantity) as quantity
from public.movements group by type order by type;

select type, count(*) as rows, sum(quantity) as quantity
from public.location_movements group by type order by type;

select p.proname, pg_get_function_identity_arguments(p.oid) as arguments,
       pg_get_function_result(p.oid) as result, p.prosecdef as security_definer
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname in (
  'record_movement', 'delete_movement', 'reorder_products',
  'add_location_product', 'transfer_location_product', 'change_location_product',
  'add_location_stock', 'delete_location_movement'
) order by p.proname;
