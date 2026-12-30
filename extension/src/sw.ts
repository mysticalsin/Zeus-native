// ZEUS extension service worker. Holds one native-messaging port to com.zeus.bridge (an open
// native port keeps the MV3 service worker alive) and answers the app's browser requests.

import { pageContext, clickElement, typeInto, fillComposer, indexElements, actOnElement, scrollPage, extractText, inspectPage, mediaState, mediaCommand } from "./page";

const HOST = "com.zeus.bridge";
const RECONNECT_MS = 5_000;
const MAX_RESPONSE_BYTES = 512 * 1024;
const MAX_TABS_LIST = 100;

type BridgeRequest = { id: string; type: string; params: Record<string, unknown> };
type BridgeResponse = {
  id: string;
  ok: boolean;
  result?: unknown;
  error?: { code: string; site?: string; message?: string };
};

/** A consent applies to one tab and document. A same-URL reload is a different document. */
type ActionTarget = { tabId: number; url: string; documentId?: string; requiresActive: boolean };

class BridgeFailure extends Error {
  constructor(readonly code: string, message: string) {
    super(message);
  }
}

/** The AI web apps ZEUS can hand a prompt to. They run in your own logged-in tabs. */
const ASSISTANTS: Record<string, { url: string; allowedOrigins: string[] }> = {
  chatgpt: { url: "https://chatgpt.com/", allowedOrigins: ["https://chatgpt.com", "https://chat.openai.com"] },
  claude: { url: "https://claude.ai/new", allowedOrigins: ["https://claude.ai"] },
  dust: { url: "https://dust.tt/home", allowedOrigins: ["https://dust.tt"] },
};

let port: chrome.runtime.Port | null = null;
let hostInfo: { version?: string } | null = null;
let lastError: string | undefined;
let reconnectTimer: ReturnType<typeof setTimeout> | null = null;

function scheduleReconnect(): void {
  if (reconnectTimer !== null) {
    clearTimeout(reconnectTimer);
    reconnectTimer = null;
  }
  reconnectTimer = setTimeout(() => {
    reconnectTimer = null;
    connect();
  }, RECONNECT_MS);
}

function utf8ByteLength(text: string): number {
  let bytes = 0;
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i);
    if (code < 0x80) bytes += 1;
    else if (code < 0x800) bytes += 2;
    else if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      bytes += 4;
      i++;
    } else bytes += 3;
  }
  return bytes;
}

function connect(): void {
  if (port) return;
  if (reconnectTimer !== null) {
    clearTimeout(reconnectTimer);
    reconnectTimer = null;
  }
  let connection: chrome.runtime.Port;
  try {
    connection = chrome.runtime.connectNative(HOST);
    port = connection;
  } catch (error) {
    console.warn("[ZEUS] connectNative failed", error);
    scheduleReconnect();
    return;
  }
  connection.onMessage.addListener((message: BridgeRequest | BridgeResponse) => {
    if (port !== connection) return;
    if ("ok" in message) {
      if (message.id === "hello") {
        console.info("[ZEUS] bridge connected", message.result);
        hostInfo = message.ok ? (message.result as { version?: string }) ?? {} : null;
        lastError = message.ok ? undefined : message.error?.message ?? "Bridge handshake failed.";
        void chrome.storage.local.set({ bridgeConnected: message.ok });
      }
      return;
    }
    void answer(message, connection);
  });
  const disconnected = () => {
    if (port !== connection) return;
    console.warn("[ZEUS] bridge disconnected", chrome.runtime.lastError?.message);
    port = null;
    hostInfo = null;
    lastError = chrome.runtime.lastError?.message ?? "The native bridge connection closed.";
    void chrome.storage.local.set({ bridgeConnected: false });
    scheduleReconnect();
  };
  connection.onDisconnect.addListener(disconnected);
  try { connection.postMessage({ id: "hello", type: "ping", params: {} }); }
  catch { disconnected(); }
}

