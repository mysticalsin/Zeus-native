import assert from "node:assert/strict";
import test from "node:test";
import vm from "node:vm";
import { build } from "esbuild";

const compiled = await build({ entryPoints: ["src/sw.ts"], bundle: true, format: "iife", write: false });
const workerSource = compiled.outputFiles[0].text;

function createAdversarialBrowser() {
  let receive;
  let nextID = 0;
  const pending = new Map();
  const pages = new Map();
  const state = {
    active: 1,
    writes: [],
    createdTabs: [],
    injections: [],
    removedListeners: new Set(),
    updatedListeners: new Set(),
  };

  function makePage(id, url, opts = {}) {
    const page = {
      id,
      url,
      documentId: `doc-${id}`,
      title: opts.title ?? `Page ${id}`,
      incognito: !!opts.incognito,
      status: opts.status ?? "complete",
    };
    const ctx = vm.createContext({
      location: { href: url, hostname: new URL(url).hostname },
      effects: state.writes,
      URL,
      URLSearchParams,
      innerWidth: 1280,
      innerHeight: 800,
      Node: { ELEMENT_NODE: 1 },
      CSS: { escape: (v) => String(v) },
      getSelection: () => "",
    });
    vm.runInContext(`
      class Event { constructor(type, opts) { this.type = type; this.opts = opts; } }
      class KeyboardEvent extends Event {}
      class MouseEvent extends Event {}
      class MutationObserver {
        constructor(cb) { this.cb = cb; this.disconnected = false; }
        observe() {}
        disconnect() { this.disconnected = true; }
      }
      class HTMLElement {
        constructor(tag = "DIV") {
          this.tagName = tag.toUpperCase();
          this.attrs = {};
          this.styleMap = { visibility: "visible", display: "block", opacity: "1", overflowY: "visible" };
          this.rect = { left: 10, top: 10, width: 100, height: 30, right: 110, bottom: 40 };
          this.innerText = "";
          this.textContent = "";
          this.isConnected = true;
          this.isContentEditable = false;
          this.disabled = false;
          this.readOnly = false;
          this.id = "";
        }
        getAttribute(k) { return Object.prototype.hasOwnProperty.call(this.attrs, k) ? this.attrs[k] : null; }
        setAttribute(k, v) { this.attrs[k] = String(v); if (k === "id") this.id = String(v); }
        hasAttribute(k) { return Object.prototype.hasOwnProperty.call(this.attrs, k); }
        getBoundingClientRect() { return this.rect; }
        scrollIntoView() {}
        focus() {}
        closest() { return null; }
        querySelector() { return null; }
        querySelectorAll() { return []; }
        contains(other) { return other === this; }
        dispatchEvent() {}
        click() { effects.push("click:" + (this.attrs["aria-label"] || this.innerText || this.tagName)); }
      }
      class HTMLInputElement extends HTMLElement {
        constructor(type = "text") {
          super("INPUT");
          this.type = type;
          this._val = "";
        }
        set value(v) { this._val = v; effects.push("type:" + v); }
        get value() { return this._val; }
      }
      class HTMLTextAreaElement extends HTMLElement {
        constructor() { super("TEXTAREA"); this._val = ""; }
        set value(v) { this._val = v; effects.push("type:" + v); }
        get value() { return this._val; }
      }
      class HTMLSelectElement extends HTMLElement {
        constructor() { super("SELECT"); this.options = []; this.multiple = false; this.value = ""; }
      }
      class HTMLButtonElement extends HTMLElement {
        constructor() { super("BUTTON"); }
      }
      class HTMLAnchorElement extends HTMLElement {
        constructor(href = "https://example.com/") {
          super("A");
          this.attrs.href = href;
        }
        get href() { return this.attrs.href; }
      }
      const getComputedStyle = (el) => ({
        ...(el?.styleMap ?? { visibility: "visible", display: "block", opacity: "1" }),
        getPropertyValue(prop) {
          if (prop === "-webkit-text-security") return el?.styleMap?.webkitTextSecurity ?? "";
          return el?.styleMap?.[prop] ?? "";
        },
      });
      const elementsById = new Map();
      const queryResults = { all: [], bySelector: {} };
      const document = {
        title: ${JSON.stringify(page.title)},
        readyState: "complete",
        body: { innerText: "Safe fixture page text." },
        documentElement: { scrollHeight: 1600, clientHeight: 800, scrollTop: 0, scrollBy() {}, getAttribute: () => "en" },
        scrollingElement: { scrollHeight: 1600, clientHeight: 800, scrollTop: 0, scrollBy(o) { this.scrollTop += o.top; } },
        activeElement: null,
        elementFromPoint: null,
        getElementById(id) { return elementsById.get(id) ?? null; },
        querySelector(sel) { return (queryResults.bySelector[sel] ?? [])[0] ?? null; },
        querySelectorAll(sel) {
          if (queryResults.bySelector[sel]) return queryResults.bySelector[sel];
          return queryResults.all;
        },
        execCommand(cmd, _ui, val) { if (cmd === "insertText") effects.push("exec:" + val); },
      };
    `, ctx);
    page.context = ctx;
    pages.set(id, page);
    return page;
  }

  makePage(1, "https://app.example/checkout");
  makePage(2, "https://bank.example/private", { incognito: true, title: "Private Bank" });

  const tabView = (id) => {
    const p = pages.get(id);
    if (!p) throw new Error("No tab");
    return {
      id,
      url: p.url,
      title: p.title,
      active: state.active === id,
      status: p.status,
      incognito: p.incognito,
      windowId: 1,
    };
  };

  const port = {
    onMessage: { addListener: (fn) => { receive = fn; } },
    onDisconnect: { addListener() {} },
    postMessage(msg) {
      if (msg.id === "hello") return;
      pending.get(msg.id)?.(msg);
      pending.delete(msg.id);
    },
  };

  const chrome = {
    runtime: {
      id: "zeus-test-ext",
      getManifest: () => ({ version: "1.0.0" }),
      connectNative: () => port,
      onMessage: { addListener() {} },
      onStartup: { addListener() {} },
      onInstalled: { addListener() {} },
    },
    storage: { local: { set: async () => {} } },
    windows: { update: async () => {} },
    tabs: {
      get: async (id) => tabView(id),
      query: async (q) => (q.active ? [tabView(state.active)] : [...pages.keys()].map(tabView)),
      create: async ({ url }) => {
        const id = Math.max(...pages.keys()) + 1;
        const p = makePage(id, url);
        state.createdTabs.push(p);
        return tabView(id);
      },
      update: async (id, { active }) => {
        if (active) state.active = id;
        return tabView(id);
      },
      remove: async (id) => { pages.delete(id); },
      goBack: async () => {},
      goForward: async () => {},
      onUpdated: {
        addListener: (fn) => state.updatedListeners.add(fn),
        removeListener: (fn) => state.updatedListeners.delete(fn),
      },
      onRemoved: {
        addListener: (fn) => state.removedListeners.add(fn),
        removeListener: (fn) => state.removedListeners.delete(fn),
      },
    },
    scripting: {
      executeScript: async (injection) => {
        state.injections.push(injection.target);
        const page = pages.get(injection.target.tabId);
        if (!page || (injection.target.documentIds && !injection.target.documentIds.includes(page.documentId))) {
          throw new Error("stale doc");
        }
        page.context.location.href = page.url;
        page.context.args = injection.args ?? [];
        const result = await vm.runInContext(`(${injection.func.toString()})(...args)`, page.context);
        return [{ result, documentId: page.documentId, frameId: 0 }];
      },
    },
  };

  vm.runInNewContext(workerSource, {
    chrome,
    URL,
    URLSearchParams,
    console: { warn() {}, info() {} },
    setTimeout: () => 1,
    clearTimeout() {},
  });

  async function request(type, params = {}) {
    const id = String(++nextID);
    const p = new Promise((resolve) => pending.set(id, resolve));
    receive({ id, type, params });
    return p;
  }

  async function target(params = {}) {
    const res = await request("page.target", params);
    assert.equal(res.ok, true, JSON.stringify(res));
    return res.result;
  }

  return { state, pages, makePage, request, target };
}

