// Functions injected into pages with chrome.scripting.executeScript. Each one is serialized on
// its own, so it must be self-contained: no imports and no references to anything outside it.

type Failure = { error: { code: string; message: string } };

/** Title, URL, selection, visible text and the labels of things you can click. */
export function pageContext(limit: number, expectedURL?: string) {
  if (expectedURL && location.href !== expectedURL) {
    return { error: { code: "stale_target", message: "The approved page navigated. Nothing was changed." } };
  }
  const safeLimit = Math.max(0, Math.min(typeof limit === "number" && Number.isFinite(limit) ? Math.floor(limit) : 6_000, 20_000));
  const clean = (text: string) => text.replace(/\s+/g, " ").trim();
  const visible = (el: Element) => {
    const rect = el.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return false;
    const style = getComputedStyle(el);
    if (style.visibility === "hidden" || style.display === "none") return false;
    const opacity = style.opacity !== undefined && style.opacity !== "" ? parseFloat(style.opacity) : 1;
    return !(Number.isFinite(opacity) && opacity <= 0);
  };
  const seen = new Set<string>();
  const controls: string[] = [];
  let scanned = 0;
  for (const el of document.querySelectorAll("a[href], button, [role=button], input[type=submit], summary")) {
    if (++scanned > 5_000) break;
    if (!visible(el)) continue;
    const label = clean(el.getAttribute("aria-label") || (el as HTMLElement).innerText || el.getAttribute("title") || "");
    if (label.length > 0 && label.length < 60 && !seen.has(label)) {
      seen.add(label);
      controls.push(label);
      if (controls.length >= 40) break;
    }
  }
  return {
    url: String(location.href ?? "").slice(0, 4_096),
    title: String(document.title ?? "").slice(0, 500),
    selection: clean(String(getSelection() ?? "")).slice(0, 2_000) || undefined,
    text: clean(document.body?.innerText ?? "").slice(0, safeLimit),
    controls,
  };
}

/** Clicks the visible control whose label matches `text` (exact first, then contains). */
export function clickElement(text: string, expectedURL?: string): { clicked: string } | Failure {
  if (expectedURL && location.href !== expectedURL) {
    return { error: { code: "stale_target", message: "The approved page navigated. Nothing was changed." } };
  }
  const clean = (value: string) => value.replace(/\s+/g, " ").trim().toLowerCase();
  const wanted = clean(text);
  if (!wanted) return { error: { code: "not_found", message: "Nothing specified to click on this page" } };
  const isUnsafeHref = (el: Element): boolean => {
    if (el.tagName !== "A") return false;
    const raw = (el.getAttribute("href") ?? "").replace(/[\u0000-\u0020]+/g, "").toLowerCase();
    return raw.startsWith("javascript:") || raw.startsWith("vbscript:") || raw.startsWith("data:");
  };
  const isVisible = (el: Element): boolean => {
    if (el.closest?.("[aria-hidden=true], [inert]")) return false;
    const rect = el.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return false;
    const style = getComputedStyle(el);
    if (style.visibility === "hidden" || style.display === "none") return false;
    const opacity = style.opacity !== undefined && style.opacity !== "" ? parseFloat(style.opacity) : 1;
    return !(Number.isFinite(opacity) && opacity <= 0);
  };
  let exactMatch: { el: HTMLElement; label: string } | null = null;
  let partialMatch: { el: HTMLElement; label: string } | null = null;
  let sawUnsafe = false;
  let scanned = 0;
  for (const el of document.querySelectorAll<HTMLElement>("a[href], button, [role=button], [role=link], [role=tab], [role=menuitem], input[type=submit], input[type=button], summary, label")) {
    if (++scanned > 5_000) break;
    if ((el as HTMLButtonElement).disabled || el.getAttribute("aria-disabled") === "true") continue;
    if (!isVisible(el)) continue;
    const elLabel = clean(el.getAttribute("aria-label") || el.innerText || (el as HTMLInputElement).value || el.getAttribute("title") || "");
    if (elLabel === wanted) {
      if (isUnsafeHref(el)) {
        sawUnsafe = true;
        continue;
      }
      exactMatch = { el, label: elLabel.slice(0, 120) };
      break;
    }
    if (!partialMatch && elLabel.includes(wanted)) {
      if (isUnsafeHref(el)) {
        sawUnsafe = true;
        continue;
      }
      partialMatch = { el, label: elLabel.slice(0, 120) };
    }
  }
  const chosen = exactMatch ?? partialMatch;
  if (!chosen) {
    if (sawUnsafe) return { error: { code: "unsafe_link", message: "That link uses an unsupported scheme and was not clicked." } };
    return { error: { code: "not_found", message: `Nothing called "${text}" to click on this page` } };
  }
  chosen.el.scrollIntoView({ block: "center" });
  const rect = chosen.el.getBoundingClientRect();
  if (typeof document.elementFromPoint === "function" && typeof rect.left === "number" && typeof rect.top === "number") {
    const cx = rect.left + rect.width / 2;
    const cy = rect.top + rect.height / 2;
    if (Number.isFinite(cx) && Number.isFinite(cy)) {
      const hit = document.elementFromPoint(cx, cy);
      if (hit && hit !== chosen.el && !(typeof chosen.el.contains === "function" && chosen.el.contains(hit)) &&
          !(typeof hit.contains === "function" && hit.contains(chosen.el))) {
        return { error: { code: "occluded", message: `"${chosen.label}" is covered by another element on this page.` } };
      }
    }
  }
  chosen.el.click();
  return { clicked: chosen.label };
}

