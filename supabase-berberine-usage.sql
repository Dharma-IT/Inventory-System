-- Berberine weekly average: 2,140 units with a 28-day lead time.
-- Calendar-day inventory formulas yield a minimum of 8,560 and maximum of 17,120.
update public.products set weekly = 2140, lead = 28 where sku = 'BER-001';
