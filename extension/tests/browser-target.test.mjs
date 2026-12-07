import assert from "node:assert/strict";
import test from "node:test";
import vm from "node:vm";
import { build } from "esbuild";

// Exercise the production service worker and its injected functions. Chrome is replaced only at
// the extension boundary; no real tabs, accounts, capture permissions or external service is used.
const compiled = await build({ entryPoints: ["src/sw.ts"], bundle: true, format: "iife", write: false });
const workerSource = compiled.outputFiles[0].text;

function browser() {
  let receive;
  let nextID = 0;
  const pending = new Map();
  const pages = new Map();
  const state = { active: 1, writes: [], removed: [], navigations: [], injections: [], beforeInject: undefined };
  for (const id of [1, 2]) {
    const url = `https://site${id}.example/form`;
    const page = { id, url, documentId: `document-${id}`, title: `Site ${id}` };
    page.context = vm.createContext({ location: { href: url }, effects: state.writes, URL });
    vm.runInContext(`
      class HTMLElement {
        getBoundingClientRect() { return { width: 100, height: 30 }; }
        getAttribute(name) { return name === "aria-label" ? this.label : null; }
        scrollIntoView() {}
        focus() {}
        closest(selector) { return selector === "form" ? { requestSubmit() { effects.push("submit"); } } : null; }
        dispatchEvent() {}
      }
      class HTMLInputElement extends HTMLElement {
        constructor() { super(); this.label = "Search"; this.type = "text"; this.tagName = "INPUT"; this.isConnected = true; }
        set value(text) { effects.push("type:" + text); }
        get value() { return ""; }
      }
      class HTMLTextAreaElement extends HTMLElement {}
      class HTMLButtonElement extends HTMLElement {}
      const button = new HTMLButtonElement();
      button.label = "Save"; button.innerText = "Save"; button.isConnected = true;
      button.click = () => effects.push("click:Save");
      const field = new HTMLInputElement();
      const document = {
        title: "Fixture", body: { innerText: "Fixture text" }, activeElement: field,
        querySelectorAll(selector) { return selector.startsWith("input,") ? [field] : [button]; },
        querySelector() { return null; }
      };
      const CSS = { escape: value => value };
      const getSelection = () => "";
      const getComputedStyle = () => ({ visibility: "visible" });
      class Event { constructor(type) { this.type = type; } }
      globalThis.__zeusIndex = { state: "fixture-state", href: location.href, elements: [button, field], changes: 0 };
    `, page.context);
    pages.set(id, page);
  }
  const tab = id => {
    const page = pages.get(id);
    if (!page) throw new Error("No tab");
    return { id, url: page.url, title: page.title, active: state.active === id, status: "complete", incognito: !!page.incognito };
  };
  const port = {
    onMessage: { addListener: listener => { receive = listener; } },
    onDisconnect: { addListener() {} },
    postMessage(message) {
      if (message.id === "hello") return;
      pending.get(message.id)?.(message);
      pending.delete(message.id);
    },
  };
  const chrome = {
    runtime: { connectNative: () => port, onMessage: { addListener() {} }, onStartup: { addListener() {} }, onInstalled: { addListener() {} } },
    storage: { local: { set: async () => {} } },
    tabs: {
      get: async id => tab(id),
      query: async query => query.active ? [tab(state.active)] : [...pages.keys()].map(tab),
      remove: async id => { state.removed.push(id); pages.delete(id); },
      goBack: async id => { state.navigations.push(["back", id]); },
      goForward: async id => { state.navigations.push(["forward", id]); },
      onUpdated: { addListener() {}, removeListener() {} },
    },
    scripting: {
      executeScript: async injection => {
        state.beforeInject?.(injection);
        state.injections.push(injection.target);
        const page = pages.get(injection.target.tabId);
        if (!page || (injection.target.documentIds && !injection.target.documentIds.includes(page.documentId))) {
          throw new Error("The approved document no longer exists");
        }
        page.context.location.href = page.url;
        page.context.args = injection.args ?? [];
        const result = await vm.runInContext(`(${injection.func.toString()})(...args)`, page.context);
        return [{ result, documentId: page.documentId, frameId: 0 }];
      },
    },
  };
  vm.runInNewContext(workerSource, { chrome, console: { warn() {}, info() {} }, setTimeout: () => 1, clearTimeout() {} });
  async function request(type, params = {}) {
    const id = String(++nextID);
    const result = new Promise(resolve => pending.set(id, resolve));
    receive({ id, type, params });
    return result;
  }
  async function target(params = {}) {
    const response = await request("page.target", params);
    assert.equal(response.ok, true);
    return response.result;
  }
  return { state, pages, request, target };
}

