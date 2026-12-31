import React from 'react';
import { createRoot } from 'react-dom/client';
import { Excalidraw, MainMenu, exportToCanvas, loadFromBlob, serializeAsJSON } from '@excalidraw/excalidraw';
import '@excalidraw/excalidraw/index.css';

const root = document.querySelector('#board');
const send = message => window.webkit.messageHandlers.whiteboard.postMessage(message);
const appearance = matchMedia('(prefers-color-scheme: dark)');
let api;
let previous;
let dirty = false;

// Ignore viewport, cursor and selection changes. Persist file data with the scene.
function changed(elements, state, files) {
  const revision = JSON.stringify([state.viewBackgroundColor, state.gridSize, state.gridStep,
    elements.map(e => [e.id, e.version, e.versionNonce, e.isDeleted]), Object.keys(files)]);
  if (previous !== undefined && revision !== previous && !dirty) {
    dirty = true;
    send('changed');
  }
  previous = revision;
}

window.board = {
  async thumbnail(json, dark) {
    const scene = await loadFromBlob(new Blob([json], { type: 'application/vnd.excalidraw+json' }));
    if (!scene.elements?.length) return '';
    const canvas = await exportToCanvas({ elements: scene.elements, files: scene.files,
      appState: { ...scene.appState, exportBackground: true, exportWithDarkMode: false },
      exportPadding: 18, maxWidthOrHeight: 720 });
    const card = document.createElement('canvas');
    card.width = 630;
    card.height = 891;
    const ctx = card.getContext('2d');
    ctx.fillStyle = scene.appState?.viewBackgroundColor || '#ffffff';
    ctx.fillRect(0, 0, card.width, card.height);
    const scale = Math.min(574 / canvas.width, 820 / canvas.height);
    const w = canvas.width * scale, h = canvas.height * scale;
    ctx.drawImage(canvas, (card.width - w) / 2, (card.height - h) / 2, w, h);
    // WebKit may ignore canvas filters. Invert lightness while retaining hue.
    if (dark) {
      const pixels = ctx.getImageData(0, 0, card.width, card.height);
      const rgb = pixels.data;
      for (let i = 0; i < rgb.length; i += 4) {
        const delta = 255 - Math.max(rgb[i], rgb[i + 1], rgb[i + 2]) - Math.min(rgb[i], rgb[i + 1], rgb[i + 2]);
        for (let c = i; c < i + 3; c++) rgb[c] = 18 + (rgb[c] + delta) * 0.86;
      }
      ctx.putImageData(pixels, 0, 0);
    }
    return card.toDataURL().split(',')[1];
  },
  async open(json, chinese) {
    const scene = json ? await loadFromBlob(new Blob([json], { type: 'application/vnd.excalidraw+json' })) : null;
    const editor = createRoot(root);
    const render = () => editor.render(
      <Excalidraw initialData={scene} langCode={chinese ? 'zh-CN' : 'en'}
        theme={appearance.matches ? 'dark' : 'light'}
        excalidrawAPI={instance => { api = instance; }} onChange={changed}
        onLinkOpen={(_, event) => event.preventDefault()}
        UIOptions={{canvasActions:{loadScene:false,saveToActiveFile:false,export:false,saveAsImage:false}}}>
        <MainMenu>
          <MainMenu.DefaultItems.ClearCanvas />
          <MainMenu.DefaultItems.ChangeCanvasBackground />
          <MainMenu.DefaultItems.Help />
        </MainMenu>
      </Excalidraw>
    );
    render();
    appearance.addEventListener('change', render);
    for (let i = 0; i < 200; i++) {
      await new Promise(resolve => setTimeout(resolve, 50));
      if (api && !api.getAppState().isLoading && root.querySelector('canvas')) {
        changed(api.getSceneElementsIncludingDeleted(), api.getAppState(), api.getFiles());
        return true;
      }
    }
    throw Error('Excalidraw did not initialize');
  },
  snapshot() {
    const json = serializeAsJSON(api.getSceneElements(), api.getAppState(), api.getFiles(), 'local');
    dirty = false;
    return json;
  },
};
window.addEventListener('keydown', event => {
  if ((event.metaKey || event.ctrlKey) && ['s','o'].includes(event.key.toLowerCase())) {
    event.preventDefault();
    event.stopImmediatePropagation();
    send(event.key.toLowerCase() === 's' ? 'save' : 'open');
  }
}, true);
