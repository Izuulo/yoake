<script lang="ts">
  import { conversations } from './conversations.svelte';
  import { groupByDay, highlight, loadCollapsed, saveCollapsed } from './history';

  let {
    mode,
    current,
    settingsOpen,
    onnew,
    onsettings,
    onopen,
    ondelete,
    onpointerenter,
    onpointerleave,
  }: {
    /** Docked beside the chat, sliding over it while the pointer is on it, or tucked away. */
    mode: 'open' | 'peek' | 'hidden';
    current: number;
    settingsOpen: boolean;
    onnew: () => void;
    onsettings: () => void;
    onopen: (id: number) => void;
    ondelete: (id: number) => void;
    onpointerenter: () => void;
    onpointerleave: () => void;
  } = $props();

  /** The chat asking "Delete this chat?", if any. */
  let confirming = $state<number | null>(null);

  /** Day groups folded shut ("Yesterday", "Earlier"), kept between launches. */
  let collapsed = $state<string[]>(loadCollapsed());
  function toggle(label: string) {
    collapsed = collapsed.includes(label) ? collapsed.filter((l) => l !== label) : [...collapsed, label];
    saveCollapsed(collapsed);
  }

  /** The chat being renamed, if any, and its new title so far. */
  let editing = $state<number | null>(null);
  let draft = $state('');
  function startRename(id: number, title: string) {
    confirming = null;
    editing = id;
    draft = title;
  }
  function finishRename(save: boolean) {
    const id = editing;
    editing = null;
    if (save && id !== null && draft.trim()) conversations.rename(id, draft);
  }
  function onrenamekey(event: KeyboardEvent) {
    if (event.key === 'Enter') {
      event.preventDefault();
      finishRename(true);
    } else if (event.key === 'Escape') {
      event.stopPropagation();
      finishRename(false);
    }
  }
  function selectAll(node: HTMLInputElement) {
    node.focus();
    node.select();
  }

  /** Narrows the list to chats whose title contains this, ignoring case. */
  let filter = $state('');
  const needle = $derived(filter.trim().toLowerCase());
  const shown = $derived(needle
    ? conversations.list.filter((c) => c.title.toLowerCase().includes(needle))
    : conversations.list);
  const groups = $derived(groupByDay(shown));

  function onsearchkey(event: KeyboardEvent) {
    if (event.key === 'Escape' && filter) {
      event.stopPropagation();
      filter = '';
    }
  }

  function onkeydown(event: KeyboardEvent) {
    if (event.key === 'Escape' && confirming !== null) {
      event.stopPropagation();
      confirming = null;
    }
  }
</script>

<!-- No slide while Settings covers it: a hidden element's transition never starts,
     so it would stay parked in view with its frosted backing showing through Settings. -->
