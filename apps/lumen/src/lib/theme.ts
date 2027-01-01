import { invoke } from '@tauri-apps/api/core';
import { listen } from '@tauri-apps/api/event';

export type ThemeVars = Record<string, string>;

export function applyTheme(vars: ThemeVars, root: HTMLElement = document.documentElement): void {
  for (const [name, value] of Object.entries(vars)) {
    if (name.startsWith('--')) root.style.setProperty(name, value);
  }
}

export async function startTheme(): Promise<void> {
  applyTheme(await invoke<ThemeVars>('get_theme'));
  await listen<ThemeVars>('theme', (event) => applyTheme(event.payload));
}