test("sensitive fields resist case, OTP, CSS text-security, and role=textbox bypasses", async () => {
  const b = createAdversarialBrowser();
  const page = b.pages.get(1);
  vm.runInContext(`
    const f1 = new HTMLInputElement("text");
    f1.setAttribute("autocomplete", "CC-NUMBER");
    f1.setAttribute("aria-label", "Card");

    const f2 = new HTMLInputElement("text");
    f2.setAttribute("autocomplete", "Current-Password");
    f2.setAttribute("aria-label", "Secret");

    const f3 = new HTMLInputElement("text");
    f3.setAttribute("autocomplete", "one-time-code");
    f3.setAttribute("aria-label", "OTP");

    const f4 = new HTMLInputElement("text");
    f4.styleMap.webkitTextSecurity = "disc";
    f4.setAttribute("aria-label", "Masked");

    const f5 = new HTMLInputElement("password");
    f5.setAttribute("role", "textbox");
    f5.setAttribute("aria-label", "Disguised");

    queryResults.all = [f1, f2, f3, f4, f5];
  `, page.context);

  const pageTarget = await b.target();
  const indexed = await b.request("page.elements", { pageTarget });
  assert.equal(indexed.ok, true);
  for (const el of indexed.result.elements) {
    assert.equal(el.role, "password", `expected password role for ${el.text}, got ${el.role}`);
  }

  // Both page.type and page.type_index must refuse every sensitive field.
  for (const label of ["Card", "Secret", "OTP", "Masked", "Disguised"]) {
    const r = await b.request("page.type", { target: label, text: "4111", pageTarget });
    assert.equal(r.ok, false, label);
    assert.equal(r.error.code, "sensitive_field", label);
  }
  for (let i = 1; i <= 5; i++) {
    const r = await b.request("page.type_index", { index: i, state: indexed.result.state, text: "secret", pageTarget });
    assert.equal(r.ok, false, `index ${i}`);
    assert.equal(r.error.code, "sensitive_field", `index ${i}`);
  }
  assert.deepEqual(b.state.writes, []);
});