/** Types into the field matching `target` (label, placeholder, name), or the focused field. */
export function typeInto(target: string, text: string, submit: boolean, expectedURL?: string): { typed: string; submitted: boolean } | Failure {
  if (expectedURL && location.href !== expectedURL) {
    return { error: { code: "stale_target", message: "The approved page navigated. Nothing was changed." } };
  }
  const clean = (value: string) => value.replace(/\s+/g, " ").trim().toLowerCase();
  const editable = (el: Element | null): el is HTMLElement =>
    !!el && (el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement || (el as HTMLElement).isContentEditable);
  const describe = (el: HTMLElement) => {
    const labelled = el.id ? document.querySelector(`label[for="${CSS.escape(el.id)}"]`) : null;
    return clean([
      el.getAttribute("aria-label"), el.getAttribute("placeholder"), el.getAttribute("name"),
      labelled?.textContent, el.closest("label")?.textContent,
    ].filter(Boolean).join(" "));
  };
  const isSensitiveField = (el: HTMLElement): boolean => {
    if (el instanceof HTMLInputElement && (el.type ?? "").toLowerCase() === "password") return true;
    const autocomplete = el.getAttribute("autocomplete") ?? "";
    if (/cc-|password|one-time-code|new-password|current-password/i.test(autocomplete)) return true;
    const style = getComputedStyle(el) as CSSStyleDeclaration & { webkitTextSecurity?: string };
    const textSecurity = (typeof style.getPropertyValue === "function" ? style.getPropertyValue("-webkit-text-security") : "") ||
      style.webkitTextSecurity || "";
    if (textSecurity && textSecurity.trim().toLowerCase() !== "none") return true;
    const labelled = el.id ? document.querySelector(`label[for="${CSS.escape(el.id)}"]`) : null;
    const hints = [
      el.getAttribute("name"), el.getAttribute("id"), el.getAttribute("aria-label"), el.getAttribute("placeholder"),
      labelled?.textContent, el.closest("label")?.textContent,
    ].filter(Boolean).join(" ").replace(/[\u00AD\u200B-\u200F\u202A-\u202E\u2060-\u206F\uFEFF]/g, "");
    return /\b(password|passcode|passphrase|pin|cvv|cvc|card[-_\s]?number|security[-_\s]?code|verification[-_\s]?code|one[-_\s]?time[-_\s]?code|otp|totp|2fa|ssn|social[-_\s]?security)\b/i.test(hints);
  };
  const fields: HTMLElement[] = [];
  let scanned = 0;
  for (const el of document.querySelectorAll<HTMLElement>("input, textarea, [contenteditable=true], [role=textbox]")) {
    if (++scanned > 5_000) break;
    const rect = el.getBoundingClientRect();
    const style = getComputedStyle(el);
    const opacity = style.opacity !== undefined && style.opacity !== "" ? parseFloat(style.opacity) : 1;
    const input = el as HTMLInputElement;
    if (rect.width <= 0 || rect.height <= 0 || style.visibility === "hidden" || style.display === "none" ||
        (Number.isFinite(opacity) && opacity <= 0) || input.disabled || input.readOnly) continue;
    if (el instanceof HTMLInputElement && ["hidden", "checkbox", "radio", "submit", "button", "file"].includes(el.type.toLowerCase())) continue;
    fields.push(el);
  }
  const wanted = clean(target);
  const field = wanted
    ? fields.find((el) => describe(el).includes(wanted))
    : editable(document.activeElement) ? (document.activeElement as HTMLElement) : fields[0];
  if (!field) return { error: { code: "not_found", message: target ? `No field called "${target}"` : "No text field on this page" } };

  // Passwords, OTPs, and card details are always left to you.
  if (isSensitiveField(field)) {
    return { error: { code: "sensitive_field", message: "That's a password or payment field. Please type it yourself." } };
  }

  field.focus();
  if (field instanceof HTMLInputElement || field instanceof HTMLTextAreaElement) {
    const proto = field instanceof HTMLInputElement ? HTMLInputElement.prototype : HTMLTextAreaElement.prototype;
    Object.getOwnPropertyDescriptor(proto, "value")?.set?.call(field, text);
    field.dispatchEvent(new Event("input", { bubbles: true }));
    field.dispatchEvent(new Event("change", { bubbles: true }));
  } else {
    document.execCommand("selectAll");
    document.execCommand("insertText", false, text);
  }

  let submitted = false;
  if (submit) {
    const form = field.closest("form");
    if (form) {
      form.requestSubmit();
    } else {
      for (const type of ["keydown", "keypress", "keyup"]) {
        field.dispatchEvent(new KeyboardEvent(type, { key: "Enter", code: "Enter", keyCode: 13, bubbles: true }));
      }
    }
    submitted = true;
  }
  return { typed: (describe(field) || field.tagName.toLowerCase()).slice(0, 120), submitted };
}

/** Waits for an AI chat composer (ChatGPT, Claude, Dust), fills in the prompt and sends it. */
export async function fillComposer(prompt: string, send: boolean, allowedOrigins?: string[]): Promise<{ filled: boolean; sent: boolean } | Failure> {
  const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));
  const originAllowed = () => !allowedOrigins || allowedOrigins.length === 0 || allowedOrigins.includes(location.origin);
  if (!originAllowed()) {
    return { error: { code: "unexpected_origin", message: "The assistant tab redirected to another site, so Zeus did not send your prompt." } };
  }
  const visible = (el: Element | null): el is HTMLElement => {
    if (!el) return false;
    const rect = el.getBoundingClientRect();
    return rect.width > 0 && rect.height > 0;
  };
  const composerSelectors = [
    "#prompt-textarea",
    "div.ProseMirror[contenteditable=true]",
    "[contenteditable=true][role=textbox]",
    "div.tiptap[contenteditable=true]",
    "[contenteditable=true]",
    "textarea",
  ];
  let composer: HTMLElement | null = null;
  const blocked = () => /just a moment|security verification|verify you are human/i.test(document.title + " " + (document.body?.innerText ?? "").slice(0, 2_000));
  for (let waited = 0; waited < 15_000 && !composer; waited += 250) {
    if (!originAllowed()) {
      return { error: { code: "unexpected_origin", message: "The assistant tab redirected to another site, so Zeus did not send your prompt." } };
    }
    if (waited >= 4_000 && blocked()) break;
    if (waited >= 6_000 && /\b(sign in|log in)\b/i.test((document.body?.innerText ?? "").slice(0, 3_000))) break;
    for (const selector of composerSelectors) {
      const found = Array.from(document.querySelectorAll(selector)).find(visible);
      if (found) {
        composer = found as HTMLElement;
        break;
      }
    }
    if (!composer) await sleep(250);
  }
  if (!originAllowed()) {
    return { error: { code: "unexpected_origin", message: "The assistant tab redirected to another site, so Zeus did not send your prompt." } };
  }
  if (!composer) {
    const text = (document.title + " " + (document.body?.innerText ?? "")).toLowerCase();
    if (/just a moment|security verification|verify you are human|checking your browser/.test(text)) {
      return { error: { code: "challenge", message: `${location.hostname} is showing a security check. Finish it in Chrome, then ask me again.` } };
    }
    if (/\b(sign in|log in|sign up)\b/.test(text)) {
      return { error: { code: "signed_out", message: `You're signed out of ${location.hostname} in Chrome. Sign in, then ask me again.` } };
    }
    return { error: { code: "no_composer", message: `I couldn't find the message box on ${location.hostname}.` } };
  }

  composer.focus();
  if (composer instanceof HTMLTextAreaElement) {
    Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value")?.set?.call(composer, prompt);
    composer.dispatchEvent(new Event("input", { bubbles: true }));
  } else {
    document.execCommand("selectAll");
    document.execCommand("insertText", false, prompt);
  }
  if (!send) return { filled: true, sent: false };
  if (!originAllowed()) {
    return { error: { code: "unexpected_origin", message: "The assistant tab redirected to another site, so Zeus did not send your prompt." } };
  }

  const sendSelectors = [
    "[data-testid=send-button]",
    "button[aria-label='Send message']",
    "button[aria-label*='Send' i]",
    "button[type=submit]",
  ];
  for (let waited = 0; waited < 5_000; waited += 200) {
    await sleep(200);
    for (const selector of sendSelectors) {
      const button = Array.from(document.querySelectorAll<HTMLButtonElement>(selector))
        .find((el) => visible(el) && !el.disabled && el.getAttribute("aria-disabled") !== "true");
      if (button) {
        button.click();
        return { filled: true, sent: true };
      }
    }
  }
  composer.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", code: "Enter", keyCode: 13, bubbles: true }));
  // Many sites ignore a synthetic key. Only an emptied composer proves the message left.
  await sleep(500);
  const left = composer instanceof HTMLTextAreaElement ? composer.value : composer.textContent;
  return { filled: true, sent: !(left ?? "").trim() };
}

