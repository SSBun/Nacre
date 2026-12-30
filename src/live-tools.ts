import type { Editor } from '@tiptap/core';
import type { Node as PMNode } from '@tiptap/pm/model';
import { TextSelection, Selection } from '@tiptap/pm/state';
import { closeHistory } from '@tiptap/pm/history';

export function installBlockTools(editor: Editor, serialize: (node: PMNode) => string, exit: () => void) {
  const root = editor.view.dom;
  const ui = document.createElement('div');
  ui.id = 'live-tools';
  document.body.append(ui);
  function panel(name: string) {
    const element = document.createElement('div');
    element.className = name;
    element.hidden = true;
    ui.append(element);
    return element;
  }
  const handles = panel('handles'), bubble = panel('bubble'), menu = panel('commands'), line = panel('drop-line');
  let hovered = -1, selected = 0, dragging = -1, drop = -1, slash = false;
  const hide = () => { menu.hidden = bubble.hidden = true; slash = false; };
  function button(parent: HTMLElement, title: string, action: () => void, caption = title) {
    const b = document.createElement('button');
    b.textContent = caption;
    b.title = title;
    b.setAttribute('aria-label', title);
    b.onmousedown = e => e.preventDefault();
    b.onclick = action;
    parent.append(b);
    return b;
  }
  function place(el: HTMLElement, x: number, y: number) {
    el.hidden = false;
    el.style.left = `${Math.max(6, Math.min(x, innerWidth - el.offsetWidth - 6))}px`;
    el.style.top = `${Math.max(6, Math.min(y, innerHeight - el.offsetHeight - 6))}px`;
  }
  function position(index: number) {
    let pos = 0;
    for (let i = 0; i < index; i++) pos += editor.state.doc.child(i).nodeSize;
    return pos;
  }
  function element(index: number) { return editor.view.nodeDOM(position(index)) as HTMLElement; }
  function focusBlock(index: number) {
    const {doc, tr} = editor.state;
    const pos = position(index);
    editor.view.dispatch(tr.setSelection(Selection.near(doc.resolve(pos))).scrollIntoView());
    editor.view.focus();
  }
  function insert(index: number, node: PMNode) {
    editor.view.dispatch(closeHistory(editor.state.tr).insert(position(index), node));
    focusBlock(index);
  }
  function move(index: number, to: number) {
    const {doc, tr} = editor.state;
    if (to < 0 || to >= doc.childCount || index === to) return;
    const node = doc.child(index), start = position(index);
    const end = position(to > index ? to + 1 : to);
    closeHistory(tr).delete(start, start + node.nodeSize).insert(to > index ? end - node.nodeSize : end, node);
    editor.view.dispatch(tr);
    focusBlock(to);
  }
  function editText(value: string, label: string, commit: (value: string) => void, multiline = false) {
    menu.replaceChildren();
    const input = document.createElement(multiline ? 'textarea' : 'input');
    input.setAttribute('aria-label', label);
    input.placeholder = label;
    input.value = value;
    menu.append(input);
    const apply = () => { hide(); commit(input.value); editor.view.focus(); };
    button(menu, 'Apply', apply);
    button(menu, 'Cancel', () => { hide(); editor.view.focus(); });
    input.addEventListener('keydown', (e: Event) => {
      const key = e as KeyboardEvent;
      if (key.isComposing) return;
      if (key.key === 'Escape') { hide(); editor.view.focus(); }
      if (key.key === 'Enter' && (!multiline || key.metaKey)) { key.preventDefault(); apply(); }
    });
    const rect = editor.view.coordsAtPos(editor.state.selection.from);
    place(menu, rect.left, rect.bottom + 6);
    input.focus(); input.select();
  }
  function formatLink() {
    bubble.hidden = true;
    editText(editor.getAttributes('link').href ?? '', 'Link URL', url => {
      const chain = editor.chain().focus().extendMarkRange('link');
      if (url.trim()) chain.setLink({href:url.trim()}).run(); else chain.unsetLink().run();
    });
  }
  button(bubble, 'Bold · ⌘B', () => editor.chain().focus().toggleBold().run(), 'B');
  button(bubble, 'Italic · ⌘I', () => editor.chain().focus().toggleItalic().run(), 'I');
  button(bubble, 'Strike', () => editor.chain().focus().toggleStrike().run(), 'S');
  button(bubble, 'Inline code', () => editor.chain().focus().toggleCode().run(), '<>');
  button(bubble, 'Link', formatLink);
  button(bubble, 'Clear formatting', () => editor.chain().focus().unsetAllMarks().run(), 'Clear');
  function selection() {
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
  const types: [string, string, () => void][] = [
    ['Text', 'text', () => editor.commands.setParagraph()],
    ...([1,2,3,4,5,6] as const).map((level): [string,string,()=>void] => [`Heading ${level}`, `h${level}`, () => editor.commands.setHeading({level})]),
    ['Bullet list', 'bullet', () => editor.commands.toggleBulletList()],
    ['Numbered list', 'number', () => editor.commands.toggleOrderedList()],
    ['Quote', 'quote', () => editor.commands.toggleBlockquote()],
    ['Code block', 'code', () => editor.commands.setCodeBlock()]
  ];
  function choices(items: [string, () => void][], x: number, y: number) {
    menu.replaceChildren();
    selected = 0;
    for (const [title, action] of items) button(menu, title, () => { hide(); action(); });
    menu.firstElementChild?.classList.add('chosen');
    place(menu, x, y);
    menu.scrollTop = 0;
  }
  function insertMenu(index: number, x: number, y: number, query?: string) {
    const commands: typeof types = [...types,
      ['Task', 'todo', () => editor.commands.insertContent('- [ ] ')],
      ['Divider', 'divider', () => editor.commands.setHorizontalRule()],
      ['Mermaid', 'mermaid', () => editor.commands.setCodeBlock({language:'mermaid'})]
    ];
    const matches = commands.filter(([name, key]) => !query || `${name} ${key}`.toLowerCase().includes(query.toLowerCase()));
    if (!matches.length) { hide(); return; }
    slash = query !== undefined;
    choices(matches.map(([name, key, action]) => [`${name}   /${key}`, () => {
      if (query === undefined) insert(index, editor.schema.nodes.paragraph.create());
      else {
        const { $from } = editor.state.selection;
        editor.commands.deleteRange({from:$from.start(), to:$from.pos});
      }
      action(); editor.view.focus();
    }]), x, y);
  }
  function slashMenu() {
    if (editor.view.composing) return;
    const {$from, empty} = editor.state.selection;
    const match = empty && $from.parent.type.name === 'paragraph' && $from.parentOffset === $from.parent.content.size
      ? /^\/([a-z0-9]*)$/i.exec($from.parent.textContent) : null;
    if (!match) { if (slash) hide(); return; }
    const rect = editor.view.coordsAtPos($from.pos);
    insertMenu($from.index(0), rect.left, rect.bottom + 5, match[1]);
  }
  editor.on('update', slashMenu);
  root.addEventListener('compositionend', () => requestAnimationFrame(slashMenu));
  root.addEventListener('keydown', e => {
    if (e.isComposing) return;
    if (e.key === 'Escape' || (e.metaKey && !e.shiftKey && e.key.toLowerCase() === 'e')) {
      e.preventDefault(); e.stopImmediatePropagation();
      if (!menu.hidden || !bubble.hidden) hide(); else exit();
    } else if (!menu.hidden && ['ArrowUp','ArrowDown','Enter'].includes(e.key)) {
      e.preventDefault(); e.stopImmediatePropagation();
      const items = menu.querySelectorAll('button');
      if (e.key === 'Enter') { items[selected]?.click(); return; }
      items[selected]?.classList.remove('chosen');
      selected = (selected + (e.key === 'ArrowDown' ? 1 : -1) + items.length) % items.length;
      items[selected].classList.add('chosen');
      items[selected].scrollIntoView({block:'nearest'});
    } else if (!slash) hide();
  }, true);
  function blockMenu(index: number) {
    const {doc} = editor.state;
    const node = doc.child(index), from = position(index), to = from + node.nodeSize;
    const rect = handles.getBoundingClientRect();
    const actions: [string, () => void][] = [];
    if (['paragraph','heading'].includes(node.type.name)) actions.push(['Turn Into…', () => {
      choices(types.map(([name,,action]) => [name, () => { focusBlock(index); action(); }]), rect.left, rect.bottom);
    }]);
    actions.push(['Edit Markdown…', () => {
      focusBlock(index);
      editText(serialize(node), 'Block Markdown', value => {
        const replacement = editor.schema.nodes.original.create({raw:value, origin:node.attrs.origin});
        editor.view.dispatch(closeHistory(editor.state.tr).replaceWith(from, to, replacement));
      }, true);
    }], ['Duplicate', () => insert(index + 1, node)],
    ['Copy Markdown', () => void navigator.clipboard.writeText(serialize(node))]);
    if (index) actions.push(['Move Up', () => move(index, index - 1)]);
    if (index + 1 < doc.childCount) actions.push(['Move Down', () => move(index, index + 1)]);
    actions.push(['Delete', () => {editor.view.dispatch(closeHistory(editor.state.tr).delete(from, to)); editor.view.focus();}]);
    choices(actions, rect.left, rect.bottom);
  }
  button(handles, 'Insert block', () => {
    const rect = handles.getBoundingClientRect();
    insertMenu(hovered + 1, rect.left, rect.bottom);
  }, '+');
  const grip = button(handles, 'Block actions', () => blockMenu(hovered), '⠿');
  grip.draggable = true;
  grip.onmousedown = null;
  grip.addEventListener('mousedown', e => {
    // Keep the editor selection when the grip takes focus.
    if (e.button === 0) bubble.hidden = true;
  });
  grip.ondragstart = event => {
    dragging = hovered; hide();
    event.dataTransfer!.setData('text/plain', serialize(editor.state.doc.child(dragging)));
    event.dataTransfer!.effectAllowed = 'move';
    event.dataTransfer!.setDragImage(element(dragging), 0, 0);
  };
  grip.ondragend = () => { dragging = -1; drop = -1; line.hidden = handles.hidden = true; };
  function block(target: EventTarget | null) {
    if (!(target instanceof Element)) return -1;
    const child = target.closest('#write > *');
    if (!child) return -1;
    const pos = editor.view.posAtDOM(child, 0);
    return editor.state.doc.resolve(pos).index(0);
  }
  root.addEventListener('dragover', event => {
    if (dragging < 0) return;
    event.preventDefault(); event.stopPropagation();
    const index = block(event.target);
    if (index < 0 || index >= editor.state.doc.childCount) { drop = -1; line.hidden = true; return; }
    const rect = element(index).getBoundingClientRect();
    const after = event.clientY > (rect.top + rect.bottom) / 2;
    drop = index + Number(after);
    line.style.width = `${rect.width}px`;
    place(line, rect.left, after ? rect.bottom : rect.top);
    if (event.clientY < 40 || event.clientY > innerHeight - 40) window.scrollBy(0, event.clientY < 40 ? -20 : 20);
  }, true);
  root.addEventListener('drop', event => {
    if (dragging < 0) return;
    event.preventDefault(); event.stopImmediatePropagation();
    if (drop >= 0) move(dragging, drop > dragging ? drop - 1 : drop);
    line.hidden = handles.hidden = true; dragging = drop = -1;
  }, true);
  document.addEventListener('mousemove', e => {
    if (dragging >= 0 || !menu.hidden || e.buttons || ui.contains(e.target as globalThis.Node)) return;
    const index = block(e.target);
    if (index < 0 && hovered >= 0 && hovered < editor.state.doc.childCount) {
      const bounds = element(hovered)?.getBoundingClientRect();
      if (bounds && e.clientY >= bounds.top && e.clientY <= bounds.bottom && e.clientX < bounds.left) return;
    }
    if (index < 0 || index >= editor.state.doc.childCount) { handles.hidden = true; return; }
    hovered = index;
    const rect = element(index).getBoundingClientRect();
    place(handles, rect.left - 47, rect.top + 1);
  });
  document.addEventListener('mousedown', event => { if (!ui.contains(event.target as globalThis.Node)) hide(); });
  window.addEventListener('scroll', () => { if (dragging < 0) handles.hidden = true; if (!menu.querySelector('input,textarea')) hide(); });
  editor.on('update', () => { if (dragging < 0) handles.hidden = true; });
}