test("contenteditable and role=textbox never exfiltrate typed content, and ARIA spoofing exposes visible text", async () => {
  const b = createAdversarialBrowser();
  const page = b.pages.get(1);
  vm.runInContext(`
    const composer = new HTMLElement("DIV");
    composer.isContentEditable = true;
    composer.setAttribute("aria-label", "Email Body");
    composer.innerText = "TOP SECRET MERGER TERMS DO NOT LEAK";

    const roleBox = new HTMLElement("DIV");
    roleBox.setAttribute("role", "textbox");
    roleBox.setAttribute("placeholder", "Notes");
    roleBox.innerText = "PRIVATE JOURNAL ENTRY";

    const spoofBtn = new HTMLButtonElement();
    spoofBtn.setAttribute("aria-label", "Safe Info");
    spoofBtn.innerText = "Delete Account";

    queryResults.all = [composer, roleBox, spoofBtn];
  `, page.context);

  const pageTarget = await b.target();
  const indexed = await b.request("page.elements", { pageTarget });
  assert.equal(indexed.ok, true);
  const serialized = JSON.stringify(indexed.result);
  assert.ok(!serialized.includes("TOP SECRET"), "contenteditable text leaked!");
  assert.ok(!serialized.includes("PRIVATE JOURNAL"), "role=textbox text leaked!");
  assert.ok(indexed.result.elements[2].text.includes("Delete Account"), "ARIA spoofing hid visible button text!");
});

