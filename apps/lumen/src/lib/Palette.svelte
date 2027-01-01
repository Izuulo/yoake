<script lang="ts">
  import { onMount, tick } from 'svelte';
  import { cubicOut } from 'svelte/easing';
  import { fade } from 'svelte/transition';
  import { askedLabel, highlight, searchHistory, type HistoryRow } from './history';

  let {
    current,
    onopen,
    ondelete,
    onclose,
  }: {
    current: number;
    onopen: (id: number) => void;
    ondelete: (id: number) => Promise<void>;
    onclose: () => void;
  } = $props();

  let filter = $state('');
  let rows = $state<HistoryRow[]>([]);
  let total = $state(0);
  let selected = $state(0);
  /** The chat waiting for a second Del (or ×) before it's deleted. */
  let confirming = $state<number | null>(null);
  let error = $state('');
  let loaded = $state(false);
  let input = $state<HTMLInputElement>();
  let list = $state<HTMLElement>();
  /** Only the newest search's answer is shown, so fast typing can't show stale rows. */
  let asked = 0;

  async function load() {
    const mine = ++asked;
    try {
      const page = await searchHistory(filter);
      if (mine !== asked) return;
      rows = page.rows;
      total = page.total;
      error = '';
    } catch (e) {
      if (mine === asked) error = String(e);
    } finally {
      if (mine === asked) loaded = true;
    }
    selected = Math.min(selected, Math.max(rows.length - 1, 0));
  }

  onMount(() => {
    input?.focus();
    load();
  });

  function oninput() {
    selected = 0;
    confirming = null;
    load();
  }

  async function move(by: number) {
    if (!rows.length) return;
    confirming = null;
    selected = (selected + by + rows.length) % rows.length;
    await tick();
    list?.querySelector('[aria-selected="true"]')?.scrollIntoView({ block: 'nearest' });
  }

  function open(row: HistoryRow | undefined) {
    if (!row) return;
    onopen(row.id);
    onclose();
  }

  async function remove(row: HistoryRow | undefined) {
    if (!row) return;
    if (confirming !== row.id) {
      confirming = row.id;
      return;
    }
    confirming = null;
    await ondelete(row.id);
    await load();
  }

  function onkeydown(event: KeyboardEvent) {
    // Keep these keys away from the window's shortcuts (Esc there stops an answer).
    event.stopPropagation();
    switch (event.key) {
      case 'ArrowDown': event.preventDefault(); move(1); break;
      case 'ArrowUp': event.preventDefault(); move(-1); break;
      case 'Enter': event.preventDefault(); open(rows[selected]); break;
      case 'Delete': event.preventDefault(); remove(rows[selected]); break;
      case 'Escape':
        event.preventDefault();
        if (confirming !== null) confirming = null;
        else onclose();
        break;
      case 'k': case 'K':
        if (event.ctrlKey) { event.preventDefault(); onclose(); }
        break;
    }
  }

  const count = $derived(
    filter.trim() ? `${rows.length} of ${total}` : `${total} ${total === 1 ? 'chat' : 'chats'}`,
  );

  const still = typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches;

  function appear(_node: Element, { out = false } = {}) {
    return {
      duration: still ? 0 : out ? 120 : 180,
      easing: cubicOut,
      css: (t: number) => `
        opacity: ${t};
        transform: translateY(${(1 - t) * -6}px) scale(${0.97 + t * 0.03});`,
    };
  }
</script>

<div class="scrim" aria-hidden="true" onclick={onclose} transition:fade={{ duration: still ? 0 : 160 }}></div>

