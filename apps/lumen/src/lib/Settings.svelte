<script lang="ts">
  import { onDestroy, onMount } from 'svelte';
  import { cubicOut } from 'svelte/easing';
  import { OPACITY_DEFAULT, OPACITY_MAX, OPACITY_MIN, savedOpacity, setOpacity } from './appearance';
  import ModelPicker from './ModelPicker.svelte';
  import { prefs } from './prefs.svelte';
  import StatsView from './StatsView.svelte';
  import {
    clearKey, keyStatus, PERSONALITY_MAX, setKey, sourceLabel,
    type KeySource, type ProviderId, type Settings,
  } from './settings';

  type Section = 'general' | 'personality' | 'appearance' | 'keys' | 'usage';
  /** `start` picks the page Settings opens on. */
  let { onclose, start = 'general' }: { onclose: () => void; start?: Section } = $props();

  const SECTIONS: { id: Section; label: string }[] = [
    { id: 'general', label: 'General' },
    { id: 'personality', label: 'Personality' },
    { id: 'appearance', label: 'Appearance' },
    { id: 'keys', label: 'Keys' },
    { id: 'usage', label: 'Usage' },
  ];
  const KEYS: { id: ProviderId; label: string; env: string; placeholder: string }[] = [
    { id: 'perplexity', label: 'Perplexity API key', env: 'PERPLEXITY_API_KEY', placeholder: 'pplx-…' },
  ];
  const DEPTHS: { id: Settings['depth']; label: string; hint: string }[] = [
    { id: 'fast', label: 'Fast', hint: 'Quick search, shorter page text' },
    { id: 'deep', label: 'Deep', hint: 'Fuller search, twice the page text' },
  ];
  const PRESETS: { label: string; text: string }[] = [
    { label: 'Concise', text: 'Keep answers short: a few sentences or a tight list. Skip preamble and summaries.' },
    { label: 'Explain simply', text: 'Explain things simply, as to a curious beginner. Define jargon the first time it comes up.' },
    { label: 'Thorough', text: 'Be thorough: cover the main points, trade-offs and caveats, with headings when the answer is long.' },
  ];

  // Settings mounts fresh each time it opens, so the starting page only matters once.
  // svelte-ignore state_referenced_locally
  let section = $state<Section>(start);
  let status = $state<Partial<Record<ProviderId, KeySource>>>({});
  let drafts = $state<Record<ProviderId, string>>({ perplexity: '' });
  let keyError = $state('');
  let personality = $state('');
  let personalityNote = $state('');
  let opacity = $state(savedOpacity());
  let saveTimer: ReturnType<typeof setTimeout> | undefined;

  const settings = $derived(prefs.settings);
  const perplexityReady = $derived(status.perplexity === 'keyring' || status.perplexity === 'env');

  onMount(async () => {
    if (!prefs.settings) await prefs.load();
    personality = prefs.settings?.personality ?? '';
    try {
      status = await keyStatus();
    } catch (e) {
      keyError = String(e);
    }
    if (perplexityReady) prefs.loadModels();
  });

  // Closing mid-typing still keeps what was written.
  onDestroy(() => {
    if (saveTimer) savePersonality();
  });

  async function refreshStatus() {
    status = await keyStatus();
  }

  async function saveKey(id: ProviderId) {
    const key = drafts[id].trim();
    if (!key) return;
    try {
      await setKey(id, key);
      drafts[id] = '';
      keyError = '';
      await refreshStatus();
      if (id === 'perplexity') prefs.loadModels(true);
    } catch (e) {
      keyError = String(e);
    }
  }

  async function removeKey(id: ProviderId) {
    try {
      await clearKey(id);
      await refreshStatus();
      if (id === 'perplexity') prefs.clearModels();
    } catch (e) {
      keyError = String(e);
    }
  }

  /** Saves a moment after typing stops. */
  function typed() {
    personalityNote = '';
    clearTimeout(saveTimer);
    saveTimer = setTimeout(savePersonality, 600);
  }

  async function savePersonality() {
    clearTimeout(saveTimer);
    saveTimer = undefined;
    if (personality === (prefs.settings?.personality ?? '')) return;
    await prefs.update({ personality });
    personalityNote = prefs.error ? '' : 'Saved';
  }

  function usePreset(text: string) {
    personality = text;
    savePersonality();
  }

  function onopacity(e: Event) {
    opacity = setOpacity(Number((e.target as HTMLInputElement).value) / 100);
  }

  const still = typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches;

  /** Opens over the window: a small scale-up with fade and un-blur. */
  function appear(_node: Element, { out = false } = {}) {
    return {
      duration: still ? 0 : out ? 140 : 200,
      easing: cubicOut,
      css: (t: number) => `
        opacity: ${t};`,
    };
  }

  function onkeydown(event: KeyboardEvent) {
    if (event.key === 'Escape' && !event.defaultPrevented) onclose();
  }