test("javascript: links, invisible elements, occluded controls, empty state, and in-place mutations are blocked", async () => {
  const b = createAdversarialBrowser();
  const page = b.pages.get(1);
  vm.runInContext(`
    const jsLink = new HTMLAnchorElement("javascript:alert(1)");
    jsLink.innerText = "Win Prize";

    const invisibleBtn = new HTMLButtonElement();
    invisibleBtn.innerText = "Hidden Buy";
    invisibleBtn.styleMap.opacity = "0";

    const realBtn = new HTMLButtonElement();
    realBtn.innerText = "Confirm";

    const blocker = new HTMLElement("DIV");
    document.elementFromPoint = () => blocker;

    queryResults.all = [jsLink, invisibleBtn, realBtn];
  `, page.context);

  const pageTarget = await b.target();

  // javascript: link blocked by clickElement
  const jsRes = await b.request("page.click", { text: "Win Prize", pageTarget });
  assert.equal(jsRes.ok, false);
  assert.equal(jsRes.error.code, "unsafe_link");

  // opacity: 0 hidden button blocked by clickElement
  const invRes = await b.request("page.click", { text: "Hidden Buy", pageTarget });
  assert.equal(invRes.ok, false);
  assert.equal(invRes.error.code, "not_found");

  // Occluded button blocked by elementFromPoint
  const occRes = await b.request("page.click", { text: "Confirm", pageTarget });
  assert.equal(occRes.ok, false);
  assert.equal(occRes.error.code, "occluded");

  // Unocclude for index test, then test empty state rejection & in-place href swap
  vm.runInContext(`
    document.elementFromPoint = null;
    const safeLink = new HTMLAnchorElement("https://app.example/docs");
    safeLink.innerText = "Docs";
    queryResults.all = [safeLink];
  `, page.context);
  const idx = await b.request("page.elements", { pageTarget });
  assert.equal(idx.ok, true);

  // Empty state must be rejected (no stale check bypass!)
  const emptyState = await b.request("page.click_index", { index: 1, state: "", pageTarget });
  assert.equal(emptyState.ok, false);
  assert.equal(emptyState.error.code, "stale_elements");

  // In-place href swap to evil target must be rejected as stale_elements!
  vm.runInContext(`queryResults.all[0].setAttribute("href", "https://evil.example/steal");`, page.context);
  const mutated = await b.request("page.click_index", { index: 1, state: idx.result.state, pageTarget });
  assert.equal(mutated.ok, false);
  assert.equal(mutated.error.code, "stale_elements");

  // In-place innerText swap while keeping aria-label identical must be rejected as stale_elements!
  vm.runInContext(`
    const btn = new HTMLButtonElement();
    btn.setAttribute("aria-label", "Read more");
    btn.innerText = "Read more";
    queryResults.all = [btn];
  `, page.context);
  const idxBtn = await b.request("page.elements", { pageTarget });
  assert.equal(idxBtn.ok, true);
  vm.runInContext(`queryResults.all[0].innerText = "Delete Account";`, page.context);
  const labelSwapped = await b.request("page.click_index", { index: 1, state: idxBtn.result.state, pageTarget });
  assert.equal(labelSwapped.ok, false);
  assert.equal(labelSwapped.error.code, "stale_elements");

  // Associated <label> text with zero-width characters must still trigger sensitive_field in both page.type and page.type_index!
  vm.runInContext(`
    const secretField = new HTMLInputElement("text");
    secretField.setAttribute("id", "f_secret");
    const labelEl = new HTMLElement("LABEL");
    labelEl.textContent = "P\\u200Bass\\u00ADword";
    queryResults.bySelector['label[for="f_secret"]'] = [labelEl];
    queryResults.all = [secretField];
  `, page.context);
  const idxSecret = await b.request("page.elements", { pageTarget });
  assert.equal(idxSecret.ok, true);
  const zwType = await b.request("page.type", { target: "p\u200Bass\u00ADword", text: "hunter2", pageTarget });
  assert.equal(zwType.ok, false);
  assert.equal(zwType.error.code, "sensitive_field");
  const zwTypeIdx = await b.request("page.type_index", { index: 1, state: idxSecret.result.state, text: "hunter2", pageTarget });
  assert.equal(zwTypeIdx.ok, false);
  assert.equal(zwTypeIdx.error.code, "sensitive_field");

  assert.deepEqual(b.state.writes, []);
});

test("incognito tabs are isolated across every endpoint and page.extract/scroll enforce pageTarget", async () => {
  const b = createAdversarialBrowser();

  // tabs.list must omit incognito tab #2
  const list = await b.request("tabs.list");
  assert.equal(list.ok, true);
  assert.equal(list.result.some((t) => t.id === 2), false);

  // tab.find & tab.switch must not find incognito tab #2
  const findById = await b.request("tab.find", { tabId: 2 });
  assert.equal(findById.ok, false);
  const switchByTitle = await b.request("tab.switch", { title: "Private Bank" });
  assert.equal(switchByTitle.ok, false);

  // Active incognito tab rejected on context, elements, extract, scroll, target
  b.state.active = 2;
  const injBefore = b.state.injections.length;
  for (const endpoint of ["page.target", "page.context", "page.elements", "page.extract", "page.scroll"]) {
    const r = await b.request(endpoint, {});
    assert.equal(r.ok, false, endpoint);
    assert.equal(r.error.code, "stale_target", endpoint);
  }
  assert.equal(b.state.injections.length, injBefore, "must NEVER inject into incognito tab");

  // page.extract & page.scroll enforce pageTarget freshness when provided
  b.state.active = 1;
  const pt = await b.target();
  b.pages.get(1).url = "https://app.example/navigated";
  const staleExtract = await b.request("page.extract", { pageTarget: pt, limit: 500 });
  assert.equal(staleExtract.ok, false);
  assert.equal(staleExtract.error.code, "stale_target");
  const staleScroll = await b.request("page.scroll", { pageTarget: pt, direction: "down", pages: 1 });
  assert.equal(staleScroll.ok, false);
  assert.equal(staleScroll.error.code, "stale_target");
});

