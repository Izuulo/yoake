import type { ModelInfo } from './settings';

/** Slash commands typed at the start of the question box. */
export type CommandName =
  | 'new' | 'retry' | 'copy' | 'fast' | 'deep' | 'model' | 'history' | 'settings' | 'stats' | 'attach';

export type Command = {
  name: CommandName;
  hint: string;
  /** 'optional': runs alone or with text after it; 'required': Enter fills it in to type the rest. */
  arg: 'none' | 'optional' | 'required';
};

/** What the chat allows right now, for greying out commands. */
export type Availability = { hasQuestion: boolean; hasAnswer: boolean; busy: boolean };

export type Menu = { kind: 'commands'; items: Command[] } | { kind: 'models'; query: string };

export const COMMANDS: Command[] = [
  { name: 'new', hint: 'Start a new chat', arg: 'none' },
  { name: 'retry', hint: 'Ask the last question again', arg: 'none' },
  { name: 'copy', hint: 'Copy the last answer with its sources', arg: 'none' },
  { name: 'fast', hint: 'Ask with Fast search, or make Fast the default', arg: 'optional' },
  { name: 'deep', hint: 'Ask with Deep search, or make Deep the default', arg: 'optional' },
  { name: 'model', hint: 'Choose the model', arg: 'required' },
  { name: 'history', hint: 'Search past chats', arg: 'none' },
  { name: 'settings', hint: 'Open Settings', arg: 'none' },
  { name: 'stats', hint: 'See usage and spend', arg: 'none' },
  { name: 'attach', hint: 'Attach files', arg: 'none' },
];

const byName = new Map(COMMANDS.map((c) => [c.name as string, c]));

/** A known command and the text after it, or null for anything else. */
export function parse(text: string): { name: CommandName; arg: string } | null {
  const m = /^\/([a-z]+)(?:\s+([\s\S]*))?$/i.exec(text.trim());
  const command = m && byName.get(m[1].toLowerCase());
  return command ? { name: command.name, arg: (m[2] ?? '').trim() } : null;
}

/** Commands whose name starts with `word`, then ones that only contain it. */
export function matchCommands(word: string): Command[] {
  const w = word.toLowerCase();
  const starts = COMMANDS.filter((c) => c.name.startsWith(w));
  return [...starts, ...COMMANDS.filter((c) => !c.name.startsWith(w) && c.name.includes(w))];
}

/** The menu for what's in the box, or null when none should show. */
export function menuFor(text: string): Menu | null {
  const word = /^\/(\S*)$/.exec(text);
  if (word) return { kind: 'commands', items: matchCommands(word[1]) };
  const model = /^\/model\s+(.*)$/i.exec(text);
  if (model) return { kind: 'models', query: model[1] };
  return null;
}

/** Models whose id has every typed word in it. */
export function matchModels(query: string, models: ModelInfo[]): ModelInfo[] {
  const words = query.toLowerCase().split(/\s+/).filter(Boolean);
  return models.filter((m) => words.every((w) => m.id.toLowerCase().includes(w)));
}

/** Why the command can't run right now, or null when it can. */
export function blocked(name: CommandName, arg: string, a: Availability): string | null {
  const wait = 'Wait for this answer to finish';
  switch (name) {
    case 'retry': return !a.hasQuestion ? 'Nothing to retry yet' : a.busy ? wait : null;
    case 'copy': return a.hasAnswer ? null : 'No answer to copy yet';
    case 'fast':
    case 'deep': return arg && a.busy ? wait : null;
    default: return null;
  }
}
