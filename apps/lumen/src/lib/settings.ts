import { invoke } from '@tauri-apps/api/core';

export type ProviderId = 'perplexity';
export type KeySource = 'keyring' | 'env' | 'not_set' | 'unavailable';

export interface Settings {
  perplexity_model: string;
  results: number;
  depth: 'fast' | 'deep';
  /** The user's own instructions, sent with every question. */
  personality: string;
}

/** Longest personality the backend keeps. */
export const PERSONALITY_MAX = 4000;

export interface ModelInfo {
  id: string;
  input: number | null;
  output: number | null;
  cache_read: number | null;
}

export const keyStatus = () => invoke<Record<ProviderId, KeySource>>('key_status');
export const setKey = (providerId: ProviderId, key: string) => invoke<void>('set_key', { providerId, key });
export const clearKey = (providerId: ProviderId) => invoke<void>('clear_key', { providerId });
export const getSettings = () => invoke<Settings>('get_settings');
export const saveSettings = (s: Settings) => invoke<Settings>('set_settings', { new: s });
export const listModels = () => invoke<ModelInfo[]>('list_models');

export interface Period { cost_usd: number; searches: number; missing_prices: boolean }
export interface Stats {
  today: Period;
  month: Period;
  all_time: Period;
  follow_ups: number;
  tokens_in: number;
  tokens_out: number;
  estimated: boolean;
  by_provider: [string, number][];
}
export const getStats = () => invoke<Stats>('get_stats');

/** Small amounts keep enough digits to be readable: $0.0042, $1.37. */
export function usd(n: number): string {
  if (n === 0) return '$0.00';
  if (n < 0.1) return `$${n.toFixed(4)}`;
  return `$${n.toFixed(2)}`;
}

/** 950 → "950", 4_057 → "4.1k", 41_230 → "41k", 2_400_000 → "2.4M". */
export function count(n: number): string {
  if (n < 1000) return String(n);
  if (n < 1e6) return `${(n / 1000).toFixed(n < 1e4 ? 1 : 0).replace(/\.0$/, '')}k`;
  return `${(n / 1e6).toFixed(1).replace(/\.0$/, '')}M`;
}

export function sourceLabel(source: KeySource | undefined, envVar: string): string {
  switch (source) {
    case 'keyring': return 'Saved in keyring';
    case 'env': return `From ${envVar}`;
    case 'unavailable': return 'Keyring unavailable';
    default: return 'Not set';
  }
}

