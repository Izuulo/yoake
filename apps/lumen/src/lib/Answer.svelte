<script lang="ts">
  import { openUrl } from '@tauri-apps/plugin-opener';
  import { prefs } from './prefs.svelte';
  import { domain, renderAnswer, withSources } from './render';
  import type { Turn } from './turns';

  let { turn, last = false, onretry, onsettings }: {
    turn: Turn;
    /** The newest answer; only it can be regenerated, since that replaces what follows. */
    last?: boolean;
    /** Asks again; `depth` overrides the default search for this one. */
    onretry: (depth?: 'fast' | 'deep') => void;
    onsettings: () => void;
  } = $props();

  let copied = $state(false);
  let root = $state<HTMLElement>();
  const html = $derived(renderAnswer(turn.text, turn.sources.length));
  const streaming = $derived(turn.phase === 'writing');

  const meta = $derived.by(() => {
    const n = turn.sources.length;
    const searched = `Searched ${n} source${n === 1 ? '' : 's'}`;
    switch (turn.phase) {
      case 'searching': return 'Searching…';
      case 'writing': {
        const step = turn.text ? 'Writing answer' : 'Thinking…';
        // Small talk is answered without searching.
        return n ? `${searched} · ${step}` : step;
      }
      default: return n ? searched : '';
    }
  });

  function open(url: string) {
    openUrl(url).catch((e) => console.error('lumen: could not open link', e));
  }

  function onclick(event: MouseEvent) {
    const a = (event.target as HTMLElement).closest('a');
    if (!a) return;
    event.preventDefault();
    const n = a.dataset.source;
    if (n) {
      const item = root?.querySelector<HTMLElement>(`[data-n="${n}"]`);
      item?.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
      item?.animate([{ background: 'var(--hover)' }, { background: 'transparent' }], { duration: 900 });
    } else if (/^https?:\/\//.test(a.href)) {
      open(a.href);
    }
  }

  let copyFailed = $state(false);
  async function copy() {
    try {
      await navigator.clipboard.writeText(withSources(turn.text, turn.sources));
      copied = true;
    } catch (e) {
      console.error('lumen: could not copy', e);
      copyFailed = true;
    }
    setTimeout(() => (copied = copyFailed = false), 1400);
  }

  /** The search this answer didn't default to, offered as a second way to regenerate. */
  const other = $derived(prefs.settings?.depth === 'deep' ? 'fast' : 'deep');
  const settled = $derived((turn.phase === 'done' || turn.phase === 'stopped') && !!turn.text.trim());
</script>