async function answer(request: BridgeRequest, connection: chrome.runtime.Port): Promise<void> {
  let response: BridgeResponse;
  try {
    response = { id: request.id, ok: true, result: await handle(request) };
  } catch (error) {
    const code = error instanceof BridgeFailure ? error.code : "failed";
    response = { id: request.id, ok: false, error: { code, message: String((error as Error).message ?? error).slice(0, 500) } };
  }
  // Never exceed the native messaging bridge ceiling (~1 MB); cap responses cleanly at 512 KB.
  try {
    const serialized = JSON.stringify(response);
    if (serialized && utf8ByteLength(serialized) > MAX_RESPONSE_BYTES) {
      response = {
        id: request.id,
        ok: false,
        error: { code: "response_too_large", message: "The page returned too much data for the bridge." },
      };
    }
  } catch {
    response = {
      id: request.id,
      ok: false,
      error: { code: "serialization_failed", message: "The page returned data that could not be serialized." },
    };
  }
  // Work already dispatched may finish after disconnect. Its outcome belongs only to that
  // session; never replay the request or settle a reused ID on a replacement native port.
  if (port !== connection) return;
  try { connection.postMessage(response); }
  catch { /* Chrome can retire the port before delivering its disconnect notification. */ }
}

async function handle({ type, params }: BridgeRequest): Promise<unknown> {
  switch (type) {
    case "ping":
      return { pong: true, extension: chrome.runtime.id, version: chrome.runtime.getManifest().version };

    // Read only, like page.context: title, artist and position of the media in a few tabs. Never a call, a private
    // window or a page that is not a web page.
    case "media.state":
      return mediaStateReply(params);

    // Play, pause or seek the media of one captured document. Next and previous have no path: an extension cannot
    // call a page's media session handlers.
    case "media.command": {
      const action = params.action;
      if (action === "next" || action === "previous") {
        throw new BridgeFailure("not_supported", "A web page's next and previous can't be pressed from outside it.");
      }
      if (action !== "play" && action !== "pause" && action !== "seek") throw new BridgeFailure("bad_request", "Unknown media action");
      const fingerprint = requireString(params.fingerprint, "fingerprint");
      let seconds: number | null = null;
      if (action === "seek") {
        if (typeof params.seconds !== "number" || !Number.isFinite(params.seconds)) throw new BridgeFailure("bad_request", "Missing seconds");
        seconds = params.seconds;
      }
      const target = await validatedTarget(params, true);
      return runTarget(target, mediaCommand, [action, seconds, fingerprint, target.url]);
    }

    case "tabs.list": {
      const tabs = (await chrome.tabs.query({})).filter((tab) => !tab.incognito).slice(0, MAX_TABS_LIST);
      return tabs.map((tab) => ({
        id: tab.id,
        title: (tab.title ?? "").slice(0, 200),
        url: (tab.url ?? "").slice(0, 2_048),
        active: tab.active,
        windowId: tab.windowId,
        openerTabId: tab.openerTabId,
      }));
    }

    case "page.context": {
      const target = params.pageTarget ? await validatedTarget(params) : await captureTarget(await activeTab());
      const tab = await chrome.tabs.get(target.tabId);
      assertNotIncognito(tab);
      const base = { tabId: tab.id, url: target.url, title: (tab.title ?? "").slice(0, 500), target };
      if (!scriptable(tab.url)) return base;
      const limit = Math.round(clamp(params.limit, 0, 20_000, 6_000));
      return { ...base, ...(await runTarget(target, pageContext, [limit, target.url])) };
    }

    // Read immediately before presenting a consent card. No page text is read here.
    case "page.target": {
      const explicit = params.tabId !== undefined || params.title !== undefined;
      const tab = explicit ? await findTab(params) : await activeTab();
      assertNotIncognito(tab);
      return { ...(await captureTarget(tab, !explicit)), title: (tab.title ?? "").slice(0, 500) };
    }

    case "tab.open": {
      const url = validateOpenURL(requireString(params.url, "url"));
      const tab = await chrome.tabs.create({ url, active: true });
      await focus(tab);
      return { tabId: tab.id };
    }

    case "page.click": {
      const target = await validatedTarget(params, true);
      return runTarget(target, clickElement, [requireString(params.text, "text"), target.url]);
    }

    case "page.type": {
      const target = await validatedTarget(params, true);
      const field = typeof params.target === "string" ? params.target : "";
      return runTarget(target, typeInto, [field, requireString(params.text, "text"), params.submit === true, target.url]);
    }

    // Indexed actions: numbered elements and the commands that act on them by number. A number
    // from an older page state fails with "stale_elements" (see page.ts).
    case "page.elements": {
      const target = params.pageTarget ? await validatedTarget(params) : await captureTarget(await activeTab());
      const tab = await chrome.tabs.get(target.tabId);
      assertNotIncognito(tab);
      const base = { tabId: tab.id, url: target.url, title: (tab.title ?? "").slice(0, 500), target };
      if (!scriptable(tab.url)) return { ...base, state: "", total: 0, elements: [] };
      return { ...base, ...(await runTarget(target, indexElements, [Math.round(clamp(params.max, 1, 150, 150)), target.url])) };
    }

    case "page.click_index": {
      const target = await validatedTarget(params, true);
      return runTarget(target, actOnElement, ["click", requireIndex(params.index), stateOf(params), {}, target.url]);
    }

    case "page.type_index": {
      const target = await validatedTarget(params, true);
      const text = typeof params.text === "string" ? params.text : "";
      return runTarget(target, actOnElement, ["type", requireIndex(params.index), stateOf(params), { text, submit: params.submit === true }, target.url]);
    }

    case "page.select": {
      const target = await validatedTarget(params, true);
      const option = requireString(params.option, "option");
      return runTarget(target, actOnElement, ["select", requireIndex(params.index), stateOf(params), { option }, target.url]);
    }

    case "page.scroll": {
      if (params.pageTarget) {
        const target = await validatedTarget(params, true);
        if (params.index !== undefined) {
          return runTarget(target, actOnElement, ["scroll", requireIndex(params.index), stateOf(params), {}, target.url]);
        }
        const direction = params.direction === "up" ? "up" : "down";
        return runTarget(target, scrollPage, [direction, clamp(params.pages, 0.1, 10, 1), target.url]);
      }
      const tab = await activeTab();
      assertNotIncognito(tab);
      ensureScriptable(tab);
      if (params.index !== undefined) {
        return run(tab.id!, actOnElement, ["scroll", requireIndex(params.index), stateOf(params), {}, tab.url]);
      }
      const direction = params.direction === "up" ? "up" : "down";
      return run(tab.id!, scrollPage, [direction, clamp(params.pages, 0.1, 10, 1), tab.url]);
    }

    case "page.extract": {
      const limit = Math.round(clamp(params.limit, 200, 20_000, 4_000));
      if (params.pageTarget) {
        const target = await validatedTarget(params, true);
        return { tabId: target.tabId, ...(await runTarget(target, extractText, [limit, target.url])) };
      }
      const tab = await activeTab();
      assertNotIncognito(tab);
      ensureScriptable(tab);
      return { tabId: tab.id, ...(await run(tab.id!, extractText, [limit, tab.url])) };
    }

    case "page.inspect": {
      let target: ActionTarget;
      if (params.pageTarget) {
        const rawTarget = params.pageTarget as Partial<ActionTarget>;
        if (!Number.isInteger(rawTarget.tabId)) {
          throw new BridgeFailure("stale_target", "Read page.target before inspecting this page.");
        }
        let preTab: chrome.tabs.Tab;
        try { preTab = await chrome.tabs.get(rawTarget.tabId!); }
        catch { throw new BridgeFailure("stale_target", "The approved tab was closed. Nothing was changed."); }
        if (preTab.incognito) assertNotIncognito(preTab);
        assertNotIncognito(preTab);
        ensureScriptable(preTab);
        target = await validatedTarget(params, true);
      } else {
        const active = await activeTab();
        if (active.incognito) assertNotIncognito(active);
        assertNotIncognito(active);
        ensureScriptable(active);
        target = await captureTarget(active);
      }
      const topic = typeof params.topic === "string" ? params.topic : "structure";
      return { tabId: target.tabId, target, ...(await runTarget(target, inspectPage, [topic, target.url])) };
    }

    case "tab.back":
    case "tab.forward": {
      const target = await validatedTarget(params);
      try {
        if (type === "tab.back") await chrome.tabs.goBack(target.tabId);
        else await chrome.tabs.goForward(target.tabId);
      } catch {
        throw new BridgeFailure("no_history", type === "tab.back" ? "There's no earlier page in this tab." : "There's no later page in this tab.");
      }
      await loaded(target.tabId);
      return { tabId: target.tabId };
    }

    case "tab.find": {
      const tab = await findTab(params);
      return { tabId: tab.id, title: (tab.title ?? "").slice(0, 500), url: (tab.url ?? "").slice(0, 2_048) };
    }

    case "tab.switch": {
      const tab = await findTab(params);
      await chrome.tabs.update(tab.id!, { active: true });
      await focus(tab);
      return { tabId: tab.id, title: (tab.title ?? "").slice(0, 500), url: (tab.url ?? "").slice(0, 2_048) };
    }

    case "tab.close": {
      const target = await validatedTarget(params);
      await chrome.tabs.remove(target.tabId);
      return { closed: target.tabId };
    }

    case "ai.ask": {
      const which = requireString(params.which, "which").toLowerCase();
      const assistant = ASSISTANTS[which];
      if (!assistant) throw new BridgeFailure("unknown_assistant", `No assistant called ${which}`);
      const prompt = typeof params.prompt === "string" ? params.prompt : "";
      const tab = await chrome.tabs.create({ url: assistant.url, active: true });
      await focus(tab);
      await loaded(tab.id!);
      if (!prompt) return { tabId: tab.id, filled: false };
      let current: chrome.tabs.Tab;
      try { current = await chrome.tabs.get(tab.id!); }
      catch { throw new BridgeFailure("stale_target", "The assistant tab was closed before Zeus could send your prompt."); }
      assertNotIncognito(current);
      let currentOrigin = "";
      try { currentOrigin = current.url ? new URL(current.url).origin : ""; }
      catch { currentOrigin = ""; }
      if (!assistant.allowedOrigins.includes(currentOrigin)) {
        throw new BridgeFailure("unexpected_origin", `The ${which} tab redirected to another site, so Zeus did not send your prompt.`);
      }
      const result = await run(tab.id!, fillComposer, [prompt, params.send !== false, assistant.allowedOrigins]);
      return { tabId: tab.id, ...result };
    }

    default:
      throw new BridgeFailure("unknown_type", type);
  }
}

