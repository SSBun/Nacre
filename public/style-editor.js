const source = document.querySelector('textarea');
const fields = document.querySelector('#fields');
const sample = document.querySelector('iframe');
const statusLine = document.querySelector('#status');
const marker = '\n/* Nacre Design */\n';
const groups = [
  ['Typography', '#write', {'font-family':'Reading font','font-size':'Font size','line-height':'Line height','letter-spacing':'Letter spacing'}],
  ['Page', '#write', {'background-color':'Paper color',color:'Text color','max-width':'Column width','padding-inline':'Side padding'}],
  ['Paragraphs', '#write p', {'margin-bottom':'Spacing','text-indent':'Indent','text-align':'Alignment'}],
  ['Title', '#write h1', {color:'Color','font-size':'Size','font-weight':'Weight'}],
  ['Headings', '#write h2', {color:'Color','font-size':'Size','margin-top':'Space above'}],
  ['Links', '#write a', {color:'Color','text-decoration':'Decoration'}],
  ['Quotes', '#write blockquote', {'background-color':'Background','border-left-color':'Accent','font-style':'Style'}],
  ['Code blocks', '#write pre', {color:'Text','background-color':'Background','font-size':'Size','border-radius':'Corner radius'}],
  ['Tables', '#write th', {'background-color':'Header','font-weight':'Weight'}]
];
let original = '', builtIn = true, timer;
const paper = document.createElement('div');
paper.id = 'paper';
const papers = [
  ['Classic', '#faf7ef'], ['Paper', '#f5f2ea'], ['White', '#ffffff'],
  ['Graphite', '#292c30'], ['Midnight', '#17191c']
];
for (const [name, color] of papers) {
  const button = document.createElement('button');
  const dark = name === 'Graphite' || name === 'Midnight';
  const ink = dark ? '#e4e6e8' : '#252d29';
  button.textContent = name;
  button.style.background = color;
  button.style.color = ink;
  button.onclick = () => writeRules([
    ['body, #write', 'background-color', color], ['body, #write', 'color', ink],
    ['#write', '--ink', ink], ['#write', '--sheet', color],
    ['#write', '--link', dark ? '#8ad7c6' : '#126658'],
    ['#write :is(h1, h2, h3, h4, h5, h6)', 'color', ink],
    ['#write a', 'color', dark ? '#8ad7c6' : '#126658']
  ]);
  paper.append(button);
}
fields.append(paper);
const layout = document.createElement('select');
layout.add(new Option('Reading column', 'fixed'));
layout.add(new Option('Full width', 'full'));
layout.onchange = () => writeRules([['#write', 'width', '100%'],
  ['#write', 'max-width', layout.value === 'full' ? 'none' : 'var(--column-width, 940px)']]);
