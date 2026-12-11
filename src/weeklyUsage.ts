type UsageMovement = {
  productId: string;
  type: string;
  date: string;
  quantity: number;
  note: string;
};

export function weeklyUsage(
  movements: UsageMovement[],
  today: string,
): Map<string, number> {
  const start = new Date(`${today}T00:00:00Z`);
  start.setUTCDate(start.getUTCDate() - 28);
  const startDate = start.toISOString().slice(0, 10);
  const totals = new Map<string, number>();
  for (const movement of movements) {
    if (movement.type !== "Shipment" || movement.note === "Manual quantity adjustment" || movement.date >= today) continue;
    // Retain zero for products whose shipment history is outside the window.
    if (!totals.has(movement.productId)) totals.set(movement.productId, 0);
    if (movement.date >= startDate) {
      totals.set(movement.productId, totals.get(movement.productId)! + movement.quantity);
    }
  }
  return new Map([...totals].map(([id, quantity]) => [id, Math.round(quantity / 4)]));
}