// MARK: media

const MEDIA_TABS = 4;
const MEDIA_TAB_BUDGET_MS = 400;
const MEDIA_TEXT = 300;
const MEDIA_URL = 2048;

type MediaTarget = { tabId: number; documentId: string };
type MediaItem = {
  tabId: number; documentId: string; url: string; audible: boolean; title: string; artist: string; album: string;
  artworkURL?: string; playbackState: string; currentTime: number; duration: number | null; playbackRate: number;
  paused: boolean; seekable: boolean; fingerprint: string;
};
type MediaReply = { items: MediaItem[]; gone: MediaTarget[]; stale?: boolean };

// One read at a time: a read that arrives during another gets the last reply, marked stale, so slow tabs never
// pile work up behind the bridge's own pending timeout.
let mediaReading = false;
let lastMediaReply: MediaReply = { items: [], gone: [] };

async function mediaStateReply(params: Record<string, unknown>): Promise<MediaReply> {
  if (mediaReading) return { ...lastMediaReply, stale: true };
  mediaReading = true;
  try {
    const known = (Array.isArray(params.known) ? params.known : [])
      .filter((entry): entry is MediaTarget => !!entry && Number.isInteger(entry.tabId) && typeof entry.documentId === "string")
      .slice(0, MEDIA_TABS);
    lastMediaReply = await readMedia(known);
    return lastMediaReply;
  } finally {
    mediaReading = false;
  }
}

