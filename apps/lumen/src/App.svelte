<script lang="ts">
  import { onMount, tick } from 'svelte';
  import { listen } from '@tauri-apps/api/event';
  import Answer from './lib/Answer.svelte';
  import Composer from './lib/Composer.svelte';
  import Palette from './lib/Palette.svelte';
  import Settings from './lib/Settings.svelte';
  import Sidebar from './lib/Sidebar.svelte';
  import { conversations } from './lib/conversations.svelte';
  import { loadConversation, newConversationId, toTurns } from './lib/history';
  import { onLaunch, type Launch } from './lib/launch';
  import type { Attachment } from './lib/attachments';
  import type { CommandName } from './lib/commands';
  import { split } from './lib/models';
  import { prefs } from './lib/prefs.svelte';
  import { withSources } from './lib/render';
  import PromptRail from './lib/PromptRail.svelte';
  import { apply, ask as startTurn, cancel, onTurn, type Turn } from './lib/turns';

  const SIDEBAR_KEY = 'lumen.sidebar';

  let settingsOpen = $state(false);
  /** The page Settings opens on; /stats opens it on Usage. */
  let settingsStart = $state<'general' | 'usage'>('general');
  let paletteOpen = $state(false);
  let sidebarOpen = $state(localStorage.getItem(SIDEBAR_KEY) !== 'collapsed');
  /** The hidden sidebar is showing for now, because the pointer is on it or the left edge. */
  let peeking = $state(false);
  let peekTimer: ReturnType<typeof setTimeout> | undefined;

  /** Shows the peek at once; hides it after a short grace, so a wobbly pointer doesn't drop it. */
  function peekFor(on: boolean) {
    clearTimeout(peekTimer);
    if (on) peeking = true;
    else peekTimer = setTimeout(() => (peeking = false), 280);
  }
  // Settings covers the sidebar, so the pointer never leaves it: drop the peek
  // now rather than have it pop back when Settings closes.
  $effect(() => {
    if (settingsOpen) {
      clearTimeout(peekTimer);
      peeking = false;
    }
  });
  let turns = $state<Turn[]>([]);
  /** The chat on screen; it's saved under this id from its first question. */
  let conversationId = $state(newConversationId());
  let chat = $state<HTMLElement>();
  let composer = $state<ReturnType<typeof Composer>>();
  let stick = true;
  let nextId = Date.now();

  const current = $derived(turns.at(-1));
  const busy = $derived(current?.phase === 'searching' || current?.phase === 'writing');
  const availability = $derived({ hasQuestion: !!current, hasAnswer: !!current?.text.trim(), busy });

  onMount(() => {
    conversations.refresh();
    const unlisten = onTurn((id, event) => {
      const turn = turns.find((t) => t.id === id);
      if (turn) apply(turn, event);
      // Saved by now: a new chat shows up when it starts, and the list re-sorts.
      if (event.type !== 'chunk' && event.type !== 'sources') conversations.refresh();
      follow();
    });
    const unlaunch = onLaunch(launch);
    // Lumen named a new chat after its first answer.
    const untitled = listen('titled', () => conversations.refresh());
    return () => {
      unlisten.then((off) => off());
      unlaunch.then((off) => off());
      untitled.then((off) => off());
    };
  });

  async function follow() {
    if (!stick || !chat) return;
    await tick();
    chat.scrollTop = chat.scrollHeight;
  }

  function onscroll() {
    if (chat) stick = chat.scrollHeight - chat.scrollTop - chat.clientHeight < 40;
  }

  async function run(question: string, earlier: Turn[], files: Attachment[] = [], depth?: 'fast' | 'deep') {
    const id = ++nextId;
    turns = [...earlier, { id, question, files, phase: 'searching', sources: [], text: '', error: null }];
    stick = true;
    follow();
    try {
      await startTurn(id, conversationId, question, earlier, files, depth);
    } catch (e) {
      const turn = turns.find((t) => t.id === id);
      if (turn) apply(turn, { type: 'error', kind: 'internal', message: String(e), action: 'retry' });
    }
  }

  function ask(question: string, files: Attachment[] = [], depth?: 'fast' | 'deep') {
    if (!busy) run(question, turns, files, depth);
  }

  function openSettings(start: 'general' | 'usage' = 'general') {
    paletteOpen = false;
    settingsStart = start;
    settingsOpen = true;
  }

  /** A slash command from the question box. /attach stays in the box. */
  async function command(name: CommandName, arg: string, files: Attachment[]) {
    switch (name) {
      case 'new': return fresh();
      case 'retry': if (current) retry(current); return;
      case 'copy':
        if (!current?.text.trim()) return;
        try {
          await navigator.clipboard.writeText(withSources(current.text, current.sources));
          composer?.showNote('Copied');
        } catch (e) {
          composer?.showNote(`Couldn't copy: ${e}`);
        }
        return;
      case 'fast':
      case 'deep':
        if (arg) return ask(arg, files, name);
        await prefs.update({ depth: name });
        composer?.showNote(prefs.error || `${name === 'fast' ? 'Fast' : 'Deep'} is now the default`);
        return;
      case 'model':
        await prefs.update({ perplexity_model: arg });
        composer?.showNote(prefs.error || `Model: ${split(arg).name}`);
        return;
      case 'history': settingsOpen = false; paletteOpen = true; return;
      case 'settings': return openSettings();
      case 'stats': return openSettings('usage');
    }
  }

  function retry(turn: Turn, depth?: 'fast' | 'deep') {
    const at = turns.indexOf(turn);
    if (at >= 0 && !busy) run(turn.question, turns.slice(0, at), turn.files, depth);
  }

  /** Files dropped anywhere on the window go to the question box. */
  let dragging = $state(false);
  let dragDepth = 0;
  const hasFiles = (e: DragEvent) => [...(e.dataTransfer?.types ?? [])].includes('Files');
  function ondragenter(e: DragEvent) {
    if (!hasFiles(e) || settingsOpen) return;
    e.preventDefault();
    dragDepth++;
    dragging = true;
  }
  function ondragover(e: DragEvent) {
    if (hasFiles(e)) e.preventDefault();
  }
  function ondragleave() {
    if (--dragDepth <= 0) { dragDepth = 0; dragging = false; }
  }
  function ondrop(e: DragEvent) {
    e.preventDefault();
    dragDepth = 0;
    dragging = false;
    const files = [...(e.dataTransfer?.files ?? [])];
    if (files.length && !settingsOpen) composer?.addFiles(files);
  }

  function stop() {
    if (!current || !busy) return;
    cancel(current.id).catch(() => {});
    current.phase = 'stopped';
  }

  function fresh() {
    stop();
    turns = [];
    conversationId = newConversationId();
    composer?.focus();
  }

  /** Shows a saved chat; asking from here continues it. */
  async function open(id: number) {
    if (id === conversationId && turns.length) return;
    try {
      const saved = await loadConversation(id);
      stop();
      nextId += saved.length + 1;
      turns = toTurns(saved, nextId - saved.length);
      conversationId = id;
      stick = true;
      await tick();
      if (chat) chat.scrollTop = chat.scrollHeight;
      composer?.focus();
    } catch (e) {
      conversations.error = String(e);
    }
  }

  async function remove(id: number) {
    if (id === conversationId) fresh();
    await conversations.remove(id);
  }

  /** Shows what `lumen open …` asked for: a saved chat, a new question, or settings. */
  function launch(l: Launch) {
    // A chat shouldn't open behind the Settings sheet.
    if (l.kind !== 'settings') settingsOpen = false;
    if (l.kind === 'open') {
      conversations.refresh();
      open(l.id);
    } else if (l.kind === 'ask') {
      fresh();
      ask(l.question);
    } else {
      openSettings();
    }
  }

  function toggleSidebar() {
    sidebarOpen = !sidebarOpen;
    clearTimeout(peekTimer);
    peeking = false;
    localStorage.setItem(SIDEBAR_KEY, sidebarOpen ? 'open' : 'collapsed');
  }

  function closePalette() {
    paletteOpen = false;
    tick().then(() => composer?.focus());
  }

  function onkeydown(event: KeyboardEvent) {
    if (event.ctrlKey && event.key.toLowerCase() === 'k') {
      event.preventDefault();
      settingsOpen = false;
      paletteOpen = !paletteOpen;
    } else if (event.ctrlKey && event.key === ',') {
      event.preventDefault();
      paletteOpen = false;
      settingsStart = 'general';
      settingsOpen = !settingsOpen;
    } else if (event.ctrlKey && event.key.toLowerCase() === 'n') {
      event.preventDefault();
      fresh();
    } else if (event.ctrlKey && event.key.toLowerCase() === 'b') {
      event.preventDefault();
      toggleSidebar();
    } else if (event.key === 'Escape' && busy && !settingsOpen) {
      event.preventDefault();
      stop();
    }
  }