// MARK: indexed elements
// The idea of numbering a page's interactive elements and acting on them by number comes from
// browser-use (MIT, Gregor Zunic). The numbered elements stay in this extension's isolated world
// (it lives as long as the document), under a page-state id. A number sent with another id, after
// a navigation, or after the page changed a lot, fails with "stale_elements" instead of hitting
// whatever now sits at that number.

/** A number from an older element list. Nothing was touched. */
export type StaleFailure = { error: { code: "stale_elements"; message: string } };

export type IndexedElement = {
  index: number;
  role: string;
  text: string;
  href?: string;
  inViewport: boolean;
  options?: string[];
};

/** Numbers the visible interactive elements, those on screen first, at most `max`. */
export function indexElements(max: number, expectedURL?: string): { state: string; total: number; elements: IndexedElement[] } | Failure {
  if (expectedURL && location.href !== expectedURL) {
    return { error: { code: "stale_target", message: "The approved page navigated. Nothing was changed." } };
  }
  type ElementSnapshot = {
    tagName: string;
    role: string;
    text: string;
    href: string;
    ariaLabel: string;
    visibleText: string;
  };
  type Registry = {
    state: string;
    href: string;
    elements: Element[];
    snapshots?: ElementSnapshot[];
    changes: number;
    observer: MutationObserver;
  };
  const scope = globalThis as unknown as { __zeusIndex?: Registry };
  const clean = (text: string | null | undefined) => (text ?? "").replace(/\s+/g, " ").trim();
  const clip = (text: string, length: number) => (text.length > length ? text.slice(0, length - 1) + "…" : text);
  const selector = [
    "a[href]", "button", "input:not([type=hidden])", "select", "textarea", "summary",
    "[role=button]", "[role=link]", "[role=checkbox]", "[role=radio]", "[role=switch]", "[role=tab]",
    "[role=menuitem]", "[role=option]", "[role=combobox]", "[role=textbox]", "[role=searchbox]",
    "[contenteditable=''], [contenteditable=true], [contenteditable=plaintext-only]",
  ].join(", ");

  const isSensitiveControl = (el: Element): boolean => {
    if (el.tagName === "INPUT" && ((el as HTMLInputElement).type ?? "").toLowerCase() === "password") return true;
    const autocomplete = el.getAttribute("autocomplete") ?? "";
    if (/cc-|password|one-time-code|new-password|current-password/i.test(autocomplete)) return true;
    const style = getComputedStyle(el) as CSSStyleDeclaration & { webkitTextSecurity?: string };
    const textSecurity = (typeof style.getPropertyValue === "function" ? style.getPropertyValue("-webkit-text-security") : "") ||
      style.webkitTextSecurity || "";
    return !!textSecurity && textSecurity.trim().toLowerCase() !== "none";
  };

  const roleOf = (el: Element): string => {
    // Password and masked credential fields ALWAYS report role="password" regardless of explicit ARIA role.
    if (isSensitiveControl(el)) return "password";
    const explicit = el.getAttribute("role");
    if (explicit) {
      const token = explicit.trim().split(/\s+/)[0] ?? "";
      if (/^[a-z][a-z0-9-]{0,31}$/i.test(token)) return token.toLowerCase();
      return "generic";
    }
    switch (el.tagName) {
      case "A": return "link";
      case "BUTTON": case "SUMMARY": return "button";
      case "SELECT": return "select";
      case "TEXTAREA": return "textbox";
      case "INPUT": {
        const type = ((el as HTMLInputElement).type ?? "text").toLowerCase();
        if (["button", "submit", "reset", "image"].includes(type)) return "button";
        if (["checkbox", "radio", "range", "file", "color", "date", "time", "password"].includes(type)) return type;
        return type === "search" ? "searchbox" : "textbox";
      }
    }
    return (el as HTMLElement).isContentEditable ? "textbox" : "generic";
  };

  const isField = (el: Element): boolean => {
    if (["INPUT", "TEXTAREA", "SELECT"].includes(el.tagName)) return true;
    if ((el as HTMLElement).isContentEditable) return true;
    const explicitRole = (el.getAttribute("role") ?? "").trim().toLowerCase();
    return explicitRole === "textbox" || explicitRole === "searchbox" || explicitRole === "combobox";
  };

  const labelOf = (el: Element): string => {
    const input = el as HTMLInputElement;
    // Cap aria-labelledby resolution to at most 8 IDs and 200 chars each to prevent OOM amplification.
    const labelledBy = (el.getAttribute("aria-labelledby") ?? "")
      .split(/\s+/).filter(Boolean).slice(0, 8)
      .map((id) => (document.getElementById(id)?.textContent ?? "").slice(0, 200))
      .join(" ");
    const forLabel = el.id ? (document.querySelector(`label[for="${CSS.escape(el.id)}"]`)?.textContent ?? "").slice(0, 200) : "";
    const ariaLabel = clean(el.getAttribute("aria-label"));
    const visibleText = isField(el) ? "" : clean((el as HTMLElement).innerText);
    // Prevent ARIA label spoofing (e.g. aria-label="Safe Info" hiding visible "Delete Account").
    if (ariaLabel && visibleText && ariaLabel.toLowerCase() !== visibleText.toLowerCase()) {
      return clip(`${ariaLabel} (${visibleText})`, 80);
    }
    const candidates = [
      ariaLabel,
      labelledBy,
      visibleText,
      isField(el) ? forLabel : "",
      isField(el) ? (el.closest("label")?.textContent ?? "").slice(0, 200) : "",
      el.getAttribute("placeholder"),
      el.tagName === "INPUT" && ["button", "submit", "reset"].includes((input.type ?? "").toLowerCase()) ? input.value : "",
      el.getAttribute("title"),
      el.querySelector("img[alt]")?.getAttribute("alt"),
      isField(el) ? el.getAttribute("name") : "",
    ];
    for (const candidate of candidates) {
      const label = clean(candidate);
      if (label) return clip(label, 80);
    }
    return "";
  };

  const hrefOf = (el: Element): string | undefined => {
    if (el.tagName !== "A") return undefined;
    try {
      const url = new URL((el as HTMLAnchorElement).href);
      if (!/^https?:$/.test(url.protocol)) return undefined;
      url.username = "";
      url.password = "";
      let safeSearch = "";
      if (url.origin === location.origin && url.search) {
        const filtered = new URLSearchParams();
        for (const [k, v] of url.searchParams.entries()) {
          if (/(token|secret|auth|session|key|code|pwd|password|sig)/i.test(k)) continue;
          filtered.append(k, v);
        }
        const s = filtered.toString();
        safeSearch = s ? "?" + s : "";
      }
      const short = url.origin === location.origin ? url.pathname + safeSearch : url.host + url.pathname;
      return clip(short, 60);
    } catch {
      return undefined;
    }
  };

  const safeMax = Math.max(1, Math.min(typeof max === "number" && Number.isFinite(max) ? Math.floor(max) : 150, 150));
  const visible: { el: Element; inViewport: boolean }[] = [];
  const rest: { el: Element; inViewport: boolean }[] = [];
  let scanned = 0;
  for (const el of document.querySelectorAll(selector)) {
    if (++scanned > 5_000) break;
    if ((el as HTMLButtonElement).disabled || el.closest("[aria-hidden=true], [inert]")) continue;
    const rect = el.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) continue;
    const style = getComputedStyle(el);
    if (style.visibility === "hidden" || style.display === "none") continue;
    const opacity = style.opacity !== undefined && style.opacity !== "" ? parseFloat(style.opacity) : 1;
    if (Number.isFinite(opacity) && opacity <= 0) continue;
    const inViewport = rect.bottom > 0 && rect.right > 0 && rect.top < innerHeight && rect.left < innerWidth;
    if (inViewport) visible.push({ el, inViewport: true });
    else rest.push({ el, inViewport: false });
  }
  const total = visible.length + rest.length;
  const pickedEntries = [...visible, ...rest].slice(0, safeMax);
  const picked = pickedEntries.map((entry) => entry.el);
  const computed = pickedEntries.map(({ el, inViewport }, i) => {
    const role = roleOf(el);
    const text = labelOf(el);
    const href = hrefOf(el);
    const item: IndexedElement = { index: i + 1, role, text, inViewport };
    if (href) item.href = href;
    if (el instanceof HTMLSelectElement) {
      item.options = Array.from(el.options).slice(0, 10).map((option) => clip(clean(option.text), 40)).filter(Boolean);
    }
    const snapshot: ElementSnapshot = {
      tagName: el.tagName,
      role,
      text,
      href: el.tagName === "A" ? (el.getAttribute("href") ?? "") : "",
      ariaLabel: clip(clean(el.getAttribute("aria-label")), 80),
      visibleText: isField(el) ? "" : clip(clean((el as HTMLElement).innerText), 80),
    };
    return { item, snapshot };
  });
  const snapshots = computed.map((c) => c.snapshot);

  // Same document, no DOM changes and the same elements & snapshots: keep the state, so numbers hold.
  const previous = scope.__zeusIndex;
  const unchanged = !!previous && previous.href === location.href && previous.changes === 0 &&
    previous.elements.length === picked.length &&
    previous.elements.every((el, i) => el === picked[i]) &&
    !!previous.snapshots && previous.snapshots.length === snapshots.length &&
    previous.snapshots.every((prev, i) => {
      const cur = snapshots[i]!;
      return prev.tagName === cur.tagName && prev.role === cur.role && prev.text === cur.text &&
        prev.href === cur.href && prev.ariaLabel === cur.ariaLabel && prev.visibleText === cur.visibleText;
    });
  if (!unchanged) {
    previous?.observer.disconnect();
    const MAJOR_CHANGE = 500;
    const registry: Registry = {
      state: Math.random().toString(36).slice(2, 8),
      href: location.href,
      elements: picked,
      snapshots,
      changes: 0,
      observer: new MutationObserver((records) => {
        for (const record of records) {
          if (record.type === "childList") {
            for (const node of Array.from(record.addedNodes)) if (node.nodeType === Node.ELEMENT_NODE) registry.changes++;
            for (const node of Array.from(record.removedNodes)) if (node.nodeType === Node.ELEMENT_NODE) registry.changes++;
          } else {
            registry.changes++;
          }
          if (registry.changes > MAJOR_CHANGE) {
            registry.observer.disconnect();
            break;
          }
        }
      }),
    };
    registry.observer.observe(document.documentElement, {
      childList: true,
      subtree: true,
      attributes: true,
      attributeFilter: ["href", "disabled", "aria-disabled", "aria-label", "type", "role", "style", "class", "hidden"],
      characterData: true,
    });
    scope.__zeusIndex = registry;
  }

  const state = scope.__zeusIndex!.state;
  return { state, total, elements: computed.map((c) => c.item) };
}