async function readMedia(known: MediaTarget[]): Promise<MediaReply> {
  const wanted = new Map<number, chrome.tabs.Tab>();
  for (const tab of await chrome.tabs.query({ audible: true })) if (tab.id !== undefined) wanted.set(tab.id, tab);
  const gone: MediaTarget[] = [];
  for (const entry of known) {
    if (wanted.has(entry.tabId)) continue;
    try { wanted.set(entry.tabId, await chrome.tabs.get(entry.tabId)); }
    catch { gone.push(entry); }
  }
  const knownDocuments = new Map(known.map((entry) => [entry.tabId, entry.documentId]));
  const eligible: chrome.tabs.Tab[] = [];
  for (const tab of [...wanted.values()].slice(0, MEDIA_TABS)) {
    const documentId = knownDocuments.get(tab.id!);
    // A private window, a discarded tab or a page that is not a web page is never read, and is dropped if known.
    if (tab.incognito || tab.discarded || !scriptable(tab.url) || tab.url!.length > MEDIA_URL) {
      if (documentId !== undefined) gone.push({ tabId: tab.id!, documentId });
      continue;
    }
    eligible.push(tab);
  }
  const items: MediaItem[] = [];
  const outcomes = await Promise.all(eligible.map((tab) => readMediaTab(tab, knownDocuments.get(tab.id!))));
  for (const outcome of outcomes) {
    if (!outcome) continue;
    if (outcome.item) items.push(outcome.item);
    gone.push(...outcome.gone);
  }
  return { items, gone };
}

