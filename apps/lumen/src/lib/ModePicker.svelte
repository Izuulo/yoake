<script lang="ts">
  import { onMount, tick } from 'svelte';
  import { groupByMaker, priceLabel, split } from './models';
  import { prefs } from './prefs.svelte';
  import type { Settings } from './settings';

  /** The model and Fast/Deep search, chosen from the question box. Saved as the defaults. */
  let { onsettings }: { onsettings: () => void } = $props();

  const DEPTHS: { id: Settings['depth']; label: string; hint: string }[] = [
    { id: 'fast', label: 'Fast', hint: 'Quick search, shorter page text' },
    { id: 'deep', label: 'Deep', hint: 'Fuller search, twice the page text' },
  ];

  let open = $state(false);
  let active = $state(0);
  let root = $state<HTMLElement>();
  let list = $state<HTMLElement>();
  let trigger = $state<HTMLButtonElement>();

  const settings = $derived(prefs.settings);
  const groups = $derived(groupByMaker(prefs.models));
  const flat = $derived(groups.flatMap((g) => g.items));
  const label = $derived(settings ? split(settings.perplexity_model).name : '');
  const depth = $derived(DEPTHS.find((d) => d.id === settings?.depth) ?? DEPTHS[0]);

  onMount(() => {
    if (!prefs.settings) prefs.load();
  });

  async function reveal() {
    await tick();
    list?.querySelector<HTMLElement>(`[data-i="${active}"]`)?.scrollIntoView({ block: 'nearest' });
  }

  async function show() {
    open = true;
    await prefs.loadModels();
    active = Math.max(0, flat.findIndex((m) => m.id === settings?.perplexity_model));
    await reveal();
  }

  function close(refocus = true) {
    open = false;
    if (refocus) trigger?.focus();
  }

  function pick(id: string) {
    prefs.update({ perplexity_model: id });
    close();
  }

  function move(to: number) {
    if (!flat.length) return;
    active = (to + flat.length) % flat.length;
    reveal();
  }

  function onkeydown(e: KeyboardEvent) {
    switch (e.key) {
      case 'ArrowDown': e.preventDefault(); move(active + 1); break;
      case 'ArrowUp': e.preventDefault(); move(active - 1); break;
      case 'Enter':
        if (document.activeElement?.closest('[role="radiogroup"]')) return;
        e.preventDefault();
        if (flat[active]) pick(flat[active].id);
        break;
      // Escape closes the picker without also stopping an answer.
      case 'Escape': e.preventDefault(); e.stopPropagation(); close(); break;
    }
  }

  function onpointerdown(e: PointerEvent) {
    if (open && root && !root.contains(e.target as Node)) close(false);
  }
</script>

<svelte:window {onpointerdown} />

