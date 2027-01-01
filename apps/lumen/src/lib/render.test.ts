import { describe, expect, it } from 'vitest';
import { domain, linkCitations, withSources } from './render';
import { apply, history, type Turn } from './turns';

const cite = (n: number) => `<a class="cite" href="#source-${n}" data-source="${n}">[${n}]</a>`;

describe('linkCitations', () => {
  it('links known numbers only', () => {
    expect(linkCitations('Hot [1][2] and [5].', 3)).toBe(`Hot ${cite(1)}${cite(2)} and [5].`);
  });
  it('leaves markdown links and code alone', () => {
    expect(linkCitations('see [1](https://x.y) and `a[1]`', 3)).toBe('see [1](https://x.y) and `a[1]`');
    expect(linkCitations('```\nx[1]\n```\nok [1]', 3)).toBe(`\`\`\`\nx[1]\n\`\`\`\nok ${cite(1)}`);
  });
  it('waits for a citation that is still streaming', () => {
    expect(linkCitations('Hot [1', 3)).toBe('Hot [1');
  });
});

describe('domain', () => {
  it('drops www', () => expect(domain('https://www.example.com/a')).toBe('example.com'));
  it('falls back to the text', () => expect(domain('not a url')).toBe('not a url'));
});

const turn = (over: Partial<Turn> = {}): Turn => ({
  id: 1, question: 'q', files: [], phase: 'searching', sources: [], text: '', error: null, ...over,
});

describe('apply', () => {
  it('walks through a turn', () => {
    const t = turn();
    apply(t, { type: 'sources', sources: [{ url: 'u', title: 't', excerpt: 'e', date: null }] });
    expect(t.phase).toBe('writing');
    apply(t, { type: 'chunk', text: 'A [9]' });
    apply(t, { type: 'done', answer: 'A', usage: null });
    expect([t.phase, t.text]).toEqual(['done', 'A']);
  });
  it('ignores late events after stop', () => {
    const t = turn({ phase: 'stopped', text: 'part' });
    apply(t, { type: 'chunk', text: 'more' });
    expect(t.text).toBe('part');
  });
});

describe('history', () => {
  it('keeps answered turns only, last four', () => {
    const turns = [
      turn({ phase: 'error', question: 'bad' }),
      ...[1, 2, 3, 4, 5].map((i) => turn({ phase: 'done', question: `q${i}`, text: 'a' })),
    ];
    expect(history(turns).map((h) => h.question)).toEqual(['q2', 'q3', 'q4', 'q5']);
  });
});

describe('withSources', () => {
  it('appends sources as Markdown reference links so [n] stays clickable when pasted', () => {
    const out = withSources('Water boils at 90 °C [1][2].', [
      { url: 'https://a.com/x', title: 'Alpha' },
      { url: 'https://b.com', title: 'Say "hi"' },
    ]);
    expect(out).toBe(
      'Water boils at 90 °C [1][2].\n\n[1]: https://a.com/x "Alpha"\n[2]: https://b.com "Say \'hi\'"\n',
    );
  });

  it('leaves the text alone when there are no sources', () => {
    expect(withSources('Plain.', [])).toBe('Plain.');
  });
});
