import type { ModelInfo } from './settings';

const MAKERS: Record<string, string> = {
  google: 'Google', perplexity: 'Perplexity', xai: 'xAI', amazon: 'Amazon',
  openai: 'OpenAI', anthropic: 'Anthropic', meta: 'Meta', mistral: 'Mistral',
};

/** "google/gemini-3.5-flash" → { maker: "Google", name: "gemini-3.5-flash" }. */
export function split(id: string) {
  const slash = id.indexOf('/');
  const maker = slash > 0 ? id.slice(0, slash) : '';
  return { maker: MAKERS[maker] ?? maker.charAt(0).toUpperCase() + maker.slice(1), name: id.slice(slash + 1) };
}

export function money(n: number | null) {
  return n == null ? '—' : `$${n.toFixed(2)}`;
}

export const isFree = (m: ModelInfo) => m.input === 0 && m.output === 0;

/** "In · out" per 1M tokens, or "Free". */
export const priceLabel = (m: ModelInfo) => (isFree(m) ? 'Free' : `${money(m.input)} · ${money(m.output)}`);

/** Models grouped by maker, in catalogue order. */
export function groupByMaker(models: ModelInfo[]) {
  const out: { maker: string; items: ModelInfo[] }[] = [];
  for (const m of models) {
    const { maker } = split(m.id);
    let g = out.find((x) => x.maker === maker);
    if (!g) out.push((g = { maker, items: [] }));
    g.items.push(m);
  }
  return out;
}
