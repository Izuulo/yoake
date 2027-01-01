import DOMPurify from 'dompurify';
import { marked } from 'marked';

/**
 * Turns `[n]` citations into links, for n between 1 and `count`. Leaves Markdown
 * links (`[1](…)`) and anything inside code spans or fences alone.
 */
export function linkCitations(text: string, count: number): string {
  return text
    .split(/(```[\s\S]*?(?:```|$)|`[^`\n]*`)/)
    .map((part, i) =>
      i % 2 === 1
        ? part
        : part.replace(/\[(\d{1,2})\](?!\()/g, (whole, n: string) => {
            const k = Number(n);
            return k >= 1 && k <= count
              ? `<a class="cite" href="#source-${k}" data-source="${k}">[${k}]</a>`
              : whole;
          }),
    )
    .join('');
}

/** Answer Markdown to safe HTML. The model's text is untrusted, so it is always sanitized. */
export function renderAnswer(text: string, count: number): string {
  const html = marked.parse(linkCitations(text, count), { async: false, gfm: true, breaks: false });
  return DOMPurify.sanitize(html, {
    ALLOWED_ATTR: ['href', 'class', 'data-source', 'title'],
    FORBID_TAGS: ['img', 'style', 'iframe', 'form', 'input'],
  });
}

export function domain(url: string): string {
  try {
    return new URL(url).hostname.replace(/^www\./, '');
  } catch {
    return url;
  }
}

/**
 * The answer as Markdown with its sources as reference links (`[1]: url "title"`),
 * so pasted `[n]` citations still lead to the pages.
 */
export function withSources(text: string, sources: { url: string; title: string }[]): string {
  if (!sources.length) return text;
  const refs = sources
    .map((s, i) => `[${i + 1}]: ${s.url} "${s.title.replace(/"/g, "'").replace(/\s+/g, ' ').trim()}"`)
    .join('\n');
  return `${text.trimEnd()}\n\n${refs}\n`;
}