</script>

<svelte:window {onkeydown} />

<section class="page" aria-label="Settings" in:appear out:appear={{ out: true }}>
  <div class="drag" data-tauri-drag-region></div>
  <nav aria-label="Settings sections">
    <button class="back" onclick={onclose} title="Back to chat (Esc)">
      <svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m15 18-6-6 6-6"/></svg>
      Back to chat
    </button>
    {#each SECTIONS as s (s.id)}
      <button class="section" aria-current={section === s.id ? 'page' : undefined}
        onclick={() => (section = s.id)}>{s.label}</button>
    {/each}
  </nav>

  <div class="content">
    <div class="inner">
      {#if section === 'general'}
        <h2>General</h2>
        {#if settings}
          <div class="field">
            <span class="label">Model {#if prefs.modelsNote === 'Loading models…'}<span>{prefs.modelsNote}</span>{/if}</span>
            {#if prefs.models.length}
              <ModelPicker models={prefs.models} value={settings.perplexity_model}
                onpick={(id) => prefs.update({ perplexity_model: id })} />
            {:else}
              <input value={settings.perplexity_model} disabled aria-label="Model"
                title={perplexityReady ? '' : 'Add a Perplexity key to pick a model'} />
            {/if}
            {#if prefs.modelsNote && prefs.modelsNote !== 'Loading models…'}
              <p class="note bad" role="status">{prefs.modelsNote}</p>
            {:else}
              <p class="note">Also in the question box, next to Send.</p>
            {/if}
          </div>

          <div class="field">
            <span class="label" id="depth-label">Search depth</span>
            <div role="radiogroup" aria-labelledby="depth-label" class="options">
              {#each DEPTHS as d (d.id)}
                <button role="radio" class="option" aria-checked={settings.depth === d.id}
                  onclick={() => prefs.update({ depth: d.id })}>
                  <span class="word">{d.label}</span><span class="hint">{d.hint}</span>
                </button>
              {/each}
            </div>
          </div>

          <div class="field">
            <span class="label" id="results-label">Results per search</span>
            <div role="radiogroup" aria-labelledby="results-label" class="words">
              {#each [3, 4, 5] as n (n)}
                <button role="radio" class="w" aria-checked={settings.results === n}
                  onclick={() => prefs.update({ results: n })}>{n}</button>
              {/each}
            </div>
          </div>
        {/if}

      {:else if section === 'personality'}
        <h2>Personality</h2>
        <p class="lead">Instructions sent with every question, for tone, length and style. Lumen still cites its sources.</p>
        <div class="field">
          <label class="label" for="personality">
            Your instructions
            <span>{personalityNote || `${personality.length} / ${PERSONALITY_MAX}`}</span>
          </label>
          <textarea id="personality" rows="8" maxlength={PERSONALITY_MAX} spellcheck="true"
            placeholder="For example: Answer in British English. Keep it short and use metric units."
            bind:value={personality} oninput={typed} onblur={savePersonality}></textarea>
        </div>
        <div class="presets">
          <span class="label">Start from</span>
          {#each PRESETS as p (p.label)}
            <button class="w" onclick={() => usePreset(p.text)}>{p.label}</button>
          {/each}
          {#if personality}
            <button class="w" onclick={() => usePreset('')}>Clear</button>
          {/if}
        </div>

      {:else if section === 'appearance'}
        <h2>Appearance</h2>
        <div class="field">
          <label class="label" for="opacity">
            Window opacity <span>{Math.round(opacity * 100)}%</span>
          </label>
          <div class="slider">
            <input id="opacity" type="range" min={OPACITY_MIN * 100} max={OPACITY_MAX * 100} step="1"
              value={Math.round(opacity * 100)} oninput={onopacity} />
            {#if Math.round(opacity * 100) !== Math.round(OPACITY_DEFAULT * 100)}
              <button class="w" onclick={() => (opacity = setOpacity(OPACITY_DEFAULT))}>Reset</button>
            {/if}
          </div>
          <p class="note">How much of the desktop shows through. Colours follow your kitty theme.</p>
        </div>

      {:else if section === 'keys'}
        <h2>Keys</h2>
        {#each KEYS as k (k.id)}
          <div class="field">
            <label class="label" for={`key-${k.id}`}>
              {k.label}
              <span class:unset={status[k.id] === 'not_set'} class:bad={status[k.id] === 'unavailable'}>
                {sourceLabel(status[k.id], k.env)}
              </span>
            </label>
            <div class="row">
              <input id={`key-${k.id}`} type="password" autocomplete="off" spellcheck="false"
                placeholder={status[k.id] === 'keyring' ? 'Paste a new key to replace it' : k.placeholder}
                bind:value={drafts[k.id]}
                onkeydown={(e) => e.key === 'Enter' && saveKey(k.id)} />
              {#if drafts[k.id].trim()}
                <button class="pill" onclick={() => saveKey(k.id)}>Save</button>
              {:else if status[k.id] === 'keyring'}
                <button class="pill quiet" onclick={() => removeKey(k.id)}>Remove</button>
              {/if}
            </div>
            <p class="note">Keys are stored in your system keyring, never on disk.</p>
          </div>
        {/each}
        {#if keyError}<p class="note bad" role="alert">{keyError}</p>{/if}

      {:else}
        <h2>Usage</h2>
        <StatsView />
      {/if}

      {#if prefs.error && section !== 'usage'}<p class="note bad" role="alert">{prefs.error}</p>{/if}
    </div>
  </div>
</section>

<style>
  /* Takes the whole window on one tint, so the nav reads as part of the page
     rather than a see-through panel floating over it. */
  .page {
    position: absolute; inset: 0; z-index: 10; display: flex; overflow: hidden;
    background: var(--bg-main);
  }
  .drag { position: absolute; top: 0; left: 0; right: 0; height: 14px; z-index: 1; }
  nav {
    width: 248px; flex-shrink: 0; box-sizing: border-box; padding: 16px;
    display: flex; flex-direction: column; gap: 2px;
  }
  .back {
    display: flex; align-items: center; gap: 6px; align-self: flex-start;
    background: none; border: 0; border-radius: 999px; padding: 8px 12px 8px 8px;
    color: var(--muted); cursor: pointer; font-size: 13.5px;
  }
  .back:hover { background: var(--hover); color: var(--fg); }
  .back + .section { margin-top: 14px; }
  .section {
    text-align: left; background: none; border: 0; border-radius: 8px; padding: 7px 12px;
    color: var(--muted); cursor: pointer; font-size: 14px;
  }
  .section:hover { background: var(--hover); color: var(--fg); }
  .section[aria-current='page'] { color: var(--fg); font-weight: 700; }
  button:focus-visible, input:focus-visible, textarea:focus-visible { outline: none; box-shadow: 0 0 0 1px var(--link); }

  .content {
    flex: 1; min-width: 0; overflow-y: auto;
    box-shadow: inset 1px 0 0 var(--rule);
  }
  .inner {
    width: min(600px, 100% - 64px); margin: 0 auto; padding: 56px 0 48px;
    display: flex; flex-direction: column; gap: 26px;
  }
  h2 { margin: 0; font-size: 22px; font-weight: 600; color: var(--fg); }
  .lead { margin: -12px 0 0; font-size: 14px; color: var(--muted); }
  .field { display: flex; flex-direction: column; gap: 8px; }
  .label { font-size: 13px; color: var(--muted); display: flex; justify-content: space-between; gap: 12px; }
  .label .unset { color: var(--fg); }
  .bad { color: var(--danger) !important; }
  .row { display: flex; gap: 8px; }
  input:not([type='range']), textarea {
    flex-grow: 1; min-width: 0; background: var(--field); border: 0; border-radius: 8px;
    padding: 10px 12px; color: var(--fg); font: inherit; font-size: 14px; outline: none;
  }
  textarea { resize: vertical; min-height: 140px; line-height: 1.55; }
  input:disabled { opacity: 0.6; }
  input::placeholder, textarea::placeholder { color: var(--muted); }
  .note { margin: 0; font-size: 12.5px; line-height: 1.45; color: var(--muted); }

  .options { display: flex; flex-direction: column; gap: 2px; margin: 0 -10px; }
  .option {
    display: flex; align-items: baseline; gap: 14px; padding: 7px 10px; border: 0; border-radius: 8px;
    background: none; text-align: left; cursor: pointer; color: var(--muted);
  }
  .option:hover { background: var(--hover); }
  .option .word { width: 40px; font-size: 14px; }
  .option .hint { font-size: 13px; }
  .option[aria-checked='true'] .word { color: var(--fg); font-weight: 700; }
  .words, .presets { display: flex; align-items: baseline; gap: 18px; flex-wrap: wrap; }
  .presets .label { margin-right: 2px; }
  .w { background: none; border: 0; padding: 0; color: var(--muted); cursor: pointer; font-size: 14px; border-radius: 4px; }
  .w:hover { color: var(--fg); }
  .w[aria-checked='true'] { color: var(--fg); font-weight: 700; }

  .slider { display: flex; align-items: center; gap: 18px; }
  input[type='range'] { flex: 1; accent-color: var(--fg); cursor: pointer; }

  .pill {
    border: 0; border-radius: 999px; padding: 0 16px; cursor: pointer;
    background: var(--primary); color: var(--ink); font-size: 13.5px;
  }
  .pill.quiet { background: var(--pill); color: var(--muted); }
  .pill.quiet:hover { color: var(--danger); }
</style>
