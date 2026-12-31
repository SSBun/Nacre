import type { Editor } from '@tiptap/core';
import { TextSelection } from '@tiptap/pm/state';

export function installEditingTools(editor: Editor, exit: () => void) {
  const root = editor.view.dom;
  const ui = document.createElement('div');
  ui.id = 'live-tools';
  const lifetime = new AbortController();
  const {signal} = lifetime;
  editor.on('destroy', () => { lifetime.abort(); ui.remove(); });
  document.body.append(ui);
  function panel(name: string) {
    const element = document.createElement('div');
    element.className = name;
    element.hidden = true;
    ui.append(element);
    return element;
  }
  const bubble = panel('bubble'), menu = panel('commands');
  let selected = 0, slash = false;
  const hide = () => { menu.hidden = bubble.hidden = true; slash = false; };
  function button(parent: HTMLElement, title: string, action: () => void, caption = title) {
    const b = document.createElement('button');
    b.textContent = caption;
    b.title = title;
    b.setAttribute('aria-label', title);
    b.onmousedown = e => e.preventDefault();
    b.onclick = action;
    parent.append(b);
  }
  function place(el: HTMLElement, x: number, y: number) {
    el.hidden = false;
    el.style.left = `${Math.max(6, Math.min(x, innerWidth - el.offsetWidth - 6))}px`;
    el.style.top = `${Math.max(6, Math.min(y, innerHeight - el.offsetHeight - 6))}px`;
  }
  function formatLink() {
    hide();
    menu.replaceChildren();
    const input = document.createElement('input');
    input.setAttribute('aria-label', 'Link URL');
    input.placeholder = 'Link URL';
    input.value = editor.getAttributes('link').href ?? '';
    menu.append(input);
    const cancel = () => { hide(); editor.view.focus(); };
    const apply = () => {
      hide();
      const href = input.value.trim();
      const chain = editor.chain().focus().extendMarkRange('link');
      if (href) chain.setLink({href}).run(); else chain.unsetLink().run();
    };
    button(menu, 'Apply', apply);
    button(menu, 'Cancel', cancel);
    input.addEventListener('keydown', key => {
      if (key.isComposing) return;
      if (key.key === 'Escape') cancel();
      if (key.key === 'Enter') { key.preventDefault(); apply(); }
    });
    const rect = editor.view.coordsAtPos(editor.state.selection.from);
    place(menu, rect.left, rect.bottom + 6);
    input.focus(); input.select();
  }
  button(bubble, 'Bold · ⌘B', () => editor.chain().focus().toggleBold().run(), 'B');
  button(bubble, 'Italic · ⌘I', () => editor.chain().focus().toggleItalic().run(), 'I');
  button(bubble, 'Strike', () => editor.chain().focus().toggleStrike().run(), 'S');
  button(bubble, 'Inline code', () => editor.chain().focus().toggleCode().run(), '<>');
  button(bubble, 'Link', formatLink);
  button(bubble, 'Clear formatting', () => editor.chain().focus().unsetAllMarks().run(), 'Clear');
  function selection() {
    if (!editor.isEditable || editor.isDestroyed) return;
    const {from, to, empty} = editor.state.selection;
    if (empty || !menu.hidden || !editor.isFocused || editor.view.composing || !(editor.state.selection instanceof TextSelection)) {
      bubble.hidden = true; return;
    }
    const a = editor.view.coordsAtPos(from), b = editor.view.coordsAtPos(to);
    bubble.hidden = false;
    place(bubble, (a.left + b.right - bubble.offsetWidth) / 2, a.top < 44 ? b.bottom + 6 : a.top - 42);
  }
  editor.on('selectionUpdate', selection);
  root.addEventListener('mouseup', () => requestAnimationFrame(selection));
  const commands: [string, string, () => void][] = [
    ['Text', 'text', () => editor.commands.setParagraph()],
    ...([1,2,3,4,5,6] as const).map((level): [string,string,()=>void] => [`Heading ${level}`, `h${level}`, () => editor.commands.setHeading({level})]),
    ['Bullet list', 'bullet', () => editor.commands.toggleBulletList()],
    ['Numbered list', 'number', () => editor.commands.toggleOrderedList()],
    ['Quote', 'quote', () => editor.commands.toggleBlockquote()],
    ['Code block', 'code', () => editor.commands.setCodeBlock()],
    ['Task', 'todo', () => editor.commands.insertContent('- [ ] ')],
    ['Divider', 'divider', () => editor.commands.setHorizontalRule()],
    ['Mermaid', 'mermaid', () => editor.commands.setCodeBlock({language:'mermaid'})]
  ];
  function slashMenu() {
    if (!editor.isEditable || editor.isDestroyed || editor.view.composing) return;
    const {$from, empty} = editor.state.selection;
    const match = empty && $from.depth > 0 && $from.node(1).type.name !== 'table' && $from.parent.type.name === 'paragraph' && $from.parentOffset === $from.parent.content.size
      ? /^\/([a-z0-9]*)$/i.exec($from.parent.textContent) : null;
    if (!match) { if (slash) hide(); return; }
    const query = match[1].toLowerCase();
    const matches = commands.filter(([name, key]) => `${name} ${key}`.toLowerCase().includes(query));
    if (!matches.length) { hide(); return; }
    slash = true;
    selected = 0;
    menu.replaceChildren();
    for (const [name, key, action] of matches) button(menu, `${name}   /${key}`, () => {
      hide();
      editor.commands.deleteRange({from:$from.start(), to:$from.pos});
      action(); editor.view.focus();
    });
    menu.firstElementChild?.classList.add('chosen');
    const rect = editor.view.coordsAtPos($from.pos);
    place(menu, rect.left, rect.bottom + 5);
    menu.scrollTop = 0;
  }
  editor.on('update', slashMenu);
  root.addEventListener('compositionend', () => requestAnimationFrame(slashMenu));
  root.addEventListener('keydown', e => {
    if (!editor.isEditable || e.isComposing) return;
    if (e.key === 'Escape' || (e.metaKey && !e.shiftKey && e.key.toLowerCase() === 'e')) {
      e.preventDefault(); e.stopImmediatePropagation();
      if (!menu.hidden || !bubble.hidden) hide(); else exit();
    } else if (slash && ['ArrowUp','ArrowDown','Enter'].includes(e.key)) {
      e.preventDefault(); e.stopImmediatePropagation();
      const items = menu.querySelectorAll('button');
      if (e.key === 'Enter') { items[selected]?.click(); return; }
      items[selected].classList.remove('chosen');
      selected = (selected + (e.key === 'ArrowDown' ? 1 : -1) + items.length) % items.length;
      items[selected].classList.add('chosen');
      items[selected].scrollIntoView({block:'nearest'});
    } else if (!slash) hide();
  }, true);
  document.addEventListener('mousedown', event => { if (!ui.contains(event.target as Node)) hide(); }, {signal});
  window.addEventListener('scroll', () => { if (!menu.querySelector('input')) hide(); }, {signal});
  return (enabled: boolean) => { hide(); ui.hidden = !enabled; };
}