/** One tab's read, raced against its own budget. A slow or failed tab is left out, never an error and never gone. */
async function readMediaTab(tab: chrome.tabs.Tab, knownDocumentId: string | undefined): Promise<{ item?: MediaItem; gone: MediaTarget[] } | undefined> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const budget = new Promise<undefined>((resolve) => { timer = setTimeout(() => resolve(undefined), MEDIA_TAB_BUDGET_MS); });
  try {
    return await Promise.race([budget, mediaTabRead(tab, knownDocumentId).catch(() => undefined)]);
  } finally {
    clearTimeout(timer);
  }
}

async function mediaTabRead(tab: chrome.tabs.Tab, knownDocumentId: string | undefined): Promise<{ item?: MediaItem; gone: MediaTarget[] } | undefined> {
  const [frame] = await chrome.scripting.executeScript({ target: { tabId: tab.id! }, func: mediaState });
  const state = frame?.result;
  // The frame must be the page the tab shows: a different address means it moved while being read.
  if (!frame?.documentId || !state || state.href !== tab.url) return undefined;
  const gone: MediaTarget[] = [];
  if (knownDocumentId !== undefined && (knownDocumentId !== frame.documentId || !state.found)) {
    gone.push({ tabId: tab.id!, documentId: knownDocumentId });
  }
  if (!state.found) return { gone };
  const capped = (value: string) => value.slice(0, MEDIA_TEXT);
  const named = state.title.length > 0;
  return {
    gone,
    item: {
      tabId: tab.id!, documentId: frame.documentId, url: tab.url!, audible: tab.audible === true,
      title: capped(named ? state.title : tab.title ?? ""),
      artist: named ? capped(state.artist) : "",
      album: named ? capped(state.album) : "",
      artworkURL: pickArtwork(state.artwork, tab.url!),
      playbackState: state.playbackState, currentTime: state.currentTime, duration: state.duration,
      playbackRate: state.playbackRate, paused: state.paused, seekable: state.seekable, fingerprint: state.fingerprint,
    },
  };
}

/** The largest https cover the page named. Never `data:`, `blob:` or `http:`, and never a long link. */
function pickArtwork(images: { src: string; sizes: string }[], base: string): string | undefined {
  let best: { href: string; size: number } | undefined;
  for (const image of images) {
    let url: URL;
    try { url = new URL(image.src, base); }
    catch { continue; }
    if (url.protocol !== "https:" || url.href.length > MEDIA_URL) continue;
    const [width, height] = (image.sizes.split(" ")[0] ?? "").split("x").map(Number);
    const size = Number.isFinite(width) && Number.isFinite(height) ? width * height : 0;
    if (!best || size > best.size) best = { href: url.href, size };
  }
  return best?.href;
}

// MARK: helpers

function assertNotIncognito(tab: chrome.tabs.Tab): void {
  if (tab.incognito) {
    throw new BridgeFailure("stale_target", "Zeus doesn't read or act in private windows. Nothing was changed.");
  }
}