<aside class="sidebar {mode}" class:still={settingsOpen} aria-label="Chats" inert={mode === 'hidden'}
  {onpointerenter} {onpointerleave}>
  <!-- Room for the window's sidebar toggle, which stays put above this. -->
  <div class="head" data-tauri-drag-region></div>

  <label class="search">
    <svg aria-hidden="true" width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/></svg>
    <input type="search" bind:value={filter} onkeydown={onsearchkey} placeholder="Search chats"
      aria-label="Search chats" spellcheck="false" autocomplete="off" />
    {#if filter}
      <button class="clear" aria-label="Clear search" title="Clear" onclick={() => (filter = '')}>
        <svg aria-hidden="true" width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><path d="M18 6 6 18M6 6l12 12"/></svg>
      </button>
    {/if}
  </label>

  <div class="actions">
    <button class="action" onclick={onnew}>
      <svg aria-hidden="true" width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M12 20h9"/><path d="M16.4 3.6a2.1 2.1 0 1 1 3 3L7 19l-4 1 1-4Z"/></svg>
      <span>New chat</span><kbd>Ctrl+N</kbd>
    </button>
  </div>

  <div class="history" {onkeydown} role="presentation">
    {#each groups as group (group.label)}
      <!-- Searching shows every match, folded days included. -->
      {@const open = !!needle || !collapsed.includes(group.label)}
      <section>
        <h2>
          <button class="day" aria-expanded={open} onclick={() => toggle(group.label)}>
            <svg class="chevron" class:shut={!open} aria-hidden="true" width="10" height="10" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><path d="m6 9 6 6 6-6"/></svg>
            {group.label}
            {#if !open}<span class="count">{group.items.length}</span>{/if}
          </button>
        </h2>
        {#if open}
        <ul>
          {#each group.items as chat (chat.id)}
            <li class="item" class:current={chat.id === current} class:confirming={confirming === chat.id}>
              {#if editing === chat.id}
                <input class="rename-input" bind:value={draft} use:selectAll onkeydown={onrenamekey}
                  onblur={() => finishRename(true)} aria-label="Chat name" spellcheck="false" maxlength="80" />
              {:else if confirming === chat.id}
                <span class="ask">Delete this chat?</span>
                <button class="word danger" onclick={() => { confirming = null; ondelete(chat.id); }}>Delete</button>
                <!-- svelte-ignore a11y_autofocus -->
                <button class="word" autofocus onclick={() => (confirming = null)}>Cancel</button>
              {:else}
                <button class="open" aria-current={chat.id === current ? 'page' : undefined}
                  title={chat.title} onclick={() => onopen(chat.id)}
                  ondblclick={() => startRename(chat.id, chat.title)}>{#each highlight(chat.title, filter) as part, p (p)}{#if part.match}<b>{part.text}</b>{:else}{part.text}{/if}{/each}</button>
                <button class="tool rename" aria-label={`Rename “${chat.title}”`} title="Rename"
                  onclick={() => startRename(chat.id, chat.title)}>
                  <svg aria-hidden="true" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 20h9"/><path d="M16.4 3.6a2.1 2.1 0 1 1 3 3L7 19l-4 1 1-4Z"/></svg>
                </button>
                <button class="tool remove" aria-label={`Delete “${chat.title}”`} title="Delete"
                  onclick={() => (confirming = chat.id)}>
                  <svg aria-hidden="true" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M3 6h18"/><path d="M8 6V4h8v2"/><path d="m19 6-1 14H6L5 6"/></svg>
                </button>
              {/if}
            </li>
          {/each}
        </ul>
        {/if}
      </section>
    {/each}
    {#if needle && conversations.list.length && !shown.length}
      <p class="empty">No chats match “{filter.trim()}”.</p>
    {/if}
    {#if conversations.loaded && !conversations.list.length && !conversations.error}
      <p class="empty">Your chats will show up here.</p>
    {/if}
    {#if conversations.error}<p class="error" role="alert">{conversations.error}</p>{/if}
  </div>

  <div class="actions foot">
    <button class="action" class:on={settingsOpen} aria-expanded={settingsOpen} onclick={onsettings}>
      <svg aria-hidden="true" width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/></svg>
      <span>Settings</span><kbd>Ctrl+,</kbd>
    </button>
  </div>
</aside>

<style>
  .sidebar {
    position: absolute; z-index: 8; top: 10px; bottom: 10px; left: 10px;
    width: 248px; box-sizing: border-box;
    display: flex; flex-direction: column; gap: 6px;
    padding: 6px 8px 8px 6px;
    border-radius: 12px;
    will-change: transform;
    transition: transform var(--slide), background 200ms var(--ease), box-shadow 200ms var(--ease);
  }
  /* Over the chat while peeking or sliding away, so it needs its own frosted backing. */
  .sidebar.peek, .sidebar.hidden {
    background: var(--surface);
    -webkit-backdrop-filter: blur(28px) saturate(1.4); backdrop-filter: blur(28px) saturate(1.4);
    box-shadow: 0 12px 32px rgb(0 0 0 / 0.45), 0 0 0 1px rgb(255 255 255 / 0.06);
  }
  .sidebar.hidden { transform: translateX(calc(-100% - 24px)); }
  /* WebKitGTK paints a frosted backing even under visibility: hidden, so drop it
     outright while Settings covers the sidebar. */
  .sidebar.still {
    transition: none; background: none; box-shadow: none;
    -webkit-backdrop-filter: none; backdrop-filter: none;
  }
  @media (prefers-reduced-motion: reduce) { .sidebar { transition: none; } }
  .head { height: 40px; flex: none; }
  .search {
    display: flex; align-items: center; gap: 8px; flex: none;
    padding: 0 6px 0 10px; height: 32px; border-radius: 8px;
    background: var(--field); color: var(--muted);
    transition: background 180ms var(--ease);
  }
  .search:focus-within { background: var(--hover); box-shadow: inset 0 0 0 1px var(--rule); }
  .search input {
    flex: 1; min-width: 0; padding: 0; border: 0; outline: 0; background: none;
    color: var(--fg); font: inherit; font-size: 13.5px;
  }
  .search input::placeholder { color: var(--muted); opacity: 0.8; }
  .search input::-webkit-search-cancel-button { display: none; }
  .clear {
    width: 20px; height: 20px; padding: 0; border: 0; border-radius: 5px;
    display: flex; align-items: center; justify-content: center;
    background: transparent; color: var(--muted); cursor: pointer;
  }
  .clear:hover { color: var(--fg); background: var(--hover); }
  .open b { font-weight: 600; color: var(--fg); }
  .actions { display: flex; flex-direction: column; gap: 2px; }
  .action {
    display: flex; align-items: center; gap: 10px; width: 100%;
    padding: 7px 10px; border: 0; border-radius: 8px;
    background: transparent; color: var(--text-2); cursor: pointer;
    font-size: 14px; text-align: left;
  }
  .foot { border-top: 1px solid var(--rule); padding-top: 6px; }
  .action span { flex: 1; }
  .action svg { color: var(--muted); }
  .action:hover, .action.on { background: var(--hover); color: var(--fg); }
  kbd { font: inherit; font-size: 11.5px; color: var(--muted); opacity: 0; transition: opacity 180ms var(--ease); }
  .action:hover kbd, .action:focus-visible kbd { opacity: 0.8; }
  .history { flex: 1; min-height: 0; overflow-y: auto; margin-top: 10px; padding-right: 2px; }
  section + section { margin-top: 14px; }
  h2 { margin: 0 0 4px; font-size: 12px; font-weight: 500; }
  .day {
    display: flex; align-items: center; gap: 5px; width: 100%;
    padding: 2px 10px 2px 6px; border: 0; border-radius: 6px; background: none; cursor: pointer;
    font: inherit; color: var(--muted); opacity: 0.8; text-align: left;
  }
  .day:hover { opacity: 1; color: var(--fg); }
  .chevron { flex: none; transition: transform 160ms var(--ease); }
  .chevron.shut { transform: rotate(-90deg); }
  .count { margin-left: auto; font-size: 11px; opacity: 0.8; }
  ul { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; gap: 1px; }
  .item {
    position: relative; display: flex; align-items: center; gap: 8px;
    border-radius: 8px; min-height: 32px;
    transition: background 180ms var(--ease);
  }
  .item:hover { background: var(--hover); }
  .item.current { background: var(--pill); }
  .item.current .open { color: var(--fg); }
  .open {
    flex: 1; min-width: 0; padding: 6px 10px; border: 0; background: none; cursor: pointer;
    color: var(--text-2); font-size: 13.5px; text-align: left;
    white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
  }
  .item:hover .open { color: var(--fg); }
  .item:hover .open, .item:focus-within .open {
    mask-image: linear-gradient(to right, #000 calc(100% - 64px), transparent calc(100% - 36px));
  }
  .tool {
    position: absolute; right: 4px; width: 26px; height: 26px; padding: 0; border: 0; border-radius: 6px;
    display: flex; align-items: center; justify-content: center;
    background: transparent; color: var(--muted); cursor: pointer; opacity: 0;
  }
  .rename { right: 30px; }
  .item:hover .tool, .tool:focus-visible { opacity: 1; }
  .rename:hover { color: var(--fg); }
  .remove:hover { color: var(--danger); }
  .rename-input {
    flex: 1; min-width: 0; margin: 2px; padding: 4px 8px; border: 0; border-radius: 6px;
    background: var(--hover); box-shadow: inset 0 0 0 1px var(--link);
    color: var(--fg); font: inherit; font-size: 13.5px; outline: none;
  }
  .confirming { padding: 0 6px 0 10px; background: var(--hover); }
  .ask { flex: 1; font-size: 13px; color: var(--fg); white-space: nowrap; }
  .word { background: none; border: 0; padding: 4px 2px; color: var(--muted); cursor: pointer; font-size: 13px; }
  .word:hover { color: var(--fg); }
  .word.danger { color: var(--danger); }
  .word.danger:hover { color: var(--danger); text-decoration: underline; }
  .empty, .error { margin: 6px 10px; font-size: 12.5px; line-height: 1.45; color: var(--muted); }
  .error { color: var(--danger); }
  button:focus-visible { outline: 1px solid var(--link); outline-offset: -1px; }
</style>