/** Clicks, types into, chooses an option in, or scrolls to element `index` of page state `state`. */
export function actOnElement(
  action: "click" | "type" | "select" | "scroll",
  index: number,
  state: string,
  args: { text?: string; submit?: boolean; option?: string },
  expectedURL?: string,
):
  | { clicked: string }
  | { typed: string; submitted: boolean }
  | { selected: string }
  | { scrolled: string }
  | Failure
  | StaleFailure {
  if (expectedURL && location.href !== expectedURL) {
    return { error: { code: "stale_target", message: "The approved page navigated. Nothing was changed." } };
  }
  type ElementSnapshot = {
    tagName: string;
    role: string;
    text: string;
    href: string;
    ariaLabel: string;
    visibleText: string;
  };
  type Registry = { state: string; href: string; elements: Element[]; snapshots?: ElementSnapshot[]; changes: number };
  const registry = (globalThis as unknown as { __zeusIndex?: Registry }).__zeusIndex;
  const clean = (value: string | null | undefined) => (value ?? "").replace(/\s+/g, " ").trim();
  const clip = (text: string, length: number) => (text.length > length ? text.slice(0, length - 1) + "…" : text);
  const stale = (why: string): StaleFailure => ({
    error: { code: "stale_elements", message: `Element ${index} is from an older view of this page (${why}).` },
  });

  // More added or removed elements than this since the list was made counts as a new page.
  const MAJOR_CHANGE = 500;
  if (!registry) return stale("no element list for this page");
  if (action !== "scroll" && (!state || state !== registry.state)) return stale("the page state changed");
  if (state && state !== registry.state) return stale("the page state changed");
  if (registry.href !== location.href) return stale("the page navigated");
  if (registry.changes > MAJOR_CHANGE) return stale("the page changed a lot");
  const el = registry.elements[index - 1];
  if (!el) return { error: { code: "not_found", message: `There's no element ${index} on this page.` } };
  if (!el.isConnected) return stale("that element is gone");

  const html = el as HTMLElement;
  const snapshot = registry.snapshots?.[index - 1];
  if (snapshot) {
    if (el.tagName !== snapshot.tagName) return stale("that element changed");
    if (el.tagName === "A" && (el.getAttribute("href") ?? "") !== snapshot.href) {
      return stale("that link destination changed");
    }
    const explicitRole = (el.getAttribute("role") ?? "").trim().toLowerCase();
    const isFieldLike = ["INPUT", "TEXTAREA", "SELECT"].includes(el.tagName) || html.isContentEditable ||
      explicitRole === "textbox" || explicitRole === "searchbox" || explicitRole === "combobox";
    if (!isFieldLike) {
      const currentAria = clip(clean(el.getAttribute("aria-label")), 80);
      const currentVisible = clip(clean(html.innerText), 80);
      if (currentAria !== snapshot.ariaLabel || currentVisible !== snapshot.visibleText) {
        return stale("that element's label changed");
      }
    }
  }

  const label = (clean(el.getAttribute("aria-label") || html.innerText || el.getAttribute("placeholder") || el.getAttribute("title")) ||
    el.tagName.toLowerCase()).slice(0, 120);
  html.scrollIntoView({ block: "center" });

  switch (action) {
    case "scroll":
      return { scrolled: label };

    case "click": {
      if ((el as HTMLButtonElement).disabled || el.getAttribute("aria-disabled") === "true") {
        return { error: { code: "disabled", message: `"${label}" can't be clicked right now.` } };
      }
      if (el.tagName === "A") {
        const rawHref = (el.getAttribute("href") ?? "").replace(/[\u0000-\u0020]+/g, "").toLowerCase();
        if (rawHref.startsWith("javascript:") || rawHref.startsWith("vbscript:") || rawHref.startsWith("data:")) {
          return { error: { code: "unsafe_link", message: "That link uses an unsupported scheme and was not clicked." } };
        }
      }
      const rect = el.getBoundingClientRect();
      const style = getComputedStyle(el);
      const opacity = style.opacity !== undefined && style.opacity !== "" ? parseFloat(style.opacity) : 1;
      if (rect.width <= 0 || rect.height <= 0 || style.visibility === "hidden" || style.display === "none" ||
          (Number.isFinite(opacity) && opacity <= 0)) {
        return { error: { code: "not_visible", message: `"${label}" is not visible on this page.` } };
      }
      if (typeof document.elementFromPoint === "function" && typeof rect.left === "number" && typeof rect.top === "number") {
        const cx = rect.left + rect.width / 2;
        const cy = rect.top + rect.height / 2;
        if (Number.isFinite(cx) && Number.isFinite(cy)) {
          const hit = document.elementFromPoint(cx, cy);
          if (hit && hit !== el && !(typeof el.contains === "function" && el.contains(hit)) &&
              !(typeof hit.contains === "function" && hit.contains(el))) {
            return { error: { code: "occluded", message: `"${label}" is covered by another element on this page.` } };
          }
        }
      }
      if (typeof html.click === "function") html.click();
      else el.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, view: window }));
      return { clicked: label };
    }

    case "select": {
      if (!(el instanceof HTMLSelectElement)) {
        return { error: { code: "not_select", message: `Element ${index} isn't a dropdown. Click it, then pick from the list.` } };
      }
      const wanted = clean(args.option).toLowerCase();
      const options = Array.from(el.options).filter((option) => !option.disabled);
      const match = options.find((option) => clean(option.text).toLowerCase() === wanted) ??
        options.find((option) => option.value.toLowerCase() === wanted) ??
        options.find((option) => clean(option.text).toLowerCase().includes(wanted));
      if (!wanted || !match) return { error: { code: "not_found", message: `"${args.option ?? ""}" isn't one of the choices.` } };
      el.focus();
      if (el.multiple) match.selected = true;
      else el.value = match.value;
      el.dispatchEvent(new Event("input", { bubbles: true }));
      el.dispatchEvent(new Event("change", { bubbles: true }));
      return { selected: clean(match.text).slice(0, 120) };
    }

    case "type": {
      const input = el as HTMLInputElement;
      const textual = el instanceof HTMLTextAreaElement || html.isContentEditable ||
        (el instanceof HTMLInputElement && !["hidden", "checkbox", "radio", "submit", "button", "reset", "image", "file", "range", "color"].includes((el.type ?? "").toLowerCase()));
      if (!textual || input.disabled || input.readOnly) {
        return { error: { code: "not_editable", message: `Element ${index} isn't a text field.` } };
      }
      // Passwords, OTPs, and card details are always left to you.
      const autocomplete = el.getAttribute("autocomplete") ?? "";
      const style = getComputedStyle(el) as CSSStyleDeclaration & { webkitTextSecurity?: string };
      const textSecurity = (typeof style.getPropertyValue === "function" ? style.getPropertyValue("-webkit-text-security") : "") ||
        style.webkitTextSecurity || "";
      const labelled = el.id ? document.querySelector(`label[for="${CSS.escape(el.id)}"]`) : null;
      const hints = [
        el.getAttribute("name"), el.getAttribute("id"), el.getAttribute("aria-label"), el.getAttribute("placeholder"),
        labelled?.textContent, el.closest("label")?.textContent,
      ].filter(Boolean).join(" ").replace(/[\u00AD\u200B-\u200F\u202A-\u202E\u2060-\u206F\uFEFF]/g, "");
      const isSensitive =
        (el instanceof HTMLInputElement && (el.type ?? "").toLowerCase() === "password") ||
        /cc-|password|one-time-code|new-password|current-password/i.test(autocomplete) ||
        (!!textSecurity && textSecurity.trim().toLowerCase() !== "none") ||
        /\b(password|passcode|passphrase|pin|cvv|cvc|card[-_\s]?number|security[-_\s]?code|verification[-_\s]?code|one[-_\s]?time[-_\s]?code|otp|totp|2fa|ssn|social[-_\s]?security)\b/i.test(hints);
      if (isSensitive) {
        return { error: { code: "sensitive_field", message: "That's a password or payment field. Please type it yourself." } };
      }
      const text = args.text ?? "";
      html.focus();
      if (el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement) {
        const proto = el instanceof HTMLInputElement ? HTMLInputElement.prototype : HTMLTextAreaElement.prototype;
        Object.getOwnPropertyDescriptor(proto, "value")?.set?.call(el, text);
        el.dispatchEvent(new Event("input", { bubbles: true }));
        el.dispatchEvent(new Event("change", { bubbles: true }));
      } else {
        const range = document.createRange();
        range.selectNodeContents(el);
        const selection = getSelection();
        selection?.removeAllRanges();
        selection?.addRange(range);
        document.execCommand("insertText", false, text);
      }
      let submitted = false;
      if (args.submit) {
        const form = el.closest("form");
        if (form) {
          form.requestSubmit();
        } else {
          for (const type of ["keydown", "keypress", "keyup"]) {
            el.dispatchEvent(new KeyboardEvent(type, { key: "Enter", code: "Enter", keyCode: 13, bubbles: true }));
          }
        }
        submitted = true;
      }
      return { typed: label, submitted };
    }
  }
}

