import { Editor, Extension, Node, type JSONContent } from '@tiptap/core';
import StarterKit from '@tiptap/starter-kit';
import { Markdown } from '@tiptap/markdown';
import { Fragment, Slice, type Node as PMNode } from '@tiptap/pm/model';
import { createArticle, sourceBlocks } from './article.ts';
import { tableExtensions, writeTable } from './live-table.ts';
import { installEditingTools } from './live-tools.ts';

// Unsupported structures are indivisible nodes, never reconstructed from rendered HTML.
const Original = Node.create({
  name: 'original', group: 'block', atom: true, selectable: true, isolating: true,
  addAttributes: () => ({ raw: {default: '', rendered: false} }),
  renderMarkdown: node => String(node.attrs?.raw ?? ''),
  renderHTML: () => ['div', {class: 'original-block'}],
  addNodeView: () => ({node}) => {
    const dom = document.createElement('div');
    dom.className = 'original-block';
    dom.contentEditable = 'false';
    const article = createArticle(node.attrs.raw).article;
    dom.append(...article.childNodes);
    if (!dom.childNodes.length) {
      const pre = document.createElement('pre');
      pre.textContent = node.attrs.raw;
      dom.append(pre);
    }
    return {dom, ignoreMutation: () => true};
  }
});

const Origin = Extension.create({
  name: 'sourceOrigin',
  addGlobalAttributes: () => [{
    types: ['paragraph', 'heading', 'blockquote', 'bulletList', 'orderedList', 'horizontalRule', 'codeBlock', 'table', 'original'],
    attributes: { origin: {default: null, rendered: false, keepOnSplit: false} }
  }]
});

export function mountLiveEditor(host: HTMLElement, source: string, change: (source: string) => void, exit: () => void, editing: boolean) {
  const {prefix, blocks, tail} = sourceBlocks(source);
  const newline = source.match(/\r\n?|\n/)?.[0] ?? '\n';
  const editor = new Editor({
    element: null, editable: editing,
    extensions: [StarterKit.configure({link: {openOnClick: false, autolink: false}, underline: false, trailingNode: false}), ...tableExtensions, Markdown, Origin, Original],
    injectCSS: false,
    editorProps: {
      attributes: {id: 'write', 'data-kind': 'markdown', 'aria-label': 'Live Markdown editor', spellcheck: 'true'},
      // A pasted page cannot supply editor nodes, images or reader commands.
      handleKeyDown(view, event) {
        const {$from} = view.state.selection;
        if (!view.editable || event.isComposing || event.key !== 'Enter' || $from.depth < 2 ||
            !['tableCell', 'tableHeader'].includes($from.node(-1).type.name)) return false;
        if (event.shiftKey) editor.commands.goToPreviousCell();
        else editor.commands.goToNextCell();
        return true;
      },
      handlePaste(view, event) {
        const value = event.clipboardData?.getData('text/plain');
        if (!value) return true;
        const {schema, tr, selection} = view.state;
        if (selection.$from.depth >= 2 && ['tableCell','tableHeader'].includes(selection.$from.node(-1).type.name)) {
          view.dispatch(tr.insertText(value.replace(/[\r\n]+/g, ' ')));
        } else if (selection.$from.parent.type.spec.code || !/[\r\n]/.test(value)) view.dispatch(tr.insertText(value));
        else {
          const lines = value.split(/\r\n?|\n/).map(line => schema.nodes.paragraph.create(null, line ? schema.text(line) : null));
          view.dispatch(tr.replaceSelection(new Slice(Fragment.fromArray(lines), 1, 1)).scrollIntoView());
        }
        return true;
      },
      handleDrop: () => true
    }
  });
  const markdown = editor.markdown!;
  function parse(raw: string, type: string): JSONContent {
    const fallback = {type: 'original', attrs: {raw}};
    if (type === 'table_open') {
      // Keep unsupported embedded markup intact instead of dropping it on writeback.
      if (/!\[|<\/?[a-z!]|\[\^|\]\[/i.test(raw)) return fallback;
      try {
        const nodes = markdown.parse(raw).content;
        if (nodes?.length !== 1 || nodes[0].type !== 'table') return fallback;
        const table = editor.schema.nodeFromJSON(nodes[0]);
        table.check();
        if (table.childCount + 1 !== raw.split(/\r\n?|\n/).length) return fallback;
        return nodes[0];
      } catch { return fallback; }
    }
    if (!['paragraph_open', 'heading_open', 'blockquote_open', 'bullet_list_open', 'ordered_list_open', 'hr', 'fence'].includes(type)
        || /\[[^\]\n]+\](?!\()/.test(raw)
        || /!\[|<\/?[a-z!]|\[\^|\]\[|\$|^\s*[-*+]\s+\[[ xX]\]|^\s*(```|~~~)\s*mermaid|^\s*>\s*\[!|^\[toc\]/im.test(raw)) return fallback;
    try {
      const nodes = markdown.parse(raw).content;
      if (nodes?.length !== 1) return fallback;
      const node = editor.schema.nodeFromJSON(nodes[0]);
      node.check();
      if (!node.textContent && !['horizontalRule', 'codeBlock'].includes(node.type.name)) return fallback;
      return nodes[0];
    } catch { return fallback; }
  }
  const initial = blocks.map(({raw, type}, origin) => {
    const node = parse(raw, type);
    return {...node, attrs: {...node.attrs, origin}};
  });
  host.replaceChildren();
  editor.mount(host);
  editor.chain().setMeta('addToHistory', false).setContent({type:'doc', content: initial.length ? initial : [{type:'paragraph'}]}, {emitUpdate: false}).run();
  const root = editor.view.dom;
  if (prefix) {
    const meta = document.createElement('pre');
    meta.className = 'md-meta-block live-meta';
    meta.textContent = prefix.trimEnd();
    host.prepend(meta);
  }
  const originals = editor.state.doc;
  const cache = new WeakMap<PMNode, string>();
  function serialize(node: PMNode): string {
    const index = node.attrs.origin;
    if (Number.isInteger(index) && blocks[index] && node.eq(originals.child(index))) return blocks[index].raw;
    if (node.type.name === 'original') return node.attrs.raw;
    let value = cache.get(node);
    if (value === undefined) {
      const encode = (part: PMNode) => markdown.serialize({type:'doc', content:[part.toJSON()]});
      value = node.type.name === 'table' && Number.isInteger(index) && blocks[index]?.type === 'table_open'
        ? writeTable(node, originals.child(index), blocks[index].raw, encode)
        : encode(node).replace(/\r\n?|\n/g, newline);
      cache.set(node, value);
    }
    return value;
  }
  function text() {
    const doc = editor.state.doc;
    if (doc.eq(originals)) return source;
    let result = prefix + (blocks[0]?.gap ?? '');
    if (prefix && !/[\n\r]$/.test(result)) result += newline;
    let previous: number | null = null;
    doc.forEach((node, _, i) => {
      const origin = node.attrs.origin;
      if (i > 0) result += previous !== null && origin === previous + 1 && blocks[origin]
        ? blocks[origin].gap : newline + newline;
      result += serialize(node);
      previous = origin;
    });
    return result + tail;
  }
  let last = source;
  editor.on('update', () => {
    if (!editor.isEditable) return;
    const next = text();
    if (last !== next) { last = next; change(next); }
  });
  const tools = installEditingTools(editor, exit);
  function setEditing(enabled: boolean) {
    editor.setEditable(enabled, false);
    tools(enabled);
    if (enabled) root.focus({preventScroll:true});
    else root.blur();
  }
  setEditing(editing);
  return {root, setEditing, destroy: () => editor.destroy()};
}
