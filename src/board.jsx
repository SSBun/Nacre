import React from 'react';
import { createRoot } from 'react-dom/client';
import { Excalidraw, MainMenu, loadFromBlob, serializeAsJSON } from '@excalidraw/excalidraw';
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
