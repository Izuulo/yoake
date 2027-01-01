import { invoke } from '@tauri-apps/api/core';
import { listen, type UnlistenFn } from '@tauri-apps/api/event';

/** What `lumen open …` asked the window to show. */
export type Launch =
  | { kind: 'open'; id: number }
  | { kind: 'ask'; question: string }
  | { kind: 'settings' };

export const takeLaunch = () => invoke<Launch | null>('take_launch');

/** Calls `handle` for the launch waiting from startup, if any, and for each later one. */
export async function onLaunch(handle: (launch: Launch) => void): Promise<UnlistenFn> {
  const pull = () =>
    takeLaunch()
      .then((l) => { if (l) handle(l); })
      .catch(() => {});
  const unlisten = await listen('launch', pull);
  pull();
  return unlisten;
}
