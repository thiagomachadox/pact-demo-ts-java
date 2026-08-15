import type { Order } from "./order.ts";

/**
 * Orders live in memory. This demo is about the contract between two services,
 * not about persistence — giving orders-web a database would add a moving part
 * that teaches nothing about Pact.
 */
const SEED: Order[] = [
  {
    id: "ORD-1001",
    customer: "ada@example.com",
    lines: [
      { productId: 10, quantity: 2 },
      { productId: 11, quantity: 1 },
    ],
  },
  {
    id: "ORD-1002",
    customer: "grace@example.com",
    lines: [{ productId: 12, quantity: 3 }],
  },
  {
    // References a product that is not in the catalogue, so `/orders/ORD-1003`
    // exercises the 404-from-provider path end to end.
    id: "ORD-1003",
    customer: "linus@example.com",
    lines: [
      { productId: 10, quantity: 1 },
      { productId: 999, quantity: 5 },
    ],
  },
];

export class OrderStore {
  private readonly orders = new Map<string, Order>();

  constructor(seed: Order[] = SEED) {
    for (const order of seed) this.orders.set(order.id, order);
  }

  findAll(): Order[] {
    return [...this.orders.values()];
  }

  findById(id: string): Order | undefined {
    return this.orders.get(id);
  }
}