/** Scrolls the page (or, on app-like pages, its biggest scrolling panel) by `pages` screens. */
export function scrollPage(
  direction: "up" | "down",
  pages: number,
  expectedURL?: string,
): { atTop: boolean; atBottom: boolean } | Failure {
  if (expectedURL && location.href !== expectedURL) {
    return { error: { code: "stale_target", message: "The approved page navigated. Nothing was changed." } };
  }
  const page = document.scrollingElement ?? document.documentElement;
  let target: Element = page;
  if (page.scrollHeight <= page.clientHeight + 4) {
    let biggest = 0;
    let scanned = 0;
    for (const el of document.querySelectorAll("body *")) {
      if (++scanned > 3_000) break;
      if (el.scrollHeight <= el.clientHeight + 4 || el.clientHeight < 100) continue;
      if (!/(auto|scroll|overlay)/.test(getComputedStyle(el).overflowY)) continue;
      const rect = el.getBoundingClientRect();
      if (rect.width * rect.height > biggest) {
        biggest = rect.width * rect.height;
        target = el;
      }
    }
  }
  const height = target === page ? innerHeight : target.clientHeight;
  const sign = direction === "up" ? -1 : 1;
  const safePages = Math.max(0.1, Math.min(typeof pages === "number" && Number.isFinite(pages) ? pages : 1, 10));
  target.scrollBy({ top: sign * safePages * height * 0.85, behavior: "instant" as ScrollBehavior });
  return {
    atTop: target.scrollTop <= 0,
    atBottom: target.scrollTop + target.clientHeight >= target.scrollHeight - 2,
  };
}