test("a mutation without a captured target fails closed", async () => {
  const b = browser();
  for (const type of ["page.click", "page.type", "page.click_index", "page.type_index", "page.select", "tab.back", "tab.forward", "tab.close"]) {
    const response = await b.request(type, { text: "Save", index: 1 });
    assert.equal(response.error.code, "stale_target", type);
  }
  assert.deepEqual(b.state.writes, []);
  assert.deepEqual(b.state.removed, []);
});

test("the approved tab and document receive a normal click", async () => {
  const b = browser();
  const pageTarget = await b.target();
  const response = await b.request("page.click", { text: "Save", pageTarget });
  assert.equal(response.ok, true);
  assert.deepEqual(b.state.writes, ["click:Save"]);
  assert.deepEqual(Array.from(b.state.injections.at(-1).documentIds), ["document-1"]);
});

for (const change of ["switch-tab", "navigate", "reload-same-url"]) {
  test(`${change} while consent is open cannot redirect a write`, async () => {
    const b = browser();
    const pageTarget = await b.target();
    if (change === "switch-tab") b.state.active = 2;
    if (change === "navigate") b.pages.get(1).url = "https://unapproved.example/";
    if (change === "reload-same-url") b.pages.get(1).documentId = "replacement-document";
    const response = await b.request("page.type", { target: "Search", text: "private draft", submit: true, pageTarget });
    assert.equal(response.error.code, "stale_target");
    assert.deepEqual(b.state.writes, []);
  });
}

for (const change of ["new-document", "same-document-url"]) {
  test(`${change} between validation and injection is rejected`, async () => {
    const b = browser();
    const pageTarget = await b.target();
    b.state.beforeInject = injection => {
      if (!injection.target.documentIds) return;
      if (change === "new-document") b.pages.get(1).documentId = "replacement-document";
      else b.pages.get(1).url = "https://site1.example/different-form";
    };
    const response = await b.request("page.type", { target: "Search", text: "private draft", pageTarget });
    assert.equal(response.ok, false);
    assert.deepEqual(b.state.writes, []);
  });
}

test("typing retains field matching and submit behavior on the approved page", async () => {
  const b = browser();
  const pageTarget = await b.target();
  const response = await b.request("page.type", { target: "Search", text: "hello", submit: true, pageTarget });
  assert.equal(response.ok, true);
  assert.deepEqual(b.state.writes, ["type:hello", "submit"]);
});

test("indexed actions use both document binding and element-state freshness", async () => {
  const b = browser();
  const pageTarget = await b.target();
  const stale = await b.request("page.click_index", { index: 1, state: "old", pageTarget });
  assert.equal(stale.error.code, "stale_elements");
  assert.deepEqual(b.state.writes, []);
  const valid = await b.request("page.click_index", { index: 1, state: "fixture-state", pageTarget });
  assert.equal(valid.ok, true);
  assert.deepEqual(b.state.writes, ["click:Save"]);
});

test("context exposes its exact target and a later element read refuses a tab switch", async () => {
  const b = browser();
  const response = await b.request("page.context");
  assert.equal(response.ok, true);
  assert.equal(response.result.target.documentId, "document-1");
  b.state.active = 2;
  const indexed = await b.request("page.elements", { pageTarget: response.result.target });
  assert.equal(indexed.error.code, "stale_target");
});

test("closing a named inactive tab does not retarget the current tab", async () => {
  const b = browser();
  const pageTarget = await b.target({ tabId: 2 });
  assert.equal(pageTarget.requiresActive, false);
  const response = await b.request("tab.close", { pageTarget });
  assert.equal(response.ok, true);
  assert.deepEqual(b.state.removed, [2]);
});

test("closing a tab after its URL changes is rejected", async () => {
  const b = browser();
  const pageTarget = await b.target({ tabId: 2 });
  b.pages.get(2).url = "https://another.example/";
  const response = await b.request("tab.close", { pageTarget });
  assert.equal(response.error.code, "stale_target");
  assert.deepEqual(b.state.removed, []);
});

