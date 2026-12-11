type PlanningProduct = { sku: string; weekly: number; lead: number; opening: number; received: number; shipped: number };

export const BERBERINE_TWO_WEEK_FORECAST = 4280;
export const planningWeekly = (sku: string, estimate: number, calculated?: number) =>
  sku === "BER-001" ? BERBERINE_TWO_WEEK_FORECAST / 2 : calculated ?? estimate;
export const stock = (p: PlanningProduct) => p.opening + p.received - p.shipped;
export const forecastShipments = (p: PlanningProduct) => p.weekly * 2;
export const minimum = (p: PlanningProduct) => Math.ceil((p.weekly / 7) * p.lead);
// Keep four weeks of coverage beyond demand during the supplier lead time.
export const maximum = (p: PlanningProduct) => minimum(p) + p.weekly * 4;
export const status = (p: PlanningProduct) =>
  p.weekly > 0 && stock(p) <= minimum(p) ? "Restock" : "Healthy";
export const suggestedOrder = (p: PlanningProduct) =>
  status(p) === "Restock" ? Math.max(0, maximum(p) - stock(p)) : 0;
