/**
 * The consumer's view of a product.
 *
 * This is deliberately NOT a copy of the provider's model. It only contains
 * the fields `orders-web` actually reads. That is the whole point of consumer
 * driven contracts: the pact we publish describes *our* needs, so the provider
 * is free to add, reorder or remove anything we never asked for.
 */
export interface Product {
  id: number;
  name: string;
  type: string;
  price: number;
  currency: string;
  inStock: boolean;
  createdAt: string;
}

/** Payload for creating a product. */
export interface NewProduct {
  name: string;
  type: string;
  price: number;
  currency: string;
}

/** Product types the catalogue understands. */
export const PRODUCT_TYPES = ["GADGET", "CONSUMABLE", "SERVICE"] as const;
export type ProductType = (typeof PRODUCT_TYPES)[number];