function validateOpenURL(raw: string): string {
  const trimmed = raw.trim();
  if (!trimmed || trimmed.length > 2_048 || /[\u0000-\u001f\u007f]/.test(trimmed)) {
    throw new BridgeFailure("bad_url", "Only http and https links can be opened");
  }
  let parsed: URL;
  try { parsed = new URL(trimmed); }
  catch { throw new BridgeFailure("bad_url", "Only valid http and https links can be opened"); }
  if (parsed.protocol !== "http:" && parsed.protocol !== "https:") {
    throw new BridgeFailure("bad_url", "Only http and https links can be opened");
  }
  if (!parsed.hostname || parsed.username || parsed.password) {
    throw new BridgeFailure("bad_url", "Links with embedded credentials or missing hosts cannot be opened");
  }
  return parsed.href;
}

async function captureTarget(tab: chrome.tabs.Tab, requiresActive = true): Promise<ActionTarget> {
  assertNotIncognito(tab);
  if (tab.id === undefined || !tab.url) throw new BridgeFailure("stale_target", "The selected tab is no longer available.");
  if (!scriptable(tab.url)) return { tabId: tab.id, url: tab.url, requiresActive };
  const [frame] = await chrome.scripting.executeScript({
    target: { tabId: tab.id }, func: () => location.href,
  });
  if (!frame?.documentId || frame.result !== tab.url) {
    throw new BridgeFailure("stale_target", "The page changed while Zeus was looking at it. Try again.");
  }
  return { tabId: tab.id, url: tab.url, documentId: frame.documentId, requiresActive };
}

/** Validate after approval, without resolving a different active tab as the new target. */
async function validatedTarget(params: Record<string, unknown>, requiresDocument = false): Promise<ActionTarget> {
  const raw = params.pageTarget as Partial<ActionTarget> | undefined;
  if (!raw || !Number.isInteger(raw.tabId) || typeof raw.url !== "string" || !raw.url ||
      typeof raw.requiresActive !== "boolean" || (requiresDocument && (typeof raw.documentId !== "string" || !raw.documentId))) {
    throw new BridgeFailure("stale_target", "Read page.target before approving this action. Nothing was changed.");
  }
  const target = raw as ActionTarget;
  let tab: chrome.tabs.Tab;
  try { tab = await chrome.tabs.get(target.tabId); }
  catch { throw new BridgeFailure("stale_target", "The approved tab was closed. Nothing was changed."); }
  assertNotIncognito(tab);
  if (tab.url !== target.url || (target.requiresActive && (await activeTab()).id !== target.tabId)) {
    throw new BridgeFailure("stale_target", "The active tab or approved page changed. Nothing was changed.");
  }
  if (requiresDocument) ensureScriptable(tab);
  if (target.documentId) {
    // Same URL with a new document (reload, back/forward) must not inherit the approval.
    const current = await captureTarget(tab, target.requiresActive);
    if (current.documentId !== target.documentId) {
      throw new BridgeFailure("stale_target", "The approved page reloaded. Nothing was changed.");
    }
  }
  return target;
}

async function runTarget<A extends unknown[], R>(target: ActionTarget, func: (...args: A) => R | Promise<R>, args: A): Promise<Awaited<R>> {
  if (!target.documentId) throw new BridgeFailure("stale_target", "The approved document is unavailable. Nothing was changed.");
  // Chrome resolves documentIds at injection time, so a navigation between validation and injection
  // cannot redirect the write to a replacement document. The function also checks same-document URLs.
  const frames = await chrome.scripting.executeScript({
    target: { tabId: target.tabId, documentIds: [target.documentId] }, func, args,
  });
  const frame = frames[0];
  if (!frame || frame.documentId !== target.documentId) {
    throw new BridgeFailure("stale_target", "The approved document is no longer available. Nothing was changed.");
  }
  return checkedResult(frame.result as Awaited<R>);
}

async function activeTab(): Promise<chrome.tabs.Tab> {
  const [tab] = await chrome.tabs.query({ active: true, lastFocusedWindow: true });
  if (!tab?.id) throw new BridgeFailure("no_tab", "No active Chrome tab");
  assertNotIncognito(tab);
  return tab;
}

function scriptable(url?: string): boolean {
  return !!url && /^https?:\/\//i.test(url) && !/^https:\/\/chromewebstore\.google\.com/i.test(url);
}

function ensureScriptable(tab: chrome.tabs.Tab): void {
  if (!scriptable(tab.url)) throw new BridgeFailure("not_scriptable", "Chrome doesn't let extensions act on this page");
}

