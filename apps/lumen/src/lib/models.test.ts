import { describe, expect, it } from 'vitest';
import { groupByMaker, priceLabel, split } from './models';

const m = (id: string, input: number | null = 1, output: number | null = 2) => ({ id, input, output, cache_read: null });

describe('models', () => {
  it('splits ids into maker and name', () => {
    expect(split('google/gemini-3.5-flash')).toEqual({ maker: 'Google', name: 'gemini-3.5-flash' });
    expect(split('acme/x')).toEqual({ maker: 'Acme', name: 'x' });
    expect(split('solo')).toEqual({ maker: '', name: 'solo' });
  });

  it('labels prices', () => {
    expect(priceLabel(m('a', 1.5, 9))).toBe('$1.50 · $9.00');
    expect(priceLabel(m('a', 0, 0))).toBe('Free');
    expect(priceLabel(m('a', null, 2))).toBe('— · $2.00');
  });

  it('groups by maker in order', () => {
    const g = groupByMaker([m('google/a'), m('openai/b'), m('google/c')]);
    expect(g.map((x) => [x.maker, x.items.map((i) => i.id)])).toEqual([
      ['Google', ['google/a', 'google/c']],
      ['OpenAI', ['openai/b']],
    ]);
  });
});