<div class="mode" bind:this={root}>
  <button bind:this={trigger} type="button" class="trigger" aria-haspopup="dialog" aria-expanded={open}
    title="Model and search depth" onclick={() => (open ? close() : show())}>
    {#if settings}
      <span class="model">{label}</span><span class="dot" aria-hidden="true">·</span><span>{depth.label}</span>
    {/if}
    <svg class="chev" class:up={open} aria-hidden="true" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m6 15 6-6 6 6"/></svg>
  </button>

  {#if open}
    <!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
    <div class="panel" role="dialog" aria-label="Model and search depth" tabindex="-1" {onkeydown}>
      <div role="radiogroup" aria-label="Search depth" class="depths">
        {#each DEPTHS as d (d.id)}
          <button type="button" role="radio" aria-checked={settings?.depth === d.id} class="depth"
            onclick={() => prefs.update({ depth: d.id })}>
            <span class="word">{d.label}</span>
            <span class="hint">{d.hint}</span>
          </button>
        {/each}
      </div>

      <div class="head"><span>Model</span><span>In · out, per 1M tokens</span></div>
      {#if flat.length}
        <ul bind:this={list} role="listbox" aria-label="Models" tabindex="0"
          aria-activedescendant={`mode-opt-${active}`}>
          {#each groups as g (g.maker)}
            <li role="presentation" class="group">{g.maker}</li>
            {#each g.items as m (m.id)}
              {@const i = flat.indexOf(m)}
              <!-- svelte-ignore a11y_click_events_have_key_events -->
              <li id={`mode-opt-${i}`} data-i={i} role="option" aria-selected={m.id === settings?.perplexity_model}
                class:active={i === active} onclick={() => pick(m.id)} onmousemove={() => (active = i)}>
                <span class="tick" aria-hidden="true">{m.id === settings?.perplexity_model ? '✓' : ''}</span>
                <span class="name">{split(m.id).name}</span>
                <span class="price">{priceLabel(m)}</span>
              </li>
            {/each}
          {/each}
        </ul>
      {:else}
        <p class="note">
          {#if prefs.modelsNote === 'Loading models…'}
            Loading models…
          {:else}
            {prefs.modelsNote || 'No models for this key.'}
            <button type="button" class="link" onclick={() => { close(false); onsettings(); }}>Open settings</button>
          {/if}
        </p>
      {/if}
    </div>
  {/if}
</div>

<style>
  .mode { position: relative; flex-shrink: 0; }
  .trigger {
    display: flex; align-items: center; gap: 5px; max-width: 240px;
    background: none; border: 0; border-radius: 999px; padding: 6px 10px;
    color: var(--muted); font-size: 12.5px; cursor: pointer; white-space: nowrap;
  }
  .trigger:hover, .trigger[aria-expanded='true'] { background: var(--hover); color: var(--fg); }
  .trigger:focus-visible { outline: 1px solid var(--link); outline-offset: -1px; }
  .model { overflow: hidden; text-overflow: ellipsis; }
  .dot { opacity: 0.6; }
  .chev { flex-shrink: 0; transition: transform 180ms var(--ease); }
  .chev.up { transform: rotate(180deg); }

  .panel {
    position: absolute; right: -52px; bottom: calc(100% + 14px); z-index: 20;
    width: 340px; box-sizing: border-box; padding: 8px 0 6px;
    background: var(--surface);
    -webkit-backdrop-filter: blur(28px) saturate(1.4); backdrop-filter: blur(28px) saturate(1.4);
    border-radius: 14px; box-shadow: 0 12px 32px rgb(0 0 0 / 0.45), 0 0 0 1px rgb(255 255 255 / 0.06);
    outline: none;
  }
  .depths { display: flex; flex-direction: column; padding: 0 6px 6px; border-bottom: 1px solid var(--rule); }
  .depth {
    display: flex; align-items: baseline; gap: 10px; padding: 7px 10px; border: 0; border-radius: 6px;
    background: none; text-align: left; cursor: pointer; color: var(--muted);
  }
  .depth:hover { background: var(--hover); }
  .depth:focus-visible { outline: 1px solid var(--link); outline-offset: -1px; }
  .depth .word { width: 38px; font-size: 14px; }
  .depth .hint { font-size: 12.5px; }
  .depth[aria-checked='true'] .word { color: var(--fg); font-weight: 700; }

  .head {
    display: flex; justify-content: space-between; padding: 10px 16px 4px;
    font-size: 11.5px; color: var(--muted);
  }
  ul { list-style: none; margin: 0; padding: 0 6px; max-height: 300px; overflow-y: auto; outline: none; }
  ul:focus-visible { box-shadow: inset 0 0 0 1px var(--link); border-radius: 6px; }
  .group { padding: 8px 8px 3px 30px; font-size: 12px; font-weight: 600; color: var(--muted); }
  [role='option'] {
    display: flex; align-items: baseline; gap: 8px; padding: 6px 8px; border-radius: 6px;
    font-size: 13.5px; color: var(--text-2); cursor: pointer;
  }
  [role='option'].active { background: var(--hover); color: var(--fg); }
  [role='option'][aria-selected='true'] { color: var(--fg); font-weight: 600; }
  .tick { width: 14px; flex-shrink: 0; font-size: 12px; color: var(--link); }
  .name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .price { margin-left: auto; font-weight: 400; color: var(--muted); font-size: 12.5px; font-variant-numeric: tabular-nums; white-space: nowrap; }
  .note { margin: 0; padding: 8px 16px 6px; font-size: 13px; color: var(--muted); display: flex; gap: 10px; align-items: baseline; flex-wrap: wrap; }
  .link { background: none; border: 0; padding: 0; color: var(--link); cursor: pointer; font-size: 13px; }
</style>
