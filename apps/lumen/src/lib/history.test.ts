import { describe, expect, it } from 'vitest';
import { askedLabel, groupByDay, highlight, loadCollapsed, saveCollapsed, newConversationId, toTurns, type Conversation, type SavedTurn } from './history';

const at = (y: number, m: number, d: number, h = 12) => new Date(y, m - 1, d, h).getTime() / 1000;
const chat = (id: number, updated_at: number): Conversation =>
  ({ id, title: `c${id}`, created_at: updated_at, updated_at, turns: 1 });

describe('groupByDay', () => {
  it('splits by local day and drops empty groups', () => {
    const now = new Date(2026, 11, 4, 9);
    const groups = groupByDay(
      [chat(1, at(2026, 12, 4, 0)), chat(2, at(2026, 12, 3, 23)), chat(3, at(2026, 12, 3, 0)), chat(4, at(2026, 11, 20))],
      now,
    );
    expect(groups.map((g) => [g.label, g.items.map((c) => c.id)])).toEqual([
      ['Today', [1]],
      ['Yesterday', [2, 3]],
      ['Earlier', [4]],
    ]);
    expect(groupByDay([chat(5, at(2026, 1, 1))], now).map((g) => g.label)).toEqual(['Earlier']);
    expect(groupByDay([], now)).toEqual([]);
  });

  it('handles the first of the month', () => {
    const groups = groupByDay([chat(1, at(2026, 11, 30))], new Date(2026, 11, 1, 8));
    expect(groups[0].label).toBe('Yesterday');
  });
});

describe('toTurns', () => {
  const base: SavedTurn = {
    position: 0, question: 'q', answer: 'a [1]', sources: [], files: [], status: 'done',
    error_kind: null, error_message: null, created_at: 0,
  };

  it('maps statuses to phases and numbers ids', () => {
    const turns = toTurns([base, { ...base, status: 'streaming' }, { ...base, status: 'stopped' }], 10);
    expect(turns.map((t) => [t.id, t.phase, t.error])).toEqual([[10, 'done', null], [11, 'stopped', null], [12, 'stopped', null]]);
    expect(turns[0].text).toBe('a [1]');
  });

  it('rebuilds error lines with the right button', () => {
    const [cut, key] = toTurns([
      { ...base, status: 'error', error_kind: 'cut_off', error_message: 'Answer cut off' },
      { ...base, status: 'error', error_kind: 'missing_key', error_message: 'Add your key' },
    ], 1);
    expect(cut.error).toEqual({ kind: 'cut_off', message: 'Answer cut off', action: 'retry' });
    expect(key.error?.action).toBe('settings');
  });
});

describe('newConversationId', () => {
  it('never repeats', () => {
    const ids = Array.from({ length: 50 }, newConversationId);
    expect(new Set(ids).size).toBe(50);
  });
});

describe('highlight', () => {
  it('marks every case-insensitive match', () => {
    expect(highlight('Everest or everest?', 'EVER')).toEqual([
      { text: 'Ever', match: true },
      { text: 'est or ', match: false },
      { text: 'ever', match: true },
      { text: 'est?', match: false },
    ]);
  });

  it('treats the filter as plain text and trims it', () => {
    expect(highlight('a.b (c)', ' (c) ')).toEqual([
      { text: 'a.b ', match: false },
      { text: '(c)', match: true },
    ]);
    expect(highlight('abc', '   ')).toEqual([{ text: 'abc', match: false }]);
    expect(highlight('abc', 'x')).toEqual([{ text: 'abc', match: false }]);
  });
});

describe('askedLabel', () => {
  const now = new Date(2026, 11, 5, 18);
  it('shows the time today, then Yesterday, then a date', () => {
    expect(askedLabel(at(2026, 12, 5, 9), now)).toMatch(/^0?9[:.]00/);
    expect(askedLabel(at(2026, 12, 4, 23), now)).toBe('Yesterday');
    expect(askedLabel(at(2026, 11, 20), now)).toBe('20 Nov');
    expect(askedLabel(at(2025, 3, 2), now)).toBe('2 Mar 2025');
  });
});

describe('collapsed day groups', () => {
  it('round-trips through storage', () => {
    const store = new Map<string, string>();
    const storage = { getItem: (k: string) => store.get(k) ?? null, setItem: (k: string, v: string) => void store.set(k, v) };
    expect(loadCollapsed(storage)).toEqual([]);
    saveCollapsed(['Yesterday', 'Earlier'], storage);
    expect(loadCollapsed(storage)).toEqual(['Yesterday', 'Earlier']);
  });

  it('ignores junk and missing storage', () => {
    expect(loadCollapsed({ getItem: () => '{bad' })).toEqual([]);
    expect(loadCollapsed({ getItem: () => '[1, "Today"]' })).toEqual(['Today']);
    expect(loadCollapsed(undefined)).toEqual([]);
    expect(() => saveCollapsed(['x'], { setItem: () => { throw new Error('full'); } })).not.toThrow();
  });
});
