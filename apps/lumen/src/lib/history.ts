import { invoke } from '@tauri-apps/api/core';
import type { Attachment } from './attachments';
import type { Source, Turn, TurnError } from './turns';

/** One saved chat, as the history list shows it. Times are unix seconds. */
export type Conversation = {
  id: number;
  title: string;
  created_at: number;
  updated_at: number;
  turns: number;
};

/** A saved turn, as `load_conversation` returns it. */
export type SavedTurn = {
  position: number;
  question: string;
  answer: string;
  sources: Source[];
  files: Attachment[];
  status: 'streaming' | 'done' | 'stopped' | 'error';
  error_kind: string | null;
  error_message: string | null;
  created_at: number;
};

/** One row of the Ctrl+K palette: a chat and the question that matched. */
export type HistoryRow = {
  id: number;
  title: string;
  question: string;
  updated_at: number;
  turns: number;
};
export type HistoryPage = { rows: HistoryRow[]; total: number };

export const listConversations = () => invoke<Conversation[]>('list_conversations');
export const searchHistory = (filter: string) => invoke<HistoryPage>('search_history', { filter });
export const loadConversation = (id: number) => invoke<SavedTurn[]>('load_conversation', { id });
export const deleteConversation = (id: number) => invoke<void>('delete_conversation', { id });
export const renameConversation = (id: number, title: string) =>
  invoke<void>('rename_conversation', { id, title });

/** Error kinds whose fix is in settings rather than asking again. */
const SETTINGS_KINDS = new Set(['missing_key', 'rejected', 'forbidden', 'tier', 'unknown_model', 'not_built']);

/** Turns a saved chat back into window turns, numbering them from `firstId`. */
export function toTurns(saved: SavedTurn[], firstId: number): Turn[] {
  return saved.map((t, i) => {
    const error: TurnError | null = t.status === 'error'
      ? {
          kind: t.error_kind ?? 'internal',
          message: t.error_message ?? 'Something went wrong',
          action: SETTINGS_KINDS.has(t.error_kind ?? '') ? 'settings' : 'retry',
        }
      : null;
    return {
      id: firstId + i,
      question: t.question,
      files: Array.isArray(t.files) ? t.files : [],
      // A turn still streaming in the database was cut short.
      phase: t.status === 'streaming' ? 'stopped' : t.status,
      sources: Array.isArray(t.sources) ? t.sources : [],
      text: t.answer,
      error,
    };
  });
}

export type Group = { label: 'Today' | 'Yesterday' | 'Earlier'; items: Conversation[] };

function dayStart(d: Date) {
  return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
}

/** Splits a newest-first list into Today, Yesterday and Earlier by local date, dropping empty groups. */
export function groupByDay(list: Conversation[], now: Date = new Date()): Group[] {
  const today = dayStart(now);
  const yesterday = dayStart(new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1));
  const groups: Group[] = [
    { label: 'Today', items: [] },
    { label: 'Yesterday', items: [] },
    { label: 'Earlier', items: [] },
  ];
  for (const c of list) {
    const at = c.updated_at * 1000;
    groups[at >= today ? 0 : at >= yesterday ? 1 : 2].items.push(c);
  }
  return groups.filter((g) => g.items.length);
}

export type Part = { text: string; match: boolean };

/** Splits `text` around every case-insensitive occurrence of `filter`, for bolding matches. */
export function highlight(text: string, filter: string): Part[] {
  const needle = filter.trim().toLowerCase();
  if (!needle) return [{ text, match: false }];
  const hay = text.toLowerCase();
  const parts: Part[] = [];
  let from = 0;
  for (let at = hay.indexOf(needle); at !== -1; at = hay.indexOf(needle, from)) {
    if (at > from) parts.push({ text: text.slice(from, at), match: false });
    parts.push({ text: text.slice(at, at + needle.length), match: true });
    from = at + needle.length;
  }
  if (from < text.length) parts.push({ text: text.slice(from), match: false });
  return parts;
}

/** When a chat was last active: "14:02" today, "Yesterday", "20 Nov", or "2 Mar 2025". */
export function askedLabel(unix: number, now: Date = new Date()): string {
  const d = new Date(unix * 1000);
  const at = d.getTime();
  if (at >= dayStart(now)) return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  if (at >= dayStart(new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1))) return 'Yesterday';
  const month = d.toLocaleString('en-GB', { month: 'short' });
  return d.getFullYear() === now.getFullYear()
    ? `${d.getDate()} ${month}`
    : `${d.getDate()} ${month} ${d.getFullYear()}`;
}

let lastId = 0;
/** A fresh conversation id: milliseconds now, never repeating within a run. */
export function newConversationId() {
  lastId = Math.max(Date.now(), lastId + 1);
  return lastId;
}

const COLLAPSED_KEY = 'lumen.sidebar.collapsed';

/** The sidebar's folded day groups, by label. Empty if none are saved or storage fails. */
export function loadCollapsed(storage: Pick<Storage, 'getItem'> | undefined = globalThis.localStorage): string[] {
  try {
    const saved = JSON.parse(storage?.getItem(COLLAPSED_KEY) ?? '[]');
    return Array.isArray(saved) ? saved.filter((l): l is string => typeof l === 'string') : [];
  } catch {
    return [];
  }
}

export function saveCollapsed(labels: string[], storage: Pick<Storage, 'setItem'> | undefined = globalThis.localStorage) {
  try {
    storage?.setItem(COLLAPSED_KEY, JSON.stringify(labels));
  } catch {
    // Folding still works for this session.
  }
}
