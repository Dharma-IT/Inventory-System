-- Complete app schema. Run on the NEW project before importing data.
-- Preserves existing rows; no seed inserts, stock deletions, or usage overrides.
begin;


-- Source: supabase-schema.sql
create table if not exists public.products (
  id text primary key,
  name text not null,
  sku text not null unique,
  opening integer not null default 0 check (opening >= 0),
  received integer not null default 0 check (received >= 0),
  shipped integer not null default 0 check (shipped >= 0),
  weekly integer not null default 0 check (weekly >= 0),
  lead integer not null default 0 check (lead >= 0),
  created_at timestamptz not null default now()
);

create table if not exists public.movements (
  id uuid primary key default gen_random_uuid(),
  date date not null,
  product_id text not null references public.products(id) on delete cascade,
  type text not null check (type in ('Receipt', 'Shipment')),
  quantity integer not null check (quantity > 0),
  note text not null default '',
  created_at timestamptz not null default now()
);

alter table public.products enable row level security;
alter table public.movements enable row level security;

drop policy if exists "inventory products are readable" on public.products;
drop policy if exists "inventory products are insertable" on public.products;
drop policy if exists "inventory products are editable" on public.products;
drop policy if exists "inventory movements are readable" on public.movements;
drop policy if exists "inventory movements are insertable" on public.movements;

create policy "inventory products are readable" on public.products for select to authenticated using (true);
create policy "inventory products are insertable" on public.products for insert to authenticated with check (true);
create policy "inventory products are editable" on public.products for update to authenticated using (true) with check (true);
create policy "inventory movements are readable" on public.movements for select to authenticated using (true);
create policy "inventory movements are insertable" on public.movements for insert to authenticated with check (true);

create or replace function public.record_movement(
  p_product_id text,
  p_type text,
  p_quantity integer,
  p_date date,
  p_note text default ''
) returns public.movements
language plpgsql
security invoker
set search_path = public
as $$
declare
  saved public.movements;
  available integer;
begin
  if p_quantity <= 0 or p_type not in ('Receipt', 'Shipment') then
    raise exception 'Invalid movement';
  end if;

  select opening + received - shipped
  into available
  from public.products
  where id = p_product_id
  for update;

  if not found then
    raise exception 'Product not found';
  end if;

  if p_type = 'Shipment' and p_quantity > available then
    raise exception 'Insufficient stock: % available, % requested', available, p_quantity;
  end if;

  update public.products
  set received = received + case when p_type = 'Receipt' then p_quantity else 0 end,
      shipped = shipped + case when p_type = 'Shipment' then p_quantity else 0 end
  where id = p_product_id;

  insert into public.movements (product_id, type, quantity, date, note)
  values (p_product_id, p_type, p_quantity, p_date, coalesce(p_note, ''))
  returning * into saved;
  return saved;
end;
$$;

revoke execute on function public.record_movement(text, text, integer, date, text) from public, anon;

grant execute on function public.record_movement(text, text, integer, date, text) to authenticated;

-- Run once for existing installations before deploying the updated app.
alter table public.products add column if not exists position integer;
with ranked as (
  select id, row_number() over (order by created_at, id) - 1 as display_position
  from public.products
)
update public.products p set position = ranked.display_position
from ranked where p.id = ranked.id and p.position is null;
alter table public.products alter column position set default 2147483647;
alter table public.products alter column position set not null;

create or replace function public.reorder_products(p_ids text[])
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  lock table public.products in share row exclusive mode;
  if p_ids is null
    or cardinality(p_ids) <> (select count(*) from public.products)
    or (select count(distinct id) from unnest(p_ids) as ids(id)) <> cardinality(p_ids)
    or exists (select 1 from unnest(p_ids) as ids(id)
               where not exists (select 1 from public.products p where p.id = ids.id)) then
    raise exception 'The product list changed. Close Manage products, refresh inventory, and try again.';
  end if;
  update public.products p set position = ordered.ordinality - 1
  from unnest(p_ids) with ordinality as ordered(id, ordinality)
  where p.id = ordered.id;
end;
$$;
revoke execute on function public.reorder_products(text[]) from public, anon;
grant execute on function public.reorder_products(text[]) to authenticated;




-- Source: supabase-delete-movement.sql
-- Run in Supabase SQL Editor before deploying the delete action.
drop policy if exists "inventory movements are deletable" on public.movements;
create policy "inventory movements are deletable" on public.movements
  for delete to authenticated using (true);

create or replace function public.delete_movement(p_id uuid)
returns public.products
language plpgsql
security invoker
set search_path = public
as $$
declare
  movement public.movements;
  product public.products;
