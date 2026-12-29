import { z } from 'zod'

/** Formats that several responses have in common. */
export const wire = {
  cents: z.int().nonnegative(),
  points: z.int().positive(),
  /** Kept as text: a price has up to 8 decimal places and is only displayed. */
  price: z.string().regex(/^\d+(\.\d+)?$/),
  timestamp: z.iso.datetime(),
  date: z.iso.date(),
}