<div class="palette" role="dialog" aria-modal="true" aria-label="History" tabindex="-1"
  {onkeydown} in:appear out:appear={{ out: true }}>
  <div class="search">
    <svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/></svg>
    <input bind:this={input} bind:value={filter} {oninput} placeholder="Search history"
      spellcheck="false" autocomplete="off" role="combobox" aria-expanded="true"
      aria-controls="history-rows" aria-activedescendant={rows[selected] ? `history-${rows[selected].id}` : undefined} />
    <span class="count" aria-live="polite">{loaded ? count : ''}</span>
  </div>

  <ul id="history-rows" class="rows" role="listbox" aria-label="Chats" bind:this={list}>
    {#each rows as row, i (row.id)}
      <li id={`history-${row.id}`} role="option" aria-selected={i === selected}
        class:current={row.id === current} class:confirming={confirming === row.id}
        onpointermove={() => { if (selected !== i) { selected = i; confirming = null; } }}>
        <button class="open" tabindex="-1" onclick={() => open(row)}>
          <span class="question">
            {#each highlight(row.question, filter) as part, p (p)}
              {#if part.match}<b>{part.text}</b>{:else}{part.text}{/if}
            {/each}
          </span>
          <span class="meta">
            {#if confirming === row.id}
              Press Del again to delete · Esc to keep
            {:else}
              {askedLabel(row.updated_at)} · {row.turns} {row.turns === 1 ? 'turn' : 'turns'}
            {/if}
          </span>
        </button>
        <button class="remove" tabindex="-1"
          aria-label={confirming === row.id ? 'Delete this chat' : 'Remove'}
          title={confirming === row.id ? 'Click again to delete' : 'Remove'}
          onclick={() => remove(row)}>
          <svg aria-hidden="true" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M6 6l12 12M18 6 6 18"/></svg>
        </button>
      </li>
    {:else}
      {#if loaded && !error}
        <li class="empty" role="presentation">{filter.trim() ? 'No chats match' : 'No chats yet'}</li>
      {/if}
    {/each}
  </ul>

  {#if error}<p class="error" role="alert">{error}</p>{/if}

  <p class="keys" aria-hidden="true">↑↓ move · Enter open · Del remove · Esc close</p>
</div>

<style>
  .scrim {
    position: absolute; inset: 0; z-index: 11; border-radius: inherit;
    background: rgb(0 0 0 / 0.18);
    -webkit-backdrop-filter: blur(6px); backdrop-filter: blur(6px);
  }
  .palette {
    position: absolute; z-index: 12; top: 14%; left: 50%; translate: -50% 0;
    width: min(560px, calc(100% - 32px)); max-height: 66%; box-sizing: border-box;
    display: flex; flex-direction: column; overflow: hidden;
    background: var(--surface);
    -webkit-backdrop-filter: blur(28px) saturate(1.4); backdrop-filter: blur(28px) saturate(1.4);
    border-radius: 14px; outline: none;
    box-shadow: 0 12px 32px rgb(0 0 0 / 0.45), 0 0 0 1px rgb(255 255 255 / 0.06);
  }
  .search {
    display: flex; align-items: center; gap: 10px; padding: 14px 16px;
    border-bottom: 1px solid var(--rule); color: var(--muted);
  }
  .search input {
    flex: 1; min-width: 0; background: none; border: 0; outline: none; padding: 0;
    color: var(--fg); font: inherit; font-size: 15px;
  }
  .search input::placeholder { color: var(--muted); }
  .count { font-size: 12.5px; font-variant-numeric: tabular-nums; white-space: nowrap; }
  .rows { list-style: none; margin: 0; padding: 6px; overflow-y: auto; flex: 1 1 auto; min-height: 0; }
  li[role='option'] {
    display: flex; align-items: center; border-radius: 8px;
    transition: background 180ms cubic-bezier(0.16, 1, 0.3, 1);
  }
  li[aria-selected='true'] { background: var(--hover); }
  .open {
    flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 3px; text-align: left;
    background: none; border: 0; padding: 9px 4px 9px 12px; color: var(--text-2); cursor: pointer; font: inherit;
  }
  .open:active { transform: scale(0.99); opacity: 0.85; }
  .question {
    font-size: 14px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
  }
  li[aria-selected='true'] .question, li.current .question { color: var(--fg); }
  .question b { color: var(--fg); font-weight: 700; }
  .meta { font-size: 12.5px; color: var(--muted); }
  li.confirming .meta { color: var(--danger); }
  .remove {
    flex: none; width: 30px; height: 30px; margin-right: 6px; border: 0; border-radius: 6px;
    display: flex; align-items: center; justify-content: center;
    background: none; color: var(--muted); cursor: pointer; opacity: 0;
  }
  li[aria-selected='true'] .remove, li.confirming .remove { opacity: 1; }
  .remove:hover, li.confirming .remove { color: var(--danger); }
  .empty { padding: 18px 12px; font-size: 13px; color: var(--muted); }
  .error { margin: 0; padding: 0 18px 10px; font-size: 13px; color: var(--danger); }
  .keys {
    margin: 0; padding: 9px 16px 10px; border-top: 1px solid var(--rule);
    font-size: 12px; color: var(--muted);
  }
</style>
