import type { Product } from "./product.ts";

export interface OrderLine {
  productId: number;
  quantity: number;
}

export interface Order {
  id: string;
  customer: string;
  lines: OrderLine[];
}

export interface PricedOrderLine extends OrderLine {
  /** null when the catalogue no longer knows about this product. */
  product: Product | null;
  lineTotal: number;
}

export interface PricedOrder {
  id: string;
  customer: string;
  lines: PricedOrderLine[];
  total: number;
  currency: string;
  /** True when at least one line could not be priced. */
  incomplete: boolean;
}

/** Rounds to cents so floating point noise never leaks into the response. */
const cents = (n: number): number => Math.round(n * 100) / 100;

/**
 * Combines an order with catalogue data. Lines whose product has disappeared
 * from the catalogue are kept but priced at zero and flagged, rather than
 * failing the whole order — a deleted product should not break order history.
 */
export function priceOrder(order: Order, products: Map<number, Product>): PricedOrder {
  const lines: PricedOrderLine[] = order.lines.map((line) => {
    const product = products.get(line.productId) ?? null;
    return {
      ...line,
      product,
      lineTotal: product ? cents(product.price * line.quantity) : 0,
    };
  });

  const priced = lines.filter((line) => line.product !== null);

  return {
    id: order.id,
    customer: order.customer,
    lines,
    total: cents(lines.reduce((sum, line) => sum + line.lineTotal, 0)),
    currency: priced[0]?.product?.currency ?? "EUR",
    incomplete: priced.length !== lines.length,
  };
}