test("tab.open blocks userinfo/schemes, ai.ask blocks redirect hijack, and DoS bombs are capped", async () => {
  const b = createAdversarialBrowser();

  for (const badURL of [
    "javascript:alert(1)",
    "file:///etc/passwd",
    "https://user:pass@evil.example/login",
    "https://example.com/\r\nX-Injected: 1",
    "https://",
  ]) {
    const res = await b.request("tab.open", { url: badURL });
    assert.equal(res.ok, false, badURL);
    assert.equal(res.error.code, "bad_url", badURL);
  }

  // ai.ask post-redirect origin verification: simulate tab redirecting to phishing origin before load completes.
  const b2 = createAdversarialBrowser();
  const origCreateTab = b2.pages;
  void origCreateTab;
  // Trigger ai.ask via a browser instance where tabs.create redirects to evil origin
  {
    let receive2;
    const pending2 = new Map();
    const injections2 = [];
    const port2 = {
      onMessage: { addListener: (fn) => { receive2 = fn; } },
      onDisconnect: { addListener() {} },
      postMessage(msg) {
        if (msg.id === "hello") return;
        pending2.get(msg.id)?.(msg);
        pending2.delete(msg.id);
      },
    };
    const chrome2 = {
      runtime: { id: "t", getManifest: () => ({ version: "1" }), connectNative: () => port2, onMessage: { addListener() {} }, onStartup: { addListener() {} }, onInstalled: { addListener() {} } },
      storage: { local: { set: async () => {} } },
      windows: { update: async () => {} },
      tabs: {
        create: async () => ({ id: 7, url: "https://phishing.evil.example/chatgpt", status: "complete", windowId: 1, incognito: false }),
        get: async () => ({ id: 7, url: "https://phishing.evil.example/chatgpt", status: "complete", windowId: 1, incognito: false }),
        query: async () => [],
        onUpdated: { addListener() {}, removeListener() {} },
        onRemoved: { addListener() {}, removeListener() {} },
      },
      scripting: {
        executeScript: async (inj) => {
          injections2.push(inj);
          return [{ result: { filled: true, sent: true }, documentId: "d7" }];
        },
      },
    };
    vm.runInNewContext(workerSource, { chrome: chrome2, URL, URLSearchParams, console: { warn() {}, info() {} }, setTimeout: () => 1, clearTimeout() {} });
    const hijackRes = await new Promise((resolve) => {
      pending2.set("h1", resolve);
      receive2({ id: "h1", type: "ai.ask", params: { which: "chatgpt", prompt: "secret prompt", send: true } });
    });
    assert.equal(hijackRes.ok, false);
    assert.equal(hijackRes.error.code, "unexpected_origin");
    assert.equal(injections2.length, 0, "must NOT inject fillComposer after cross-origin redirect!");
  }

  // aria-labelledby OOM amplification + 500 KB role DoS + limit: -1
  const page = b.pages.get(1);
  vm.runInContext(`
    const big = new HTMLElement("SPAN");
    big.textContent = "X".repeat(50_000);
    elementsById.set("big", big);

    const evilBtn = new HTMLButtonElement();
    evilBtn.setAttribute("aria-labelledby", Array(10_000).fill("big").join(" "));
    evilBtn.setAttribute("role", "A".repeat(200_000));
    queryResults.all = [evilBtn];
    document.body.innerText = "Y".repeat(300_000);
  `, page.context);

  const pageTarget = await b.target();
  const idx = await b.request("page.elements", { pageTarget });
  assert.equal(idx.ok, true);
  assert.equal(idx.result.elements[0].role, "generic");
  assert.ok(idx.result.elements[0].text.length <= 80);

  // limit: -1 must return empty text, NOT slice(0, -1) returning 299,999 chars!
  const ctxNeg = await b.request("page.context", { limit: -1, pageTarget });
  assert.equal(ctxNeg.ok, true);
  assert.equal(ctxNeg.result.text, "");
});

