import { describe, expect, it } from 'vitest';
import { OPACITY_DEFAULT, tints } from './appearance';

/** What the chat side adds up to: main layered over side. */
const total = ({ side, main }: { side: number; main: number }) => 1 - (1 - side) * (1 - main);

describe('tints', () => {
  it('matches the stock look at the default', () => {
    expect(tints(OPACITY_DEFAULT)).toEqual({ side: 0.6, main: 0.55 });
  });

  it('adds up to the chosen opacity, with a clearer sidebar', () => {
    for (const o of [0.3, 0.5, 0.9, 1]) {
      const t = tints(o);
      expect(total(t)).toBeCloseTo(o, 2);
      expect(t.side).toBeLessThanOrEqual(o);
    }
  });

  it('clamps odd values', () => {
    expect(tints(5)).toEqual(tints(1));
    expect(tints(0)).toEqual(tints(0.3));
    expect(tints(NaN)).toEqual(tints(OPACITY_DEFAULT));
  });
});
