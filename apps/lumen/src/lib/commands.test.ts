import { describe, expect, it } from 'vitest';
import { blocked, matchCommands, matchModels, menuFor, parse } from './commands';

const m = (id: string) => ({ id, input: 1, output: 1, cache_read: null });
const idle = { hasQuestion: true, hasAnswer: true, busy: false };

describe('commands', () => {
  it('parses known commands and their argument', () => {
    expect(parse('/new')).toEqual({ name: 'new', arg: '' });
    expect(parse('/deep  why is the sky blue ')).toEqual({ name: 'deep', arg: 'why is the sky blue' });
    expect(parse('/DEEP x')).toEqual({ name: 'deep', arg: 'x' });
    expect(parse('/deep line one\nline two')).toEqual({ name: 'deep', arg: 'line one\nline two' });
  });

  it('leaves unknown commands and plain text alone', () => {
    expect(parse('/foo bar')).toBeNull();
    expect(parse('why /new')).toBeNull();
    expect(parse('/')).toBeNull();
  });

  it('matches by prefix first, then substring', () => {
    expect(matchCommands('').length).toBe(10);
    expect(matchCommands('de').map((c) => c.name)).toEqual(['deep', 'model']);
    expect(matchCommands('dee').map((c) => c.name)).toEqual(['deep']);
    expect(matchCommands('s').map((c) => c.name)).toEqual(['settings', 'stats', 'fast', 'history']);
    expect(matchCommands('zz')).toEqual([]);
  });

  it('opens the right menu', () => {
    expect(menuFor('hello')).toBeNull();
    expect(menuFor('/de')).toEqual({ kind: 'commands', items: matchCommands('de') });
    expect(menuFor('/model so')).toEqual({ kind: 'models', query: 'so' });
    expect(menuFor('/model ')).toEqual({ kind: 'models', query: '' });
    expect(menuFor('/deep why')).toBeNull();
  });

  it('filters models by every typed word', () => {
    const list = [m('perplexity/sonar-pro'), m('perplexity/sonar'), m('openai/gpt-5')];
    expect(matchModels('', list)).toEqual(list);
    expect(matchModels('sonar pro', list).map((x) => x.id)).toEqual(['perplexity/sonar-pro']);
    expect(matchModels('GPT', list).map((x) => x.id)).toEqual(['openai/gpt-5']);
  });

  it('says why a command cannot run', () => {
    expect(blocked('retry', '', { ...idle, hasQuestion: false })).toMatch(/retry/);
    expect(blocked('retry', '', { ...idle, busy: true })).toMatch(/Wait/);
    expect(blocked('copy', '', { ...idle, hasAnswer: false })).toMatch(/copy/);
    expect(blocked('deep', 'q', { ...idle, busy: true })).toMatch(/Wait/);
    expect(blocked('deep', '', { ...idle, busy: true })).toBeNull();
    expect(blocked('new', '', idle)).toBeNull();
  });
});
