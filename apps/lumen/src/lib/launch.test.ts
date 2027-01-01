import { beforeEach, describe, expect, it, vi } from 'vitest';

const pending: unknown[] = [];
let fire: (() => void) | undefined;

vi.mock('@tauri-apps/api/core', () => ({
  invoke: vi.fn(async (cmd: string) => (cmd === 'take_launch' ? (pending.shift() ?? null) : null)),
}));
vi.mock('@tauri-apps/api/event', () => ({
  listen: vi.fn(async (_name: string, cb: () => void) => {
    fire = cb;
    return () => {};
  }),
}));

import { onLaunch, type Launch } from './launch';

const flush = () => new Promise((r) => setTimeout(r, 0));

describe('onLaunch', () => {
  beforeEach(() => {
    pending.length = 0;
    fire = undefined;
  });

  it('takes a launch that was waiting from startup', async () => {
    pending.push({ kind: 'open', id: 7 });
    const seen: Launch[] = [];
    await onLaunch((l) => seen.push(l));
    await flush();
    expect(seen).toEqual([{ kind: 'open', id: 7 }]);
  });

  it('takes later launches when the event fires', async () => {
    const seen: Launch[] = [];
    await onLaunch((l) => seen.push(l));
    await flush();
    pending.push({ kind: 'ask', question: 'q' });
    fire?.();
    await flush();
    expect(seen).toEqual([{ kind: 'ask', question: 'q' }]);
  });

  it('ignores an event with nothing waiting', async () => {
    const seen: Launch[] = [];
    await onLaunch((l) => seen.push(l));
    fire?.();
    await flush();
    expect(seen).toEqual([]);
  });
});