const ranges = {
  'font-size': [8, 28, 1, 'px'],
  'line-height': [1.4, 2.4, 0.05, ''],
  'max-width': [480, 1240, 10, 'px'],
  'margin-bottom': [0.2, 2, 0.02, 'em']
};
const controls = [];
const rules = document.createElement('details');
function setMode(css, preview = false) {
  document.body.classList.toggle('previewing', preview);
  document.querySelector('#preview').setAttribute('aria-pressed', String(preview));
  source.hidden = !css;
  fields.hidden = css;
  document.querySelector('#visual').setAttribute('aria-pressed', String(!preview && !css));
  document.querySelector('#code').setAttribute('aria-pressed', String(!preview && css));
  if (!css) refresh();
}
document.querySelector('#visual').onclick = () => setMode(false);
document.querySelector('#code').onclick = () => setMode(true);
document.querySelector('#preview').onclick = () => setMode(false, true);
matchMedia('(max-width:660px)').onchange = () => setMode(!source.hidden);
function update(selector, property, input) {
  let value = input.value.trim();
  if (/^\d+(\.\d+)?$/.test(value) && ['font-size', 'max-width', 'margin-bottom'].includes(property)) value += 'px';
  input.setCustomValidity('');
  if (value && (!CSS.supports(property, value) || /[;{}]/.test(value))) {
    input.setCustomValidity('Enter a CSS value, including units where needed.');
    input.reportValidity();
    return;
  }
  const target = property === 'background-color' && selector === '#write' ? 'body, #write' : selector;
  const changes = [[target, property, value]];
  if (property === 'max-width') changes.push(['#write', 'width', '100%']);
  if (property === 'margin-bottom') changes.push(['#write p', 'margin-top', value]);
  writeRules(changes);
}
function writeRules(changes) {
  const index = source.value.lastIndexOf(marker);
  const base = index < 0 ? source.value : source.value.slice(0, index);
  const sheet = readingStyle.parse(index < 0 ? '' : source.value.slice(index + marker.length));
  for (const [target, property, value] of changes) {
    let rule = [...sheet.cssRules].find(r => r.selectorText === target);
    if (!rule) rule = sheet.cssRules[sheet.insertRule(`${target} {}`, sheet.cssRules.length)];
    rule.style.setProperty(property, value, 'important');
  }
  source.value = base + marker + [...sheet.cssRules].map(r => r.cssText).join('\n');
  refresh();
}
for (const [name, selector, properties] of groups) {
  const title = document.createElement('h3');
  title.textContent = name;
  fields.append(title);
  if (name === 'Page') {
    const row = document.createElement('label');
    row.append('Reading width', layout);
    fields.append(row);
  }
  for (const [property, text] of Object.entries(properties)) {
    const label = document.createElement('label');
    const choices = {
      'font-family': [],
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
    let slider;
    const range = (selector === '#write' || selector === '#write p') && ranges[property];
    label.append(text);
    if (range) {
      slider = document.createElement('input');
      slider.type = 'range';
      slider.setAttribute('aria-label', text);
      [slider.min, slider.max, slider.step] = range;
      slider.oninput = () => {
        input.value = slider.value + range[3];
        update(selector, property, input);
      };
      const pair = document.createElement('span');
      pair.append(slider, input);
      label.append(pair);
    } else label.append(input);
    controls.push({input, slider, selector, property});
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
    const page = doc.querySelector('#write');
    const pageStyle = doc.defaultView.getComputedStyle(page);
    const full = pageStyle.maxWidth === 'none' && (page.style.width === '100%' || doc.documentElement.dataset.width === 'full' || /width:\s*100%/.test(source.value));
    layout.value = full ? 'full' : 'fixed';
    layout.disabled = false;
    for (const button of paper.children) {
      button.disabled = false;
      button.setAttribute('aria-pressed', String(button.style.backgroundColor === pageStyle.backgroundColor));
    }
    for (const {input, slider, selector, property} of controls) {
      const computed = doc.defaultView.getComputedStyle(doc.querySelector(selector));
      const value = computed.getPropertyValue(property);
      input.disabled = false;
      input.setCustomValidity('');
      if (input.type === 'color') {
        const canvas = document.createElement('canvas').getContext('2d');
        canvas.fillStyle = value;
        canvas.fillRect(0, 0, 1, 1);
        input.value = '#' + [...canvas.getImageData(0,0,1,1).data].slice(0,3).map(n => n.toString(16).padStart(2,'0')).join('');
      } else if (input instanceof HTMLSelectElement) {
        const option = property === 'font-family' ? value : value.split(' ')[0];
        if (![...input.options].some(o => o.value === option)) input.add(new Option(option, option));
        input.value = option;
      } else if (property === 'max-width' && value === 'none' && !full) {
        input.value = pageStyle.getPropertyValue('--column-width') || '940px';
      } else if (property === 'line-height' && value.endsWith('px')) {
        input.value = String(Math.round(parseFloat(value) / parseFloat(computed.fontSize) * 100) / 100);
      } else {
        input.value = value.replace(/-?\d+\.\d+px/g, n => `${Number(parseFloat(n).toFixed(2))}px`);
      }
      if (slider) {
        slider.disabled = false;
        const amount = parseFloat(input.value);
        if (property === 'margin-bottom' && input.value.endsWith('px')) {
          slider.value = amount / parseFloat(computed.fontSize);
        } else slider.value = Number.isFinite(amount) ? amount : slider.max;
      }
    }
    statusLine.className = '';
    statusLine.textContent = source.value !== original
      ? (builtIn ? 'Save & Apply creates a copy' : 'Unsaved changes')
      : `${builtIn ? 'Built-in' : 'Saved'} · ${sheet.cssRules.length} CSS rules`;
    return true;
  } catch (error) {
    for (const control of fields.querySelectorAll('input,select,button')) control.disabled = true;
    rules.replaceChildren();
    statusLine.className = 'error';
    statusLine.textContent = error.message;
    return false;
  }
}
source.oninput = () => { clearTimeout(timer); timer = setTimeout(refresh, 140); };
function loadStyle(css, isBuiltIn, prefs, fonts = []) {
  builtIn = isBuiltIn;
  const font = controls.find(c => c.property === 'font-family').input;
  font.replaceChildren(new Option('Theme default', ''), new Option('System', 'system-ui, sans-serif'), new Option('Serif', '"Songti SC", Georgia, serif'));
  for (const family of fonts) font.add(new Option(family, `"${family}", system-ui`));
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
