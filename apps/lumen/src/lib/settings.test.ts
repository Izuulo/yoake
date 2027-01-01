import { describe, expect, it } from 'vitest';
import { count, usd } from './settings';

describe('usd', () => {
  it('keeps small amounts readable', () => {
    expect(usd(0)).toBe('$0.00');
    expect(usd(0.00135)).toBe('$0.0014');
    expect(usd(1.372)).toBe('$1.37');
  });
});

describe('count', () => {
  it('shortens big numbers', () => {
    expect(count(950)).toBe('950');
    expect(count(4057)).toBe('4.1k');
    expect(count(41230)).toBe('41k');
    expect(count(2_000_000)).toBe('2M');
  });
});