<!-- Clicks come from the links inside, which Enter also activates. -->
<!-- svelte-ignore a11y_no_noninteractive_element_interactions, a11y_click_events_have_key_events -->
<article bind:this={root} {onclick}>
  <h2>{turn.question}</h2>
  {#if turn.files.length}
    <ul class="files" aria-label="Attached files">
      {#each turn.files as f (f.name)}
        <li title={f.name}>
          <svg aria-hidden="true" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5"/></svg>
          <span>{f.name}</span>
        </li>
      {/each}
    </ul>
  {/if}
  {#if meta}<div class="meta" aria-live="polite">{meta}</div>{/if}

  {#if turn.text}
    <div class="answer" class:streaming>{@html html}</div>
  {:else if turn.phase === 'searching' || turn.phase === 'writing'}
    <div class="skeleton" aria-hidden="true"><span></span><span></span><span></span></div>
  {/if}

  {#if turn.phase === 'stopped'}
    <p class="status">Stopped</p>
  {:else if turn.error}
    <p class="status" role="alert">
      {turn.text && turn.error.kind === 'cut_off' ? 'Answer cut off' : turn.error.message}
      {#if turn.error.action === 'settings'}
        <button class="pill" onclick={onsettings}>Open settings</button>
      {:else if turn.error.action === 'retry'}
        <button class="pill" onclick={() => onretry()}>Retry</button>
      {/if}
    </p>
  {/if}

  {#if turn.sources.length && turn.phase !== 'searching'}
    <ol class="sources" aria-label="Sources">
      {#each turn.sources as s, i (s.url)}
        <li data-n={i + 1}>
          <a href={s.url} title={s.url}>
            <span class="n">{i + 1}</span> · <span class="dom">{domain(s.url)}</span> — {s.title}
          </a>
        </li>
      {/each}
    </ol>
  {/if}

  {#if settled}
    <div class="tools" role="toolbar" aria-label="Answer actions">
      <button class="tool" onclick={copy} aria-label="Copy"
        title={copyFailed ? "Couldn't copy" : copied ? 'Copied' : 'Copy the answer with its source links'}>
        {#if copied}
          <svg aria-hidden="true" width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>
        {:else}
          <svg aria-hidden="true" width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><rect x="8.5" y="8.5" width="12" height="12" rx="2.5"/><path d="M15.5 8.5V6a2.5 2.5 0 0 0-2.5-2.5H6A2.5 2.5 0 0 0 3.5 6v7A2.5 2.5 0 0 0 6 15.5h2.5"/></svg>
        {/if}
      </button>
      {#if last}
        <button class="tool" onclick={() => onretry()} aria-label="Regenerate" title="Regenerate">
          <svg aria-hidden="true" width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M20 11a8 8 0 1 0-2.3 5.7"/><path d="M20 4v7h-7"/></svg>
        </button>
        <button class="tool" onclick={() => onretry(other)}
          aria-label="Regenerate with {other === 'deep' ? 'Deep' : 'Fast'} search"
          title="Regenerate with {other === 'deep' ? 'Deep' : 'Fast'} search">
          {#if other === 'deep'}
            <svg aria-hidden="true" width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L21 21"/><path d="M10.5 7.5v6M7.5 10.5h6"/></svg>
          {:else}
            <svg aria-hidden="true" width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M13 3L5 13.5h6L10 21l8-10.5h-6z"/></svg>
          {/if}
        </button>
      {/if}
      {#if copied || copyFailed}<span class="flash" aria-live="polite">{copyFailed ? "Couldn't copy" : 'Copied'}</span>{/if}
    </div>
  {/if}
</article>

<style>
  article { display: flex; flex-direction: column; gap: 14px; }
  h2 { margin: 0; font-size: 15px; font-weight: 600; color: var(--fg); overflow-wrap: anywhere; white-space: pre-wrap; }
  .files { list-style: none; margin: -6px 0 0; padding: 0; display: flex; flex-wrap: wrap; gap: 6px; }
  .files li {
    display: flex; align-items: center; gap: 6px; max-width: 260px; padding: 3px 10px;
    border-radius: 8px; background: var(--pill); font-size: 12.5px; color: var(--text-2);
  }
  .files svg { flex-shrink: 0; color: var(--muted); }
  .files span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .meta { margin-top: -4px; font-size: 13px; color: var(--muted); }
  .answer { color: var(--text-2); overflow-wrap: anywhere; }
  .answer :global(p) { margin: 0 0 0.8em; }
  .answer :global(:last-child) { margin-bottom: 0; }
  .answer :global(ul), .answer :global(ol) { margin: 0 0 0.8em; padding-left: 1.3em; }
  .answer :global(li) { margin: 0.2em 0; }
  .answer :global(strong) { color: var(--fg); font-weight: 600; }
  .answer :global(h1), .answer :global(h2), .answer :global(h3), .answer :global(h4) {
    margin: 1em 0 0.4em; font-size: 15px; font-weight: 600; color: var(--fg);
  }
  .answer :global(code) {
    font-family: ui-monospace, 'JetBrains Mono', monospace; font-size: 13px;
    background: var(--field); border-radius: 4px; padding: 1px 5px;
  }
  .answer :global(pre) { background: var(--field); border-radius: 8px; padding: 10px 12px; overflow-x: auto; }
  .answer :global(pre code) { background: none; padding: 0; }
  .answer :global(a) { color: var(--link); text-decoration: none; }
  .answer :global(a:hover) { text-decoration: underline; }
  .answer :global(.cite) { font-size: 12.5px; vertical-align: 1px; margin-left: 2px; }
  .answer :global(table) { border-collapse: collapse; margin: 0 0 0.8em; font-size: 14px; }
  .answer :global(th), .answer :global(td) { border-bottom: 1px solid var(--rule); padding: 4px 10px 4px 0; text-align: left; }
  .answer.streaming :global(> :last-child)::after {
    content: ''; display: inline-block; width: 2px; height: 17px; margin-left: 2px;
    background: var(--primary); vertical-align: -3px; animation: blink 1s steps(2) infinite;
  }
  @keyframes blink { to { opacity: 0; } }

  .skeleton { display: flex; flex-direction: column; gap: 10px; }
  .skeleton span { height: 12px; border-radius: 4px; background: var(--field); animation: pulse 1.6s var(--ease) infinite; }
  .skeleton span:nth-child(1) { width: 92%; }
  .skeleton span:nth-child(2) { width: 78%; animation-delay: 120ms; }
  .skeleton span:nth-child(3) { width: 54%; animation-delay: 240ms; }
  @keyframes pulse { 50% { opacity: 0.45; } }

  .status { margin: 0; display: flex; align-items: center; gap: 12px; font-size: 13.5px; color: var(--muted); }
  .pill {
    border: 0; border-radius: 999px; padding: 3px 14px; cursor: pointer;
    background: var(--pill); color: var(--fg); font-size: 13px;
  }
  .pill:hover { background: var(--hover); }

  .sources {
    list-style: none; margin: 0; padding: 12px 0 0; border-top: 1px solid var(--rule);
    display: flex; flex-direction: column; gap: 2px; font-size: 13px;
  }
  .sources li { border-radius: 6px; margin: 0 -6px; padding: 0 6px; }
  .sources a {
    display: block; color: var(--muted); text-decoration: none;
    white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
  }
  .sources a:hover { color: var(--fg); }
  .sources .n { color: var(--link); font-variant-numeric: tabular-nums; }
  .sources .dom { color: var(--text-2); }

  .tools { display: flex; align-items: center; gap: 2px; margin: -6px 0 0 -6px; }
  .tool {
    display: grid; place-items: center; width: 28px; height: 28px; padding: 0;
    background: none; border: 0; border-radius: 7px; color: var(--muted); cursor: pointer;
    transition: background 120ms var(--ease), color 120ms var(--ease);
  }
  .tool:hover { background: var(--hover); color: var(--fg); }
  .tool:focus-visible { outline: 2px solid var(--primary); outline-offset: 1px; }
  .flash { margin-left: 6px; font-size: 12.5px; color: var(--muted); }
</style>
