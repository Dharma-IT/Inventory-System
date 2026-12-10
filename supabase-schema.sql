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

update public.products set weekly = 3500 where sku = 'LAB-001';
update public.products set weekly = 2140, lead = 28 where sku = 'BER-001';