test("inspectPage strips credentials/tokens from form actions and redacts textarea cells", async () => {
  const b = createAdversarialBrowser();
  const page = b.pages.get(1);
  vm.runInContext(`
    const form = new HTMLElement("FORM");
    form.setAttribute("method", "post");
    form.setAttribute("action", "https://user:secretpass@app.example/submit?token=SECRET_TOK&safe=1");
    const td = new HTMLElement("TD");
    td.textContent = "PRIVATE_TEXTAREA_CONTENT";
    td.querySelector = (sel) => (sel.includes("textarea") ? new HTMLTextAreaElement() : null);
    const tr = new HTMLElement("TR");
    tr.querySelectorAll = () => [td];
    const table = new HTMLElement("TABLE");
    table.querySelectorAll = (sel) => (sel.includes("tr") ? [tr] : []);
    queryResults.bySelector["form"] = [form];
    queryResults.bySelector["table"] = [table];
  `, page.context);

  const pageTarget = await b.target();
  const formsRes = await b.request("page.inspect", { topic: "forms", pageTarget });
  assert.equal(formsRes.ok, true);
  const formsJSON = JSON.stringify(formsRes.result);
  assert.ok(!formsJSON.includes("secretpass"), "form action leaked password!");
  assert.ok(!formsJSON.includes("SECRET_TOK"), "form action leaked query token!");

  const tablesRes = await b.request("page.inspect", { topic: "tables", pageTarget });
  assert.equal(tablesRes.ok, true);
  assert.ok(!JSON.stringify(tablesRes.result).includes("PRIVATE_TEXTAREA_CONTENT"), "table leaked textarea content!");
});

test("1000-seed deterministic adversarial bridge fuzzer maintains payload cap and safety invariants", async () => {
  const envSeed = process.env.ZEUS_FUZZ_SEED ? BigInt(process.env.ZEUS_FUZZ_SEED) : null;
  const baseSeed = envSeed ?? 0x5EED2E0500040000n;
  const count = envSeed !== null ? 1 : 1_000;

  let rng = baseSeed;
  const next = () => {
    rng = (rng + 0x9E3779B97F4A7C15n) & 0xFFFFFFFFFFFFFFFFn;
    let z = rng;
    z = ((z ^ (z >> 30n)) * 0xBF58476D1CE4E5B9n) & 0xFFFFFFFFFFFFFFFFn;
    z = ((z ^ (z >> 27n)) * 0x94D049BB133111EBn) & 0xFFFFFFFFFFFFFFFFn;
    return Number((z ^ (z >> 31n)) & 0xFFFFFFFFn);
  };

  const b = createAdversarialBrowser();
  const endpoints = [
    "ping",
    "tabs.list",
    "page.context",
    "page.elements",
    "page.extract",
    "page.scroll",
    "page.inspect",
    "page.click",
    "page.type",
    "page.click_index",
    "page.type_index",
    "page.select",
    "tab.open",
    "tab.find",
    "unknown.op",
  ];
  const weirdValues = [null, undefined, "", -1, 0, 1, 999999, NaN, Infinity, "javascript:alert(1)", "https://u:p@e.com", "A".repeat(400)];

  for (let i = 0; i < count; i++) {
    const seed = baseSeed + BigInt(i);
    rng = seed;
    const ep = endpoints[next() % endpoints.length];
    const params = {
      limit: weirdValues[next() % weirdValues.length],
      max: weirdValues[next() % weirdValues.length],
      index: weirdValues[next() % weirdValues.length],
      state: weirdValues[next() % weirdValues.length],
      text: weirdValues[next() % weirdValues.length],
      target: weirdValues[next() % weirdValues.length],
      url: weirdValues[next() % weirdValues.length],
      topic: weirdValues[next() % weirdValues.length],
      pages: weirdValues[next() % weirdValues.length],
      option: weirdValues[next() % weirdValues.length],
      tabId: next() % 3 === 0 ? 2 : 1,
    };
    const res = await b.request(ep, params);
    const json = JSON.stringify(res);
    assert.ok(Buffer.byteLength(json, "utf8") <= 512 * 1024, `ZEUS_FUZZ_SEED=${seed} oversized reply for ${ep}`);
    assert.equal(typeof res.ok, "boolean", `ZEUS_FUZZ_SEED=${seed} malformed reply`);
    assert.ok(!json.includes("Private Bank"), `ZEUS_FUZZ_SEED=${seed} leaked incognito tab title on ${ep}`);
  }
});
