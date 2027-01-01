<script lang="ts">
  import { onMount } from 'svelte';
  import { count, getStats, usd, type Period, type Stats } from './settings';

  let stats = $state<Stats | null>(null);
  let error = $state('');

  const NAMES: Record<string, string> = { perplexity: 'Perplexity', exa: 'Exa' };

  onMount(async () => {
    try {
      stats = await getStats();
    } catch (e) {
      error = String(e);
    }
  });

  function cost(p: Period) {
    if (p.missing_prices && p.cost_usd === 0) return '—';
    return usd(p.cost_usd) + (p.missing_prices ? '+' : '');
  }

  const periods = $derived(
    stats ? [['Today', stats.today], ['This month', stats.month], ['All time', stats.all_time]] as const : [],
  );
  const unpriced = $derived(stats ? stats.all_time.missing_prices : false);
</script>

{#if stats}
  <div class="periods">
    {#each periods as [label, p] (label)}
      <div class="period">
        <span class="label">{label}</span>
        <span class="big">{cost(p)}</span>
        <span class="sub">{p.searches} search{p.searches === 1 ? '' : 'es'}</span>
      </div>
    {/each}
  </div>

  <dl class="rows rule">
    <div><dt>Follow-ups</dt><dd>{count(stats.follow_ups)}</dd></div>
    <div>
      <dt>Answer tokens</dt>
      <dd>{stats.estimated ? '~' : ''}{count(stats.tokens_in)} in · {count(stats.tokens_out)} out</dd>
    </div>
    <div>
      <dt>Searches</dt>
      <dd>
        {#if stats.by_provider.length}
          {stats.by_provider.map(([id, n]) => `${NAMES[id] ?? id} ${count(n)}`).join(' · ')}
        {:else}
          None yet
        {/if}
      </dd>
    </div>
  </dl>

  <p class="foot">
    Worked out from Perplexity's published prices; your Perplexity bill is the final word.
    {#if stats.estimated}Token counts for stopped answers are estimates.{/if}
    {#if unpriced}“+” means some turns had no known price.{/if}
  </p>
{:else if error}
  <p class="error" role="alert">{error}</p>
{:else}
  <p class="foot">Loading…</p>
{/if}

<style>
  .periods { display: grid; grid-template-columns: repeat(3, 1fr); gap: 12px; }
  .period { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .label { font-size: 13px; color: var(--muted); }
  .big {
    font-size: 26px; font-weight: 700; line-height: 1.25; color: var(--fg);
    font-variant-numeric: tabular-nums; white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
  }
  .sub { font-size: 12.5px; color: var(--muted); }
  .rule { border-top: 1px solid var(--rule); padding-top: 16px; }
  .rows { margin: 0; display: flex; flex-direction: column; gap: 8px; font-size: 14px; }
  .rows div { display: flex; gap: 18px; align-items: baseline; }
  dt { width: 110px; flex-shrink: 0; font-size: 13px; color: var(--muted); }
  dd { margin: 0; color: var(--fg); font-variant-numeric: tabular-nums; }
  .foot { margin: 0; font-size: 12.5px; line-height: 1.45; color: var(--muted); }
  .error { margin: 0; font-size: 13px; color: var(--danger); }
</style>
