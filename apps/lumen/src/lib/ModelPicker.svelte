<script lang="ts">
  import { tick } from 'svelte';
  import { groupByMaker, isFree, money, split } from './models';
  import type { ModelInfo } from './settings';

  let { models, value, onpick }: { models: ModelInfo[]; value: string; onpick: (id: string) => void } = $props();

  const groups = $derived(groupByMaker(models));
  const flat = $derived(groups.flatMap((g) => g.items));
  const current = $derived(models.find((m) => m.id === value));

  let open = $state(false);
  let active = $state(0);
  let list = $state<HTMLElement>();
  let trigger = $state<HTMLButtonElement>();

  async function reveal() {
    await tick();
    list?.querySelector<HTMLElement>(`[data-i="${active}"]`)?.scrollIntoView({ block: 'nearest' });
  }

  async function show() {
    open = true;
    active = Math.max(0, flat.findIndex((m) => m.id === value));
    await reveal();
    list?.focus();
  }

  function close() {
    open = false;
    trigger?.focus();
  }

  function pick(id: string) {
    onpick(id);
    close();
  }

  function move(to: number) {
    active = (to + flat.length) % flat.length;
    reveal();
  }

  function onkey(e: KeyboardEvent) {
    switch (e.key) {
      case 'ArrowDown': e.preventDefault(); move(active + 1); break;
      case 'ArrowUp': e.preventDefault(); move(active - 1); break;
      case 'Home': e.preventDefault(); move(0); break;
      case 'End': e.preventDefault(); move(flat.length - 1); break;
      case 'Enter':
      case ' ': e.preventDefault(); pick(flat[active].id); break;
      case 'Escape': e.preventDefault(); e.stopPropagation(); close(); break;
      case 'Tab': open = false; break;
    }
  }
</script>

<div class="picker">
  <button bind:this={trigger} class="trigger" type="button" id="model"
    aria-haspopup="listbox" aria-expanded={open}
    onclick={() => (open ? close() : show())}>
    <span class="name">{split(value).name}</span>
    {#if current}
      <span class="maker">{split(current.id).maker}</span>
      <span class="price" class:free={isFree(current)}>
        {isFree(current) ? 'Free' : `${money(current.input)} · ${money(current.output)}`}
      </span>
    {:else}
      <span class="maker warn">Not available to this key</span>
    {/if}
    <svg class="chev" class:up={open} aria-hidden="true" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m6 9 6 6 6-6"/></svg>
  </button>

  {#if open}
    <div class="panel">
      <div class="head"><span>Model</span><span>In · out, per 1M tokens</span></div>
      <ul bind:this={list} role="listbox" aria-label="Models" tabindex="-1"
        aria-activedescendant={`model-opt-${active}`} onkeydown={onkey}>
        {#each groups as g (g.maker)}
          <li role="presentation" class="group">{g.maker}</li>
          {#each g.items as m (m.id)}
            {@const i = flat.indexOf(m)}
            <li id={`model-opt-${i}`} data-i={i} role="option" aria-selected={m.id === value}
              class:active={i === active}
              onclick={() => pick(m.id)} onkeydown={onkey} onmousemove={() => (active = i)}>
              <span class="tick" aria-hidden="true">{m.id === value ? '✓' : ''}</span>
              <span class="name">{split(m.id).name}</span>
              <span class="price" class:free={isFree(m)}>
                {isFree(m) ? 'Free' : `${money(m.input)} · ${money(m.output)}`}
              </span>
            </li>
          {/each}
        {/each}
      </ul>
    </div>
  {/if}
</div>

<style>
  .picker { display: flex; flex-direction: column; gap: 6px; }
  .trigger {
    display: flex; align-items: baseline; gap: 10px; width: 100%;
    background: var(--field); border: 0; border-radius: 6px; padding: 9px 12px;
    color: var(--fg); font-size: 14px; text-align: left; cursor: pointer;
  }
  .trigger:hover { background: var(--hover); }
  .trigger:focus-visible { outline: none; box-shadow: 0 0 0 1px var(--link); }
  .trigger .name { font-weight: 600; }
  .maker { color: var(--muted); font-size: 13px; }
  .maker.warn { color: var(--danger); }
  .trigger .price { margin-left: auto; }
  .price { color: var(--muted); font-size: 13px; font-variant-numeric: tabular-nums; white-space: nowrap; }
  .price.free { color: var(--link); }
  .chev { align-self: center; flex-shrink: 0; color: var(--muted); transition: transform 180ms var(--ease); }
  .chev.up { transform: rotate(180deg); }

  .panel { background: var(--field); border-radius: 8px; padding: 6px 0; }
  .head {
    display: flex; justify-content: space-between; padding: 2px 14px 6px;
    font-size: 11.5px; color: var(--muted); border-bottom: 1px solid var(--rule);
  }
  ul { list-style: none; margin: 0; padding: 4px 6px 0; max-height: 280px; overflow-y: auto; outline: none; }
  .group { padding: 10px 8px 4px 30px; font-size: 12px; font-weight: 600; color: var(--muted); }
  .group:first-child { padding-top: 4px; }
  [role='option'] {
    display: flex; align-items: baseline; gap: 8px; padding: 6px 8px; border-radius: 6px;
    font-size: 14px; color: var(--text-2); cursor: pointer;
  }
  [role='option'].active { background: var(--hover); color: var(--fg); }
  [role='option'][aria-selected='true'] { color: var(--fg); font-weight: 600; }
  .tick { width: 14px; flex-shrink: 0; font-size: 12px; color: var(--link); }
  [role='option'] .price { margin-left: auto; font-weight: 400; }
</style>
