#!/usr/bin/env node
// Trae CN check-in via the desktop pet right-click menu.
// Registers a third-party menu item on dsh-pet standalone, long-polls clicks,
// claims the daily reward through trae-codex-bridge, and bubbles the result.
// Also re-registers after pet restarts (menu registry is in-memory).
import { readFileSync } from "node:fs";
import { join } from "node:path";

const HOME = process.env.USERPROFILE || process.env.HOME;
const RUNTIME = join(HOME, ".codex", "integrations", "codex-pet", "data", "standalone-runtime.json");
const BRIDGE = join(HOME, ".codex", "data", "trae-codex-bridge", "config.json");
const OWNER = "codex-trae";
const LABEL = "Trae \u7b7e\u5230";

function pet() {
  const rt = JSON.parse(readFileSync(RUNTIME, "utf8"));
  return { base: `http://127.0.0.1:${rt.port}/dsh-pet-7340`, token: rt.token };
}

async function call(method, path, body, timeoutMs = 20000) {
  const { base, token } = pet();
  const res = await fetch(base + path, {
    method,
    headers: { "x-dsh-pet-token": token, "content-type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(timeoutMs),
  });
  const text = await res.text();
  return text ? JSON.parse(text) : null;
}

async function bridgeCall(method, path) {
  const cfg = JSON.parse(readFileSync(BRIDGE, "utf8"));
  const host = typeof cfg.host === "string" && cfg.host ? cfg.host : "127.0.0.1";
  const res = await fetch(`http://${host}:${cfg.port}${path}`, {
    method,
    headers: { Authorization: `Bearer ${cfg.token}` },
    signal: AbortSignal.timeout(30000),
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`bridge HTTP ${res.status} ${text.slice(0, 200)}`);
  return JSON.parse(text);
}

async function bubble(text) {
  try { await call("POST", "/broadcast?pet=main&surface=desktop", { text, duration: 6000 }); } catch {}
}

async function doCheckin() {
  try {
    const res = await bridgeCall("POST", "/v1/checkin");
    const st = res.status || {};
    await bubble(res.claimed ? `\u7b7e\u5230\u6210\u529f\uff0c\u5956\u52b1 ${st.credits ?? "?"} Credits` : `\u4eca\u65e5\u5df2\u7b7e\u5230\uff08${st.credits ?? "?"} Credits\uff09`);
    // refresh the trae balance leaf so the bubble shows fresh credits
    try { await call("POST", "/balance?provider=trae-cn"); } catch {}
  } catch (e) {
    await bubble(`\u7b7e\u5230\u5931\u8d25\uff1a${String(e?.message || e).slice(0, 60)}`);
  }
}

async function loop() {
  for (;;) {
    try {
      const reg = await call("POST", "/menu/item", { owner: OWNER, labels: [LABEL], target: "desktop" });
      if (!reg?.ok) throw new Error("menu register failed: " + JSON.stringify(reg));
      for (;;) {
        const ev = await call("GET", `/menu/events?owner=${OWNER}&wait=10000`, undefined, 15000);
        if (!ev?.ok) break; // pet restarted -> re-register
        if (ev.events && ev.events[LABEL]) await doCheckin();
      }
    } catch {
      // pet or bridge not up yet; retry slowly
    }
    await new Promise((r) => setTimeout(r, 15000));
  }
}

loop();