/** The page's main readable text (its article or main content, else the whole page), cut to `limit`. */
export function extractText(
  limit: number,
  expectedURL?: string,
): { url: string; title: string; text: string; length: number; truncated: boolean } | Failure {
  if (expectedURL && location.href !== expectedURL) {
    return { error: { code: "stale_target", message: "The approved page navigated. Nothing was changed." } };
  }
  const textOf = (el: Element | null) => (el as HTMLElement | null)?.innerText ?? "";
  const tidy = (text: string) =>
    text.replace(/[^\S\n]+/g, " ").replace(/ *\n */g, "\n").replace(/\n{3,}/g, "\n\n").trim();
  const bodyLength = textOf(document.body).length;

  let root: Element | null = null;
  for (const selector of ["article", "main", "[role=main]", "#content", "#main"]) {
    const found = Array.from(document.querySelectorAll(selector))
      .slice(0, 50)
      .map((el) => ({ el, length: textOf(el).length }))
      .sort((a, b) => b.length - a.length)[0];
    if (found && found.length >= Math.min(500, bodyLength * 0.3)) {
      root = found.el;
      break;
    }
  }
  if (!root) {
    // No marked-up main content: take the block holding the most paragraph text.
    const scores = new Map<Element, number>();
    let pScanned = 0;
    for (const paragraph of document.querySelectorAll("p")) {
      if (++pScanned > 2_000) break;
      const length = textOf(paragraph).length;
      if (length < 40) continue;
      const parent = paragraph.parentElement;
      if (parent) scores.set(parent, (scores.get(parent) ?? 0) + length);
      const grandparent = parent?.parentElement;
      if (grandparent) scores.set(grandparent, (scores.get(grandparent) ?? 0) + length / 2);
    }
    let best = 400;
    for (const [el, score] of scores) {
      if (score > best) {
        best = score;
        root = el;
      }
    }
  }

  const text = tidy(textOf(root ?? document.body));
  const max = Math.max(1, Math.min(typeof limit === "number" && Number.isFinite(limit) ? Math.floor(limit) : 4_000, 20_000));
  let cut = text;
  if (text.length > max) {
    cut = text.slice(0, max - 1);
    const lastBreak = cut.search(/\s\S*$/);
    if (lastBreak >= max * 0.8) cut = cut.slice(0, lastBreak);
    cut = cut.trimEnd() + "…";
  }
  return {
    url: String(location.href ?? "").slice(0, 4_096),
    title: String(document.title ?? "").slice(0, 500),
    text: cut,
    length: text.length,
    truncated: cut !== text,
  };
}

/**
 * Dev-mode read-only page inspection (`structure`, `forms`, `tables`, `links`, `diagnostics`).
 * Runs in the extension's isolated world, caps output size, and NEVER reads input/textarea values.
 */
