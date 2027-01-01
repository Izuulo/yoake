import { invoke } from '@tauri-apps/api/core';
import { listen, type UnlistenFn } from '@tauri-apps/api/event';
import { earlierFiles, totalChars, type Attachment } from './attachments';

export type Source = { url: string; title: string; excerpt: string; date: string | null };
export type Usage = { tokens_in: number; tokens_out: number; cached_tokens: number };
export type TurnError = { kind: string; message: string; action: 'settings' | 'retry' | null };

export type TurnEvent =
  | { type: 'searching' }
  | { type: 'sources'; sources: Source[] }
  | { type: 'chunk'; text: string }
  | { type: 'done'; answer: string; usage: Usage | null }
  | ({ type: 'error' } & TurnError);

export type Turn = {
  id: number;
  question: string;
  /** Files attached to this question. */
  files: Attachment[];
  phase: 'searching' | 'writing' | 'done' | 'error' | 'stopped';
  sources: Source[];
  text: string;
  error: TurnError | null;
};

/** What the backend needs from earlier turns. */
export function history(turns: Turn[]) {
  return turns
    .filter((t) => t.text.trim() && (t.phase === 'done' || t.phase === 'stopped'))
    .slice(-4)
    .map((t) => ({ question: t.question, answer: t.text, sources: t.sources }));
}

/**
 * Asks in `conversationId`; the turn is saved right after `past`, replacing anything from there on.
 * Files attached earlier in the chat go along too, as far as they fit. `depth` overrides the saved one for this turn.
 */
export const ask = (
  turnId: number, conversationId: number, question: string, past: Turn[], files: Attachment[] = [],
  depth?: 'fast' | 'deep',
) =>
  invoke<void>('ask', {
    turnId, conversationId, position: past.length, question, history: history(past), depth: depth ?? null,
    files: files.map(({ name, text }) => ({ name, text })),
    earlierFiles: earlierFiles(past, totalChars(files)).filter((e) => !files.some((f) => f.name === e.name)),
  });

export const cancel = (turnId: number) => invoke<void>('cancel', { turnId });

export const onTurn = (fn: (turnId: number, event: TurnEvent) => void): Promise<UnlistenFn> =>
  listen<{ turn_id: number } & TurnEvent>('turn', ({ payload }) => {
    const { turn_id, ...event } = payload;
    fn(turn_id, event as TurnEvent);
  });

/** Applies one event to a turn, in place. */
export function apply(turn: Turn, event: TurnEvent) {
  if (turn.phase === 'stopped') return;
  switch (event.type) {
    case 'searching': turn.phase = 'searching'; break;
    case 'sources': turn.sources = event.sources; turn.phase = 'writing'; break;
    case 'chunk': turn.text += event.text; break;
    case 'done': turn.text = event.answer; turn.phase = 'done'; break;
    case 'error': {
      const { type: _, ...error } = event;
      turn.error = error;
      turn.phase = 'error';
      break;
    }
  }
}