</script>

<svelte:window {onkeydown} onfocus={() => conversations.refresh()} />

<div class="window" role="presentation" {ondragenter} {ondragover} {ondragleave} {ondrop}>
  {#if dragging}
    <div class="drop" aria-hidden="true"><span>Drop files to attach</span></div>
  {/if}
  <!-- Hidden, not unmounted, while Settings is open, so the chat keeps its scroll and draft. -->
  <div class="app" class:away={settingsOpen} inert={settingsOpen}>
  <!-- The chat side's extra tint; the sidebar strip shows only the thinner window tint. -->
  <div class="backdrop" class:docked={sidebarOpen} aria-hidden="true"></div>
  {#if !sidebarOpen}
    <!-- Resting the pointer on the left edge slides the hidden sidebar in. -->
    <div class="edge" aria-hidden="true" onpointerenter={() => peekFor(true)}
      onpointerleave={() => peekFor(false)}></div>
  {/if}
  <Sidebar mode={sidebarOpen ? 'open' : peeking && !settingsOpen ? 'peek' : 'hidden'}
    current={conversationId} {settingsOpen} onnew={fresh} onopen={open} ondelete={remove}
    onsettings={() => { settingsStart = 'general'; settingsOpen = !settingsOpen; }}
    onpointerenter={() => peekFor(true)} onpointerleave={() => peekFor(false)} />
  <!-- Outside the sidebar so it never moves; hovering it peeks, clicking it pins. -->
  <button class="toggle" aria-pressed={sidebarOpen}
    aria-label={sidebarOpen ? 'Hide sidebar' : 'Show sidebar'}
    title={sidebarOpen ? 'Hide sidebar (Ctrl+B)' : 'Show sidebar (Ctrl+B)'}
    onclick={toggleSidebar}
    onpointerenter={() => { if (!sidebarOpen) peekFor(true); }}
    onpointerleave={() => { if (!sidebarOpen) peekFor(false); }}>
    <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="16" rx="3"/><path d="M9 4v16"/></svg>
  </button>
  <div class="pane" class:docked={sidebarOpen}>
  <header class="topbar" data-tauri-drag-region></header>
  <main class="chat" bind:this={chat} {onscroll}>
    <div class="column">
      {#each turns as turn (turn.id)}
        <Answer {turn} last={turn === current}
          onretry={(depth) => retry(turn, depth)} onsettings={() => openSettings()} />
      {/each}
    </div>
  </main>
  <PromptRail {chat} {turns} />
  <footer class="composer-row">
    <Composer bind:this={composer} onsend={ask} oncommand={command} onstop={stop}
      onsettings={() => openSettings()} {busy} {availability} followup={turns.length > 0} />
  </footer>
  </div>
  </div>
  {#if settingsOpen}
    <Settings start={settingsStart} onclose={() => (settingsOpen = false)} />
  {/if}
  {#if paletteOpen}
    <Palette current={conversationId} onopen={open} ondelete={remove} onclose={closePalette} />
  {/if}
</div>

<style>
  .app { display: contents; }
  .app.away { visibility: hidden; }
  .pane {
    position: relative; flex: 1; min-width: 0; display: flex; flex-direction: column;
    transition: margin-left var(--slide);
  }
  /* Room for the docked sidebar (248px wide) plus a 10px gap. */
  .pane.docked { margin-left: 258px; }
  .backdrop {
    position: absolute; inset: 0; left: 0; pointer-events: none;
    background: var(--bg-main);
    transition: left var(--slide), box-shadow var(--slide);
  }
  .backdrop.docked { left: 268px; box-shadow: inset 1px 0 0 var(--rule); }
  .edge { position: absolute; z-index: 7; left: 0; top: 0; bottom: 0; width: 14px; }
  .topbar { min-height: 46px; }
  /* Same spot as the old in-sidebar toggle: sidebar inset 10px plus its 6px padding. */
  .toggle {
    position: absolute; z-index: 8; top: 16px; left: 16px;
    width: 40px; height: 40px; padding: 0; border: 0; border-radius: 999px;
    display: flex; align-items: center; justify-content: center;
    background: transparent; color: var(--muted); cursor: pointer;
  }
  .toggle:hover { background: var(--hover); color: var(--fg); }
  .toggle:focus-visible { outline: 1px solid var(--link); outline-offset: -1px; }
  @media (prefers-reduced-motion: reduce) { .pane, .backdrop { transition: none; } }
  .chat { flex: 1 1 0; min-height: 0; overflow-y: auto; scrollbar-gutter: stable both-edges; }
  .column {
    width: min(720px, 100% - 48px); margin: 0 auto; padding: 4px 0 24px;
    display: flex; flex-direction: column; gap: 40px;
  }
  .drop {
    position: absolute; inset: 10px; z-index: 30; pointer-events: none; border-radius: 14px;
    display: flex; align-items: center; justify-content: center;
    background: rgb(0 0 0 / 0.35); box-shadow: inset 0 0 0 2px var(--link);
    -webkit-backdrop-filter: blur(4px); backdrop-filter: blur(4px);
    color: var(--fg); font-size: 15px;
  }
  .composer-row { display: flex; flex-direction: column; align-items: center; padding: 18px 0 22px; }
</style>
