const source = document.querySelector('textarea');
const fields = document.querySelector('#fields');
const sample = document.querySelector('iframe');
const statusLine = document.querySelector('#status');
const marker = '\n/* Nacre Design */\n';
const groups = [
  ['Page', '#write', {'background-color':'Paper',color:'Text','max-width':'Max width','padding-inline':'Side padding'}],
  ['Typography', '#write', {'font-family':'Font family','font-size':'Font size','line-height':'Line height','letter-spacing':'Letter spacing'}],
  ['Paragraphs', '#write p', {'margin-bottom':'Spacing','text-indent':'Indent','text-align':'Alignment'}],
  ['Title', '#write h1', {color:'Color','font-size':'Size','font-weight':'Weight'}],
  ['Headings', '#write h2', {color:'Color','font-size':'Size','margin-top':'Space above'}],
  ['Links', '#write a', {color:'Color','text-decoration':'Decoration'}],
  ['Quotes', '#write blockquote', {'background-color':'Background','border-left-color':'Accent','font-style':'Style'}],
  ['Code blocks', '#write pre', {color:'Text','background-color':'Background','font-size':'Size','border-radius':'Corner radius'}],
  ['Tables', '#write th', {'background-color':'Header','font-weight':'Weight'}]
];
let original = '', locked = true, timer;
const controls = [];
const rules = document.createElement('details');
function setMode(css) {
  source.hidden = !css;
  fields.hidden = css;
  document.querySelector('#visual').setAttribute('aria-pressed', String(!css));
  document.querySelector('#code').setAttribute('aria-pressed', String(css));
  if (!css) refresh();
}
document.querySelector('#visual').onclick = () => setMode(false);
document.querySelector('#code').onclick = () => setMode(true);
function update(selector, property, input) {
  const value = input.value.trim();
  input.setCustomValidity('');
  if (value && (!CSS.supports(property, value) || /[;{}]/.test(value))) {
    input.setCustomValidity('Enter a CSS value, including units where needed.');
    input.reportValidity();
    return;
  }
  const index = source.value.lastIndexOf(marker);
  const base = index < 0 ? source.value : source.value.slice(0, index);
  const sheet = readingStyle.parse(index < 0 ? '' : source.value.slice(index + marker.length));
  const target = property === 'background-color' && selector === '#write' ? 'body, #write' : selector;
  let rule = [...sheet.cssRules].find(r => r.selectorText === target);
  if (!rule) rule = sheet.cssRules[sheet.insertRule(`${target} {}`, sheet.cssRules.length)];
  rule.style.setProperty(property, value, 'important');
  source.value = base + marker + [...sheet.cssRules].map(r => r.cssText).join('\n');
  refresh();
}
for (const [name, selector, properties] of groups) {
  const title = document.createElement('h3');
  title.textContent = name;
  fields.append(title);
  for (const [property, text] of Object.entries(properties)) {
    const label = document.createElement('label');
    const choices = {
      'text-align': ['start', 'left', 'center', 'right', 'justify'],
      'font-style': ['normal', 'italic', 'oblique'],
      'font-weight': ['300', '400', '500', '600', '700', '800', '900'],
      'text-decoration': ['none', 'underline', 'overline', 'line-through']
    }[property];
    const input = document.createElement(choices ? 'select' : 'input');
    if (choices) choices.forEach(value => input.add(new Option(value, value)));
    else input.type = property.endsWith('color') ? 'color' : 'text';
    input.title = `${selector} · ${property}`;
    input.onchange = () => update(selector, property, input);
    controls.push({input, selector, property});
    label.append(text, input);
    fields.append(label);
  }
}
fields.append(rules);
function refresh() {
  clearTimeout(timer);
  try {
    const sheet = readingStyle.parse(source.value);
    const doc = sample.contentDocument;
    readingStyle.apply(doc, source.value);
    const summary = document.createElement('summary');
    summary.textContent = `Parsed CSS · ${sheet.cssRules.length} rules`;
    const pre = document.createElement('pre');
    pre.textContent = [...sheet.cssRules].map(rule => rule.cssText).join('\n\n');
    rules.replaceChildren(summary, pre);
    for (const {input, selector, property} of controls) {
      const computed = doc.defaultView.getComputedStyle(doc.querySelector(selector));
      const value = computed.getPropertyValue(property);
      input.disabled = locked;
      input.setCustomValidity('');
      if (input.type === 'color') {
        const canvas = document.createElement('canvas').getContext('2d');
        canvas.fillStyle = value;
        canvas.fillRect(0, 0, 1, 1);
        input.value = '#' + [...canvas.getImageData(0,0,1,1).data].slice(0,3).map(n => n.toString(16).padStart(2,'0')).join('');
      } else if (input instanceof HTMLSelectElement) {
        const option = value.split(' ')[0];
        if (![...input.options].some(o => o.value === option)) input.add(new Option(option, option));
        input.value = option;
      } else if (property === 'line-height' && value.endsWith('px')) {
        input.value = String(Math.round(parseFloat(value) / parseFloat(computed.fontSize) * 100) / 100);
      } else {
        input.value = value.replace(/-?\d+\.\d+px/g, n => `${Number(parseFloat(n).toFixed(2))}px`);
      }
    }
    statusLine.className = '';
    statusLine.textContent = locked ? 'Built-in · Duplicate to edit' : `${sheet.cssRules.length} rules · ${source.value === original ? 'Saved' : 'Unsaved changes'} · CSS values accept units`;
    return true;
  } catch (error) {
    for (const {input} of controls) input.disabled = true;
    rules.replaceChildren();
    statusLine.className = 'error';
    statusLine.textContent = error.message;
    return false;
  }
}
source.oninput = () => { clearTimeout(timer); timer = setTimeout(refresh, 140); };
function loadStyle(css, readOnly, prefs) {
  locked = source.readOnly = readOnly;
  source.value = original = css;
  const root = sample.contentDocument.documentElement;
  root.dataset.paper = prefs.paper ?? 'classic';
  root.dataset.width = prefs.readingWidth;
  root.style.setProperty('--reader-size', `${prefs.fontSize}px`);
  root.style.setProperty('--reader-leading', prefs.lineHeight);
  root.style.setProperty('--paragraph-gap', `${prefs.paragraphSpacing ?? 0.72}em`);
  root.style.setProperty('--column-width', `${prefs.columnWidth ?? 940}px`);
  root.style.removeProperty('--reader-font');
  if (prefs.font === 'system') root.style.setProperty('--reader-font', 'system-ui, sans-serif');
  if (prefs.font === 'serif') root.style.setProperty('--reader-font', '"Songti SC", Georgia, serif');
  if (prefs.font.startsWith('installed:')) root.style.setProperty('--reader-font', `"${CSS.escape(prefs.font.slice(10))}", system-ui`);
  sample.contentWindow.scrollTo(0, 0);
  fields.scrollTop = 0;
  if (!refresh()) setMode(true);
}
function draft() {
  document.activeElement?.blur();
  return {css: source.value, dirty: source.value !== original, valid: !fields.querySelector(':invalid') && refresh()};
}
new ResizeObserver(() => { document.querySelector('#info').textContent = `${sample.clientWidth} px`; }).observe(sample);