test("page.inspect returns read-only structure, forms, tables, links, and diagnostics without reading input values", async () => {
  const b = browser();
  const page = b.pages.get(1);
  // Equip the fixture document with rich read-only inspection elements and a password input that throws if .value is read!
  vm.runInContext(`
    const makeEl = (tag, attrs = {}, text = "", children = []) => ({
      tagName: tag.toUpperCase(),
      textContent: text,
      innerText: text,
      getAttribute(k) { return Object.prototype.hasOwnProperty.call(attrs, k) ? attrs[k] : null; },
      hasAttribute(k) { return Object.prototype.hasOwnProperty.call(attrs, k); },
      closest() { return null; },
      querySelector(sel) {
        if (sel === "caption") return children.find(c => c.tagName === "CAPTION") ?? null;
        return null;
      },
      querySelectorAll(sel) {
        if (sel.includes("input")) return children.filter(c => ["INPUT", "SELECT", "TEXTAREA", "BUTTON"].includes(c.tagName));
        if (sel.includes("th")) return children.filter(c => c.tagName === "TH");
        if (sel.includes("tr")) return children.filter(c => c.tagName === "TR");
        if (sel.includes("td")) return children.filter(c => c.tagName === "TD" || c.tagName === "TH");
        return children;
      },
    });
    const secretPasswordInput = makeEl("input", { type: "password", name: "pwd", autocomplete: "current-password", required: "" });
    Object.defineProperty(secretPasswordInput, "value", {
      get() { throw new Error("inspectPage must NEVER read input.value"); },
    });
    const emailInput = makeEl("input", { type: "email", name: "email", placeholder: "Email" });
    Object.defineProperty(emailInput, "value", {
      get() { throw new Error("inspectPage must NEVER read input.value"); },
    });
    const formEl = makeEl("form", { method: "post", action: "/login" }, "", [emailInput, secretPasswordInput]);
    const h1 = makeEl("h1", {}, "Checkout");
    const nav = makeEl("nav", { "aria-label": "Main" });
    const row1 = makeEl("tr", {}, "", [makeEl("td", {}, "Cable"), makeEl("td", {}, "4.99")]);
    const tableEl = makeEl("table", {}, "", [makeEl("caption", {}, "Prices"), makeEl("th", {}, "Item"), makeEl("th", {}, "Price"), row1]);
    const linkEl = makeEl("a", { href: "https://external.example/docs" }, "Docs");
    const brokenImg = Object.assign(makeEl("img", { src: "/x.png" }), { complete: true, naturalWidth: 0 });
    const canonicalEl = makeEl("link", { rel: "canonical", href: "https://site1.example/form" });
    const metaDescEl = makeEl("meta", { name: "description", content: "Fixture description" });
    globalThis.innerWidth = 1280;
    globalThis.innerHeight = 800;
    document.readyState = "complete";
    document.documentElement = { scrollHeight: 1600, getAttribute: (k) => (k === "lang" ? "en" : null) };
    document.querySelector = (sel) => {
      if (sel === "link[rel=canonical]") return canonicalEl;
      if (sel === "meta[name=description]") return metaDescEl;
      return null;
    };
    document.querySelectorAll = (sel) => {
      if (sel === "form") return [formEl];
      if (sel === "table") return [tableEl];
      if (sel === "a[href]") return [linkEl];
      if (sel === "img") return [brokenImg];
      if (sel === "iframe") return [];
      if (sel === "*") return [h1, nav, formEl, tableEl, linkEl, brokenImg];
      if (sel.startsWith("h1")) return [h1];
      if (sel.startsWith("header")) return [nav];
      if (sel.startsWith("button")) return [button];
      return [];
    };
  `, page.context);

  const pageTarget = await b.target();
  for (const [topic, expectedNeedle] of [
    ["structure", "Checkout"],
    ["forms", "[sensitive]"],
    ["tables", "Prices"],
    ["links", "external.example/docs"],
    ["diagnostics", "brokenImages=1"],
  ]) {
    const res = await b.request("page.inspect", { topic, pageTarget });
    assert.equal(res.ok, true, topic);
    assert.equal(res.result.topic, topic);
    assert.ok(res.result.summary.includes(expectedNeedle), `${topic} summary missing ${expectedNeedle}: ${res.result.summary}`);
  }
  assert.deepEqual(b.state.writes, []);
});

test("page.inspect refuses private (incognito) tabs and stale targets", async () => {
  const b = browser();
  const pageTarget = await b.target();
  b.pages.get(1).url = "https://other.example/navigated";
  const stale = await b.request("page.inspect", { topic: "structure", pageTarget });
  assert.equal(stale.ok, false);
  assert.equal(stale.error.code, "stale_target");

  const privateTarget = await b.target({ tabId: 2 });
  b.pages.get(2).incognito = true;
  const injectionsBefore = b.state.injections.length;
  const incognitoWithTarget = await b.request("page.inspect", { topic: "forms", pageTarget: privateTarget });
  assert.equal(incognitoWithTarget.ok, false);
  assert.equal(incognitoWithTarget.error.code, "stale_target");
  assert.equal(b.state.injections.length, injectionsBefore, "must not inject any script into an incognito tab");

  b.state.active = 2;
  const incognitoActive = await b.request("page.inspect", { topic: "structure" });
  assert.equal(incognitoActive.ok, false);
  assert.equal(incognitoActive.error.code, "stale_target");
  assert.equal(b.state.injections.length, injectionsBefore, "must not inject any script into an active incognito tab");
});