begin
  -- Claim the row through its DELETE policy. SELECT FOR UPDATE also requires
  -- an UPDATE policy, which movements intentionally do not have.
  -- Any exception below rolls back this deletion and the stock adjustment.
  delete from public.movements where id = p_id returning * into movement;
  if not found then
    raise exception 'Movement not found. Refresh the activity log and try again.';
  end if;

  select * into product from public.products where id = movement.product_id for update;
  if not found then
    raise exception 'Product not found';
  end if;

  if movement.type = 'Receipt' then
    if product.received < movement.quantity
      or product.opening + product.received - product.shipped < movement.quantity then
      raise exception 'Cannot delete this receipt because it would leave stock or received totals below zero.';
    end if;
    update public.products set received = received - movement.quantity
      where id = movement.product_id returning * into product;
  else
    if product.shipped < movement.quantity then
      raise exception 'Cannot delete this shipment because it would leave shipped totals below zero.';
    end if;
    update public.products set shipped = shipped - movement.quantity
      where id = movement.product_id returning * into product;
  end if;

  return product;
end;
$$;

revoke execute on function public.delete_movement(uuid) from public, anon;
grant execute on function public.delete_movement(uuid) to authenticated;


-- Source: supabase-transfers.sql
-- Run in the Supabase SQL editor before using the Transfers tab.
-- No seed data: Storage and Clinic start empty, independently of inventory.

create table if not exists public.location_products (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 200),
  storage integer not null default 0 check (storage >= 0),
  clinic integer not null default 0 check (clinic >= 0),
  created_at timestamptz not null default now()
);
create unique index if not exists location_products_name_unique on public.location_products (lower(trim(name)));
create table if not exists public.location_movements (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.location_products(id),
  product_name text not null,
  type text not null check (type in ('Added', 'Transfer')),
  quantity integer not null check (quantity >= 0),
  source text check (source in ('storage', 'clinic')),
  destination text not null check (destination in ('storage', 'clinic')),
  note text not null,
  date date not null default ((now() at time zone 'Asia/Manila')::date),
  created_at timestamptz not null default now(),
  check ((type = 'Added' and source is null) or (type = 'Transfer' and source is not null and source <> destination and quantity > 0))
);
alter table public.location_products enable row level security;
alter table public.location_movements enable row level security;
drop policy if exists "Read location products" on public.location_products;
create policy "Read location products" on public.location_products for select to authenticated using (true);
drop policy if exists "Read location movements" on public.location_movements;
create policy "Read location movements" on public.location_movements for select to authenticated using (true);
grant select on public.location_products, public.location_movements to authenticated;
revoke insert, update, delete on public.location_products, public.location_movements from anon, authenticated;

create or replace function public.add_location_product(p_name text, p_quantity integer, p_location text)
returns void language plpgsql security definer set search_path = public
as $$
declare saved public.location_products;
begin
  if auth.uid() is null then raise exception 'Please sign in to continue'; end if;
  if p_name is null or length(trim(p_name)) not between 1 and 200
    or p_quantity is null or p_quantity < 0 or p_location is null or p_location not in ('storage', 'clinic') then
    raise exception 'Invalid product, quantity, or location';
  end if;
  insert into public.location_products(name, storage, clinic)
  values (trim(p_name), case when p_location = 'storage' then p_quantity else 0 end,
    case when p_location = 'clinic' then p_quantity else 0 end)
  returning * into saved;
  insert into public.location_movements(product_id, product_name, type, quantity, destination, note)
  values (saved.id, saved.name, 'Added', p_quantity, p_location, 'Product added to ' || initcap(p_location));
end;
$$;

create or replace function public.transfer_location_product(p_id uuid, p_quantity integer, p_source text)
returns void language plpgsql security definer set search_path = public
as $$
declare saved public.location_products; available integer; target text;
begin
  if auth.uid() is null then raise exception 'Please sign in to continue'; end if;
  if p_quantity is null or p_quantity <= 0 or p_source is null or p_source not in ('storage', 'clinic') then
    raise exception 'Invalid transfer quantity or location';
  end if;
  select * into saved from public.location_products where id = p_id for update;
  if not found then raise exception 'Product not found'; end if;
  available := case when p_source = 'storage' then saved.storage else saved.clinic end;
  if p_quantity > available then raise exception 'Insufficient stock: % available, % requested', available, p_quantity; end if;
  target := case when p_source = 'storage' then 'clinic' else 'storage' end;
  update public.location_products
  set storage = storage + case when p_source = 'storage' then -p_quantity else p_quantity end,
      clinic = clinic + case when p_source = 'clinic' then -p_quantity else p_quantity end
  where id = p_id;
  insert into public.location_movements(product_id, product_name, type, quantity, source, destination, note)
  values (saved.id, saved.name, 'Transfer', p_quantity, p_source, target, initcap(p_source) || ' to ' || initcap(target));
end;
$$;
revoke all on function public.add_location_product(text, integer, text) from public, anon;
revoke all on function public.transfer_location_product(uuid, integer, text) from public, anon;
grant execute on function public.add_location_product(text, integer, text) to authenticated;
grant execute on function public.transfer_location_product(uuid, integer, text) to authenticated;
notify pgrst, 'reload schema';


-- Source: supabase-location-actions.sql
-- Run after supabase-transfers.sql. Preserves product names in activity after deletion.

alter table public.location_movements alter column product_id drop not null;
alter table public.location_movements drop constraint if exists location_movements_product_id_fkey;
alter table public.location_movements add constraint location_movements_product_id_fkey
  foreign key (product_id) references public.location_products(id) on delete set null;