async function focus(tab: chrome.tabs.Tab): Promise<void> {
  if (tab.windowId !== undefined) await chrome.windows.update(tab.windowId, { focused: true });
}

/** Resolves when the tab finishes loading, is removed, or after 15 s. */
function loaded(tabId: number): Promise<void> {
  return new Promise((resolve) => {
    let settled = false;
    const done = () => {
      if (settled) return;
      settled = true;
      chrome.tabs.onUpdated?.removeListener(updateListener);
      chrome.tabs.onRemoved?.removeListener(removeListener);
      clearTimeout(timer);
      resolve();
    };
    const updateListener = (id: number, info: chrome.tabs.TabChangeInfo) => {
      if (id === tabId && info.status === "complete") done();
    };
    const removeListener = (id: number) => {
      if (id === tabId) done();
    };
    const timer = setTimeout(done, 15_000);
    chrome.tabs.onUpdated?.addListener(updateListener);
    chrome.tabs.onRemoved?.addListener(removeListener);
    void chrome.tabs.get(tabId).then((tab) => {
      if (tab.status === "complete") done();
    }).catch(done);
  });
}

async function run<A extends unknown[], R>(tabId: number, func: (...args: A) => R | Promise<R>, args: A): Promise<Awaited<R>> {
  const [frame] = await chrome.scripting.executeScript({ target: { tabId }, func, args });
  return checkedResult(frame?.result as Awaited<R>);
}

function checkedResult<R>(value: R): R {
  const result = value as (R & { error?: { code: string; message: string } }) | undefined;
  if (result && typeof result === "object" && "error" in result && result.error) {
    throw new BridgeFailure(result.error.code, result.error.message);
  }
  return result as R;
}

/** A non-incognito tab by id, or by title (exact, then contains), then by URL containing the text. */
async function findTab(params: Record<string, unknown>): Promise<chrome.tabs.Tab> {
  const tabs = (await chrome.tabs.query({})).filter((tab) => tab.id !== undefined && !tab.incognito);
  let found: chrome.tabs.Tab | undefined;
  if (typeof params.tabId === "number") {
    found = tabs.find((tab) => tab.id === params.tabId);
  } else {
    const wanted = requireString(params.title, "tabId or title").trim().toLowerCase();
    const title = (tab: chrome.tabs.Tab) => (tab.title ?? "").toLowerCase();
    found = tabs.find((tab) => title(tab) === wanted) ??
      tabs.find((tab) => title(tab).includes(wanted)) ??
      tabs.find((tab) => (tab.url ?? "").toLowerCase().includes(wanted));
  }
  if (!found) throw new BridgeFailure("not_found", "I couldn't find that tab");
  return found;
}

function requireIndex(value: unknown): number {
  if (typeof value !== "number" || !Number.isInteger(value) || value < 1) throw new BridgeFailure("bad_request", "Missing element index");
  return value;
}

function stateOf(params: Record<string, unknown>): string {
  return typeof params.state === "string" ? params.state : "";
}

function clamp(value: unknown, min: number, max: number, fallback: number): number {
  return typeof value === "number" && Number.isFinite(value) ? Math.min(max, Math.max(min, value)) : fallback;
}

function requireString(value: unknown, name: string): string {
  if (typeof value !== "string" || !value.trim()) throw new BridgeFailure("bad_request", `Missing ${name}`);
  return value;
}

/** The popup asks for status, or to reconnect now instead of waiting for the retry. */
chrome.runtime.onMessage.addListener((message: { type?: string }, _sender, sendResponse) => {
  if (message.type !== "status" && message.type !== "reconnect") return;
  const reply = () => sendResponse(
    hostInfo
      ? { connected: true, detail: `Bridge ${hostInfo.version ?? ""} is running.` }
      : { connected: false, detail: lastError ? `Chrome says: ${lastError}` : undefined }
  );
  if (message.type === "reconnect" && (!port || !hostInfo)) {
    if (port && !hostInfo) {
      try { port.disconnect(); } catch { /* ignore */ }
      port = null;
    }
    connect();
    setTimeout(reply, 800);
    return true;
  }
  reply();
  return undefined;
});

chrome.runtime.onStartup.addListener(connect);
chrome.runtime.onInstalled.addListener(connect);
connect();