export function inspectPage(
  rawTopic: string,
  expectedURL?: string,
): { url: string; title: string; topic: string; summary: string; data: Record<string, unknown> } | Failure {
  if (expectedURL && location.href !== expectedURL) {
    return { error: { code: "stale_target", message: "The approved page navigated. Nothing was changed." } };
  }
  const clean = (value: string | null | undefined) => (value ?? "").replace(/\s+/g, " ").trim();
  const clip = (value: string, max: number) => (value.length > max ? value.slice(0, max - 1) + "…" : value);
  const sanitizeURL = (rawHref: string | null | undefined, keepSafeQuery: boolean, maxLen: number): string => {
    const trimmed = clean(rawHref);
    if (!trimmed) return "";
    try {
      const parsed = new URL(trimmed, location.href);
      if (!/^https?:$/.test(parsed.protocol)) return "";
      parsed.username = "";
      parsed.password = "";
      let safeSearch = "";
      if (keepSafeQuery && parsed.search) {
        const kept = new URLSearchParams();
        for (const [k, v] of parsed.searchParams.entries()) {
          if (/(token|secret|auth|session|key|code|pwd|password|sig)/i.test(k)) continue;
          kept.append(k, v);
        }
        const s = kept.toString();
        safeSearch = s ? "?" + s : "";
      }
      const sameOrigin = (() => { try { return parsed.origin === new URL(location.href).origin; } catch { return false; } })();
      return clip(sameOrigin ? parsed.pathname + safeSearch : parsed.host + parsed.pathname, maxLen);
    } catch {
      return "";
    }
  };
  const safePageURL = (() => {
    try {
      const u = new URL(location.href);
      u.username = "";
      u.password = "";
      return clip(u.href, 4_096);
    } catch {
      return clip(String(location.href ?? ""), 4_096);
    }
  })();
  const safeCellText = (el: Element): string => {
    // Never read typed values out of textarea or contenteditable descendants inside tables/cells.
    if (el.tagName === "TEXTAREA" || (el as HTMLElement).isContentEditable) return "";
    if (typeof el.querySelector === "function" && el.querySelector("textarea, [contenteditable=true], input[type=password]")) {
      return "[input]";
    }
    return clean(el.textContent);
  };
  const raw = clean(rawTopic).toLowerCase();
  const topic =
    raw === "forms" || raw === "form" || raw === "inputs" || raw === "fields" ? "forms"
    : raw === "tables" || raw === "table" || raw === "grid" ? "tables"
    : raw === "links" || raw === "link" || raw === "anchors" ? "links"
    : raw === "diagnostics" || raw === "diagnostic" || raw === "diag" || raw === "meta" || raw === "perf" || raw === "errors" ? "diagnostics"
    : "structure";

  const lines: string[] = [];
  let data: Record<string, unknown> = {};

  if (topic === "forms") {
    const forms = Array.from(document.querySelectorAll("form")).slice(0, 10);
    const labelFor = (el: Element) => {
      const id = el.getAttribute("id");
      const explicit = id ? document.querySelector(`label[for="${CSS.escape(id)}"]`)?.textContent : "";
      const wrapped = el.closest("label")?.textContent ?? "";
      return clip(clean(el.getAttribute("aria-label") || explicit || wrapped || el.getAttribute("placeholder") || el.getAttribute("name")), 60);
    };
    const inspectControls = (root: ParentNode, limit: number) =>
      Array.from(root.querySelectorAll("input, select, textarea, button")).slice(0, limit).map((el) => {
        const tag = el.tagName.toLowerCase();
        const type = tag === "input" ? (el.getAttribute("type") || "text").toLowerCase() : tag;
        const autocomplete = clean(el.getAttribute("autocomplete"));
        const style = typeof getComputedStyle === "function"
          ? (getComputedStyle(el) as CSSStyleDeclaration & { webkitTextSecurity?: string })
          : undefined;
        const textSecurity = (style && typeof style.getPropertyValue === "function" ? style.getPropertyValue("-webkit-text-security") : "") ||
          style?.webkitTextSecurity || "";
        const sensitive = type === "password" ||
          /cc-|password|one-time-code|new-password|current-password/i.test(autocomplete) ||
          (!!textSecurity && textSecurity.trim().toLowerCase() !== "none");
        return {
          tag,
          type,
          name: clip(clean(el.getAttribute("name")), 40),
          label: labelFor(el),
          required: el.hasAttribute("required") || el.getAttribute("aria-required") === "true",
          disabled: el.hasAttribute("disabled") || el.getAttribute("aria-disabled") === "true",
          sensitive,
        };
      });

    if (forms.length > 0) {
      const parsed = forms.map((form, idx) => {
        const controls = inspectControls(form, 20);
        const method = clip(clean(form.getAttribute("method") || "get").toUpperCase(), 12);
        const action = sanitizeURL(form.getAttribute("action"), false, 80);
        return { index: idx + 1, method, action, controlCount: controls.length, controls };
      });
      data = { formCount: parsed.length, forms: parsed };
      for (const f of parsed) {
        const fields = f.controls.map((c) => `${c.type}:${c.label || c.name || "(unlabeled)"}${c.sensitive ? " [sensitive]" : ""}${c.required ? "*" : ""}`);
        lines.push(`Form #${f.index} (${f.method}${f.action ? " " + f.action : ""}): ${fields.join(", ")}`);
      }
    } else {
      const loose = inspectControls(document, 30);
      data = { formCount: 0, controls: loose };
      lines.push(loose.length === 0
        ? "No forms or form controls found."
        : `Standalone controls (${loose.length}): ${loose.map((c) => `${c.type}:${c.label || c.name || "(unlabeled)"}${c.sensitive ? " [sensitive]" : ""}`).join(", ")}`);
    }
  } else if (topic === "tables") {
    const tables = Array.from(document.querySelectorAll("table")).slice(0, 6).map((table, idx) => {
      const caption = clip(clean(table.querySelector("caption")?.textContent), 80);
      const headers = Array.from(table.querySelectorAll("thead th, tr:first-child th")).slice(0, 12).map((th) => clip(safeCellText(th), 40));
      const rows = Array.from(table.querySelectorAll("tbody tr, tr"));
      const preview = rows.slice(0, 8).map((row) =>
        Array.from(row.querySelectorAll("td, th")).slice(0, 8).map((cell) => clip(safeCellText(cell), 50))
      ).filter((cells) => cells.length > 0);
      return { index: idx + 1, caption, headers, rowCount: rows.length, preview };
    });
    data = { tableCount: tables.length, tables };
    if (tables.length === 0) {
      lines.push("No tables found.");
    } else {
      for (const t of tables) {
        lines.push(`Table #${t.index}${t.caption ? ` "${t.caption}"` : ""} (${t.rowCount} rows) headers: ${t.headers.join(" | ") || "(none)"}`);
        for (const row of t.preview.slice(0, 4)) lines.push(`  - ${row.join(" | ")}`);
      }
    }
  } else if (topic === "links") {
    const origin = (() => { try { return new URL(location.href).origin; } catch { return ""; } })();
    const links: { text: string; href: string; external: boolean }[] = [];
    let scanned = 0;
    for (const anchor of document.querySelectorAll("a[href]")) {
      if (links.length >= 50 || ++scanned > 2_000) break;
      const rawHref = anchor.getAttribute("href") ?? "";
      let safeHref = "";
      let external = false;
      try {
        const parsed = new URL(rawHref, location.href);
        if (!/^https?:$/.test(parsed.protocol)) continue;
        parsed.username = "";
        parsed.password = "";
        external = !!origin && parsed.origin !== origin;
        safeHref = sanitizeURL(parsed.href, !external, 100);
        if (!safeHref) continue;
      } catch {
        continue;
      }
      const text = clip(clean(anchor.getAttribute("aria-label") || (anchor as HTMLElement).innerText || anchor.textContent), 60);
      links.push({ text: text || "(untitled)", href: safeHref, external });
    }
    data = { linkCount: links.length, links };
    if (links.length === 0) {
      lines.push("No http(s) links found.");
    } else {
      for (const l of links.slice(0, 30)) lines.push(`${l.external ? "[ext] " : ""}${l.text} -> ${l.href}`);
    }
  } else if (topic === "diagnostics") {
    const imgs = Array.from(document.querySelectorAll("img")).slice(0, 2_000);
    const brokenImages = imgs.filter((img) => (img as HTMLImageElement).complete && (img as HTMLImageElement).naturalWidth === 0).length;
    const missingAlt = imgs.filter((img) => !clean(img.getAttribute("alt"))).length;
    const canonical = sanitizeURL(document.querySelector("link[rel=canonical]")?.getAttribute("href"), false, 160);
    const description = clip(clean(document.querySelector("meta[name=description]")?.getAttribute("content")), 200);
    const viewport = { width: typeof innerWidth === "number" ? innerWidth : 0, height: typeof innerHeight === "number" ? innerHeight : 0 };
    const scrollHeight = document.documentElement?.scrollHeight ?? 0;
    const domCount = document.querySelectorAll("*").length;
    const iframeCount = document.querySelectorAll("iframe").length;
    const readyState = clip(String(document.readyState ?? "unknown"), 32);
    const lang = clip(clean(document.documentElement?.getAttribute("lang")), 32);
    data = {
      readyState,
      lang,
      viewport,
      scrollHeight,
      domCount,
      iframeCount,
      imageCount: imgs.length,
      brokenImages,
      missingAlt,
      canonical,
      description,
    };
    lines.push(
      `readyState=${readyState} lang=${lang || "(none)"} viewport=${viewport.width}x${viewport.height} scrollHeight=${scrollHeight}`,
      `dom=${domCount} iframes=${iframeCount} images=${imgs.length} brokenImages=${brokenImages} missingAlt=${missingAlt}`,
    );
    if (canonical) lines.push(`canonical=${canonical}`);
    if (description) lines.push(`description=${description}`);
  } else {
    const headings = Array.from(document.querySelectorAll("h1, h2, h3, h4, h5, h6")).slice(0, 30).map((h) => ({
      level: h.tagName.toLowerCase(),
      text: clip(safeCellText(h), 80),
    })).filter((h) => h.text.length > 0);
    const landmarks = Array.from(document.querySelectorAll("header, nav, main, aside, footer, [role=banner], [role=navigation], [role=main], [role=complementary], [role=contentinfo]"))
      .slice(0, 20)
      .map((el) => ({
        role: clip(clean(el.getAttribute("role")) || el.tagName.toLowerCase(), 32),
        label: clip(clean(el.getAttribute("aria-label")), 50),
      }));
    const counts = {
      forms: document.querySelectorAll("form").length,
      tables: document.querySelectorAll("table").length,
      links: document.querySelectorAll("a[href]").length,
      buttons: document.querySelectorAll("button, [role=button]").length,
    };
    data = { headings, landmarks, counts };
    lines.push(`Counts: forms=${counts.forms}, tables=${counts.tables}, links=${counts.links}, buttons=${counts.buttons}`);
    if (landmarks.length > 0) {
      lines.push(`Landmarks: ${landmarks.map((l) => l.label ? `${l.role}(${l.label})` : l.role).join(", ")}`);
    }
    if (headings.length > 0) {
      lines.push("Headings:");
      for (const h of headings.slice(0, 20)) lines.push(`  ${h.level}: ${h.text}`);
    }
  }

  const summary = clip(lines.join("\n"), 3_500);
  return { url: safePageURL, title: clip(String(document.title ?? ""), 500), topic, summary, data };
}