alter table public.location_movements drop constraint if exists location_movements_type_check;
alter table public.location_movements add constraint location_movements_type_check
  check (type in ('Added', 'Transfer', 'Stock added', 'Adjusted', 'Deleted'));
alter table public.location_movements drop constraint if exists location_movements_check;
alter table public.location_movements add constraint location_movements_check
  check ((type <> 'Transfer' and source is null) or
    (type = 'Transfer' and source is not null and source <> destination and quantity > 0));

create or replace function public.change_location_product(p_id uuid, p_quantity integer, p_location text, p_action text)
returns void language plpgsql security definer set search_path = public
as $$
declare
  saved public.location_products;
  previous integer;
  next_quantity integer;
  activity_type text;
  activity_note text;
begin
  if auth.uid() is null then raise exception 'Please sign in to continue'; end if;
  if p_location is null or p_location not in ('storage', 'clinic') or
     p_action is null or p_action not in ('increase', 'edit', 'delete') or
     p_quantity is null or p_quantity < 0 or (p_action = 'increase' and p_quantity = 0) then
    raise exception 'Invalid action, location, or quantity';
  end if;
  select * into saved from public.location_products where id = p_id for update;
  if not found then raise exception 'Product not found. Refresh the inventory.'; end if;
  previous := case when p_location = 'storage' then saved.storage else saved.clinic end;
  if p_action = 'delete' then
    activity_type := 'Deleted';
    activity_note := format('Product deleted from Storage (%s units) and Clinic (%s units)', saved.storage, saved.clinic);
    next_quantity := previous;
  else
    next_quantity := case when p_action = 'increase' then previous + p_quantity else p_quantity end;
    activity_type := case when p_action = 'increase' then 'Stock added' else 'Adjusted' end;
    activity_note := format('%s quantity: %s to %s', initcap(p_location), previous, next_quantity);
    update public.location_products
      set storage = case when p_location = 'storage' then next_quantity else storage end,
          clinic = case when p_location = 'clinic' then next_quantity else clinic end
      where id = p_id;
  end if;
  insert into public.location_movements(product_id, product_name, type, quantity, destination, note)
    values (saved.id, saved.name, activity_type,
      case when p_action = 'delete' then 0 else abs(next_quantity - previous) end,
      p_location, activity_note);
  if p_action = 'delete' then delete from public.location_products where id = p_id; end if;
end;
$$;
revoke all on function public.change_location_product(uuid, integer, text, text) from public, anon;
grant execute on function public.change_location_product(uuid, integer, text, text) to authenticated;
notify pgrst, 'reload schema';


-- Source: supabase-location-stock.sql
-- Run after supabase-location-actions.sql, once, before deploying this update.

create or replace function public.add_location_stock(p_product_id text, p_quantity integer, p_location text)
returns void language plpgsql security definer set search_path = public
as $$
declare catalog_product public.products; saved public.location_products;
begin
  if auth.uid() is null then raise exception 'Please sign in to continue'; end if;
  if p_quantity is null or p_quantity <= 0 or p_location is null or p_location not in ('storage', 'clinic') then
    raise exception 'Invalid quantity or location';
  end if;
  select * into catalog_product from public.products where id = p_product_id;
  if not found then raise exception 'Product not found. Refresh the catalog.'; end if;
  insert into public.location_products(name, storage, clinic)
    values (trim(catalog_product.name), case when p_location = 'storage' then p_quantity else 0 end,
      case when p_location = 'clinic' then p_quantity else 0 end)
    on conflict (lower(trim(name))) do update
      set storage = location_products.storage + excluded.storage,
          clinic = location_products.clinic + excluded.clinic
    returning * into saved;
  insert into public.location_movements(product_id, product_name, type, quantity, destination, note)
    values (saved.id, saved.name, 'Stock added', p_quantity, p_location,
      'Stock received in ' || initcap(p_location) || ' · ' || catalog_product.sku);
end;
$$;
revoke all on function public.add_location_stock(text, integer, text) from public, anon;
grant execute on function public.add_location_stock(text, integer, text) to authenticated;

-- Historical Berberine cleanup intentionally omitted: retain all migrated stock.

notify pgrst, 'reload schema';


-- Source: supabase-delete-location-movement.sql
-- Run after supabase-transfers.sql. Deletes location history only, without changing stock.

create or replace function public.delete_location_movement(p_id uuid)
returns void language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'Please sign in to continue'; end if;
  delete from public.location_movements where id = p_id;
  if not found then raise exception 'Movement not found. Refresh the activity log and try again.'; end if;
end;
$$;
revoke all on function public.delete_location_movement(uuid) from public, anon;
grant execute on function public.delete_location_movement(uuid) to authenticated;
notify pgrst, 'reload schema';


-- Explicit privileges for the invoker functions and browser REST operations.
revoke all on public.products, public.movements from anon;
grant select, insert, update on public.products to authenticated;
grant select, insert, delete on public.movements to authenticated;
notify pgrst, 'reload schema';
commit;
