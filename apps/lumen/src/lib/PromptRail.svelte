<script lang="ts">
  import { onDestroy } from 'svelte';
  import type { Turn } from './turns';

  // One bar per question down the right edge. The bar for the question you're reading
  // sticks out furthest; its neighbours grow and shrink as you scroll between them.
  let { chat, turns }: { chat: HTMLElement | undefined; turns: Turn[] } = $props();

  // Fractional index of the question being read: 2.5 is halfway from the third to the fourth.
  let pos = $state(0);
  let hovered = $state<number | null>(null);
  let frame = 0;

  const active = $derived(Math.round(pos));

  function articles(): HTMLElement[] {
    return chat ? [...chat.querySelectorAll<HTMLElement>('.column > article')] : [];
  }

  // Where an answer starts inside the chat's scrolled content.
  function topOf(a: HTMLElement) {
    return chat ? a.getBoundingClientRect().top - chat.getBoundingClientRect().top + chat.scrollTop : 0;
  }

  function measure() {
    frame = 0;
    const list = articles();
    if (!chat || list.length === 0) { pos = 0; return; }
    // At the very bottom the last question is the current one, however short its answer.
    if (chat.scrollHeight - chat.scrollTop - chat.clientHeight < 4) { pos = list.length - 1; return; }
    // A question becomes current once its heading reaches the top of the chat, so the
    // bar you click is the one that lights up when the jump lands.
    const line = chat.scrollTop + 48;
    const tops = list.map(topOf);
    let i = 0;
    while (i + 1 < tops.length && tops[i + 1] <= line) i++;
    const next = tops[i + 1];
    pos = next === undefined ? i : i + Math.min(1, Math.max(0, (line - tops[i]) / (next - tops[i])));
  }

  function schedule() {
    if (!frame) frame = requestAnimationFrame(measure);
  }

  $effect(() => {
    const el = chat;
    if (!el) return;
    el.addEventListener('scroll', schedule, { passive: true });
    // Answers stream in and change height, so watch the column too.
    const column = el.querySelector('.column');
    const ro = new ResizeObserver(schedule);
    ro.observe(el);
    if (column) ro.observe(column);
    schedule();
    return () => { el.removeEventListener('scroll', schedule); ro.disconnect(); };
  });

  // Re-measure when questions are added or removed.
  $effect(() => { turns.length; schedule(); });

  onDestroy(() => cancelAnimationFrame(frame));

  // 0..1: how close a bar is to the question being read.
  function nearness(i: number) {
    return Math.max(0, 1 - Math.abs(i - pos));
  }

  function jump(i: number) {
    const target = articles()[i];
    if (!chat || !target) return;
    const smooth = !matchMedia('(prefers-reduced-motion: reduce)').matches;
    chat.scrollTo({ top: topOf(target) - 12, behavior: smooth ? 'smooth' : 'auto' });
  }
</script>

{#if turns.length > 1}
  <nav class="rail" aria-label="Questions in this conversation">
    {#each turns as turn, i (turn.id)}
      {@const near = nearness(i)}
      <button class="bar" class:active={i === active} style:--near={near}
        aria-label={turn.question} aria-current={i === active ? 'true' : undefined}
        onclick={() => jump(i)}
        onpointerenter={() => (hovered = i)} onpointerleave={() => (hovered = null)}
        onfocus={() => (hovered = i)} onblur={() => (hovered = null)}>
        <span class="line"></span>
        {#if hovered === i}
          <span class="tip" role="tooltip">{turn.question}</span>
        {/if}
      </button>
    {/each}
  </nav>
{/if}

<style>
  .rail {
    position: absolute; z-index: 5; right: 20px; top: 50%; transform: translateY(-50%);
    max-height: 60%; overflow: hidden;
    display: flex; flex-direction: column; align-items: flex-end;
  }
  /* The button is a tall, wide hit area; the visible bar is the line inside it. */
  .bar {
    position: relative; display: flex; justify-content: flex-end; align-items: center;
    width: 36px; height: 12px; padding: 0; border: 0; background: transparent; cursor: pointer;
  }
  .line {
    display: block; height: 2px; border-radius: 2px;
    width: calc(10px + 14px * var(--near));
    background: var(--muted);
    opacity: calc(0.3 + 0.35 * var(--near));
    transition: width 120ms var(--ease), opacity 120ms var(--ease), background 160ms;
  }
  .bar.active .line { width: 26px; height: 3px; opacity: 1; background: var(--fg); }
  .bar:hover .line { opacity: 1; background: var(--fg); }
  .bar:focus-visible { outline: none; }
  .bar:focus-visible .line { background: var(--link); opacity: 1; }
  .tip {
    position: absolute; right: 44px; top: 50%; transform: translateY(-50%);
    max-width: 280px; padding: 6px 10px; border-radius: 8px;
    background: var(--surface); box-shadow: 0 0 0 1px var(--rule);
    -webkit-backdrop-filter: blur(12px); backdrop-filter: blur(12px);
    color: var(--fg); font-size: 12.5px; line-height: 1.35; text-align: left;
    white-space: nowrap; overflow: hidden; text-overflow: ellipsis; pointer-events: none;
  }
  @media (prefers-reduced-motion: reduce) { .line { transition: none; } }
</style>