/**
 * What the page's best media element says, read only. The element is chosen by the helper below: `video` and
 * `audio` in this frame that carry no MediaStream (a call), have a source, are not muted and are not silent,
 * ranked by playing, then largest visible area, then longest finite length. A page with only a MediaStream gives
 * nothing, so a call is never read. The fingerprint is a short hash of the source and rounded length: it names the
 * element and is never the address.
 */
export function mediaState() {
  const choose = (): HTMLMediaElement | null => {
    const area = (el: HTMLMediaElement) => {
      const rect = el.getBoundingClientRect();
      const width = Math.min(rect.right, innerWidth) - Math.max(rect.left, 0);
      const height = Math.min(rect.bottom, innerHeight) - Math.max(rect.top, 0);
      return width > 0 && height > 0 ? width * height : 0;
    };
    const length = (el: HTMLMediaElement) => (Number.isFinite(el.duration) ? el.duration : 0);
    const candidates = Array.from(document.querySelectorAll<HTMLMediaElement>("video, audio"))
      .filter((el) => el.srcObject === null && el.currentSrc !== "" && !el.muted && el.volume > 0)
      .map((el) => ({ el, paused: Number(el.paused), area: area(el), length: length(el) }));
    candidates.sort((a, b) => a.paused - b.paused || b.area - a.area || b.length - a.length);
    return candidates[0]?.el ?? null;
  };
  const fingerprint = (el: HTMLMediaElement) => {
    const text = `${el.currentSrc}|${Number.isFinite(el.duration) ? Math.round(el.duration) : "live"}`;
    let hash = 2166136261;
    for (let index = 0; index < text.length; index++) {
      hash ^= text.charCodeAt(index);
      hash = Math.imul(hash, 16777619);
    }
    return (hash >>> 0).toString(16).padStart(8, "0");
  };
  const el = choose();
  if (!el) return { href: location.href, found: false as const };
  const session = navigator.mediaSession;
  const meta = session?.metadata;
  const text = (value: unknown, limit = 2_000) => (typeof value === "string" ? value.slice(0, limit) : "");
  return {
    href: location.href,
    found: true as const,
    title: text(meta?.title),
    artist: text(meta?.artist),
    album: text(meta?.album),
    artwork: Array.from(meta?.artwork ?? []).slice(0, 8).map((image) => ({ src: text(image.src, 4_096), sizes: text(image.sizes, 64) })),
    playbackState: text(session?.playbackState) || "none",
    currentTime: el.currentTime,
    duration: Number.isFinite(el.duration) ? el.duration : null,
    playbackRate: el.playbackRate,
    paused: el.paused,
    seekable: el.seekable.length > 0,
    fingerprint: fingerprint(el),
  };
}

/**
 * Plays, pauses or seeks the element `mediaState` chose, only on the page it was read from and only while that
 * element still has the fingerprint it was read with. Anything else changes nothing. A seek stays inside the
 * seekable range and short of its end. The helpers repeat `mediaState`'s: each page function stands alone.
 */
export async function mediaCommand(
  action: "play" | "pause" | "seek", seconds: number | null, fingerprintWanted: string, expectedURL: string,
): Promise<{ done: string; currentTime: number } | Failure> {
  const stale = (): Failure => ({ error: { code: "stale_target", message: "The video or audio changed. Nothing was changed." } });
  if (location.href !== expectedURL) return stale();
  const choose = (): HTMLMediaElement | null => {
    const area = (el: HTMLMediaElement) => {
      const rect = el.getBoundingClientRect();
      const width = Math.min(rect.right, innerWidth) - Math.max(rect.left, 0);
      const height = Math.min(rect.bottom, innerHeight) - Math.max(rect.top, 0);
      return width > 0 && height > 0 ? width * height : 0;
    };
    const length = (el: HTMLMediaElement) => (Number.isFinite(el.duration) ? el.duration : 0);
    const candidates = Array.from(document.querySelectorAll<HTMLMediaElement>("video, audio"))
      .filter((el) => el.srcObject === null && el.currentSrc !== "" && !el.muted && el.volume > 0)
      .map((el) => ({ el, paused: Number(el.paused), area: area(el), length: length(el) }));
    candidates.sort((a, b) => a.paused - b.paused || b.area - a.area || b.length - a.length);
    return candidates[0]?.el ?? null;
  };
  const fingerprint = (el: HTMLMediaElement) => {
    const text = `${el.currentSrc}|${Number.isFinite(el.duration) ? Math.round(el.duration) : "live"}`;
    let hash = 2166136261;
    for (let index = 0; index < text.length; index++) {
      hash ^= text.charCodeAt(index);
      hash = Math.imul(hash, 16777619);
    }
    return (hash >>> 0).toString(16).padStart(8, "0");
  };
  const el = choose();
  if (!el || fingerprint(el) !== fingerprintWanted) return stale();
  if (action === "pause") {
    el.pause();
    return { done: "pause", currentTime: el.currentTime };
  }
  if (action === "play") {
    try { await el.play(); }
    catch { return { error: { code: "blocked_by_page", message: "The page didn't let Zeus start playback." } }; }
    return { done: "play", currentTime: el.currentTime };
  }
  const ranges = el.seekable;
  if (typeof seconds !== "number" || !Number.isFinite(seconds) || ranges.length === 0) {
    return { error: { code: "not_supported", message: "This media can't be scrubbed." } };
  }
  const start = ranges.start(0);
  const end = ranges.end(ranges.length - 1);
  const limit = end > start + 1 ? end - 0.5 : end;
  el.currentTime = Math.min(Math.max(seconds, start), limit);
  return { done: "seek", currentTime: el.currentTime };
}
