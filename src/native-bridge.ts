import { invoke as tauriInvoke } from "@tauri-apps/api/core";

type FolioWindow = Window & {
  webkit?: { messageHandlers?: { folio?: { postMessage(message: unknown): Promise<unknown> } } };
  folioAction?: (action: string, value: unknown) => Promise<unknown>;
};

export const folioWindow = window as FolioWindow;
const nativeHandler = folioWindow.webkit?.messageHandlers?.folio;
export const isNativeMac = Boolean(nativeHandler);

export function invoke<T>(command: string, args?: Record<string, unknown>): Promise<T> {
  if (nativeHandler) return nativeHandler.postMessage({ command, args: args ?? {} }) as Promise<T>;
  return tauriInvoke<T>(command, args);
}
