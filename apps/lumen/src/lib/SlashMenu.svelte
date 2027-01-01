<script lang="ts" module>
  /** One line in the slash menu. `blocked` greys it out and says why. */
  export type Row = { key: string; label: string; hint: string; side?: string; blocked?: string | null };
</script>

<script lang="ts">
  import { tick } from 'svelte';

  /** The list above the question box while a slash command is typed. Keys stay in the box. */
  let { rows, active, empty, label, onpick, onhover }: {
    rows: Row[];
    active: number;
    /** Shown when nothing matches. */
    empty: string;
    label: string;
    onpick: (i: number) => void;
    onhover: (i: number) => void;
  } = $props();

  let list = $state<HTMLElement>();

  $effect(() => {
    active;
    tick().then(() => list?.querySelector('.active')?.scrollIntoView({ block: 'nearest' }));
  });
</script>

<div class="slash" role="presentation">
  {#if rows.length}
    <ul bind:this={list} id="slash-menu" role="listbox" aria-label={label}>
      {#each rows as r, i (r.key)}
        <!-- Clicks only: the keyboard works from the question box. -->
        <!-- svelte-ignore a11y_click_events_have_key_events -->
        <li id={`slash-${i}`} role="option" aria-selected={i === active} aria-disabled={!!r.blocked}
          class:active={i === active} class:blocked={!!r.blocked}
          onmousedown={(e) => e.preventDefault()} onclick={() => onpick(i)} onmousemove={() => onhover(i)}>
          <span class="label">{r.label}</span>
          <span class="hint">{r.blocked ?? r.hint}</span>
          {#if r.side}<span class="side">{r.side}</span>{/if}
        </li>
      {/each}
    </ul>
  {:else}
    <p class="empty">{empty}</p>
  {/if}
</div>

<style>
  .slash {
    position: absolute; left: 0; bottom: calc(100% + 10px); z-index: 20;
    width: min(420px, 100%); box-sizing: border-box; padding: 6px 0;
    background: var(--surface);
    -webkit-backdrop-filter: blur(28px) saturate(1.4); backdrop-filter: blur(28px) saturate(1.4);
    border-radius: 14px; box-shadow: 0 12px 32px rgb(0 0 0 / 0.45), 0 0 0 1px rgb(255 255 255 / 0.06);
  }
  ul { list-style: none; margin: 0; padding: 0 6px; max-height: 300px; overflow-y: auto; }
  li {
    display: flex; align-items: baseline; gap: 10px; padding: 7px 10px; border-radius: 6px;
    font-size: 13.5px; color: var(--text-2); cursor: pointer;
  }
  li.active { background: var(--hover); color: var(--fg); }
  .label { flex-shrink: 0; min-width: 72px; font-weight: 600; white-space: nowrap; }
  .hint { color: var(--muted); font-size: 12.5px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .side { margin-left: auto; color: var(--muted); font-size: 12.5px; font-variant-numeric: tabular-nums; white-space: nowrap; }
  li.blocked { cursor: default; }
  li.blocked .label { color: var(--muted); font-weight: 400; }
  .empty { margin: 0; padding: 7px 16px; font-size: 13px; color: var(--muted); }
</style>
