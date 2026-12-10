-- Berberine weekly average: 2,140 units with a 28-day lead time.
-- The inventory formulas yield a minimum of 11,984 and maximum of 20,544.
update public.products set weekly = 2140, lead = 28 where sku = 'BER-001';
