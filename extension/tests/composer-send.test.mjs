import assert from "node:assert/strict";
import test from "node:test";
import vm from "node:vm";
import { build } from "esbuild";

// The injected composer filler against a fake page: no real tab, no real service.
const compiled = await build({ entryPoints: ["src/page.ts"], bundle: true, format: "iife", globalName: "zeusPage", write: false });

/** A page with a textarea and no send button. `clears` is whether the site takes the synthetic Enter. */
async function fill(clears) {
  const context = vm.createContext({ clears, setTimeout: (done) => done(), URL });
  vm.runInContext(`
    class HTMLElement {
      getBoundingClientRect() { return { width: 100, height: 30 }; }
      getAttribute() { return null; }
      focus() {}
    }
    class HTMLTextAreaElement extends HTMLElement {
      set value(text) { this.text = text; }
      get value() { return this.text ?? ""; }
      dispatchEvent(event) { if (event.type === "keydown" && clears) this.text = ""; }
    }
    class HTMLButtonElement extends HTMLElement {}
    class Event { constructor(type) { this.type = type; } }
    class KeyboardEvent extends Event {}
    const box = new HTMLTextAreaElement();
    const location = { href: "https://chat.example/", origin: "https://chat.example", hostname: "chat.example" };
    const document = {
      title: "Chat", body: { innerText: "" },
      querySelectorAll(selector) { return selector === "textarea" ? [box] : []; },
    };
    const getComputedStyle = () => ({ visibility: "visible" });
  `, context);
  vm.runInContext(compiled.outputFiles[0].text, context);
  return JSON.parse(await vm.runInContext(`zeusPage.fillComposer("hello", true, ["https://chat.example"]).then(JSON.stringify)`, context));
}

test("a synthetic Enter the site ignores is not reported as sent", async () => {
  assert.deepEqual(await fill(false), { filled: true, sent: false });
});

test("a synthetic Enter that empties the box is reported as sent", async () => {
  assert.deepEqual(await fill(true), { filled: true, sent: true });
});
