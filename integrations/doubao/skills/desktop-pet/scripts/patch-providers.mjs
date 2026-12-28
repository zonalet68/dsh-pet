#!/usr/bin/env node
// 通用版余额补丁：给 dsh-pet 构建产物 lib/standalone.js 注入可选的 Trae CN / 千问云余额路由。
// 本机没有对应桥接配置或 CLI 时自动跳过，不影响其余功能；已打过补丁直接退出（幂等）。
// 用法：node patch-providers.mjs --root <dsh-pet 包目录>
import { readFileSync, writeFileSync, copyFileSync, existsSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';

const argv = process.argv.slice(2);
const flag = (name) => {
  const i = argv.indexOf(name);
  return i >= 0 ? argv[i + 1] : undefined;
};

const root = flag('--root') || process.env.DSH_PET_ROOT || '';
if (!root) {
  console.error('缺少 --root <dsh-pet 包目录>');
  process.exit(2);
}
const target = join(root, 'lib', 'standalone.js');
const backupDir = join(root, 'backup-patch');
const MARKER = 'codex-local providers (migration: trae-cn + qianwen-cloud)';

if (!existsSync(target)) {
  console.error('找不到构建产物: ' + target);
  process.exit(1);
}

const src = readFileSync(target, 'utf8');
if (src.includes(MARKER)) {
  console.log('already-patched');
  process.exit(0);
}

const REGION = `//#region ${MARKER}
// 通用补丁：lib 产物里没有 trae-cn 路由（src 有、tsdown 在多数机器上构建不了），
// 也补一条千问云路由（走本机 qianwen CLI 的 OAuth 登录态，不碰 API Key）。
// 两条路由都按需注册：没有桥接配置 / 没有 CLI 就跳过，不报错。
function localNum(value, what) {
  const n = Number(value);
  if (!Number.isFinite(n)) throw new Error("dsh-pet: 余额数据非法字段 " + what);
  return n;
}
function localStr(value, what) {
  if (typeof value !== "string" || value.length === 0) throw new Error("dsh-pet: 余额数据非法字段 " + what);
  return value;
}
function localObj(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value) ? value : void 0;
}
function localReadable(path) {
  try { readFileSync(path); return true; } catch { return false; }
}
const CODEX_RELAY_BALANCE = [
  [/trae/i, "trae-cn"],
  [/千问|qianwen/i, "qianwen-cloud"],
  [/deepseek/i, "deepseek-official"],
  [/火山|volcano|ark|doubao/i, ""]
];
function codexFollowProvider() {
  try {
    const home = process.env.USERPROFILE || process.env.HOME || "";
    const logPath = join(home, ".codex-session-delete", "codex-plus.log");
    const fd = openSync(logPath, "r");
    let text = "";
    try {
      const size = fstatSync(fd).size;
      const start = Math.max(0, size - 262144);
      const buf = Buffer.alloc(size - start);
      readSync(fd, buf, 0, buf.length, start);
      text = buf.toString("utf8");
    } finally { closeSync(fd); }
    const lines = text.split("\\n");
    for (let i = lines.length - 1; i >= 0; i--) {
      const line = lines[i];
      if (!line.includes("protocol_proxy.upstream_request")) continue;
      let ev;
      try { ev = JSON.parse(line); } catch { continue; }
      const relay = String(ev?.detail?.relayId ?? ev?.detail?.relayName ?? "");
      if (!relay) continue;
      for (const [re, id] of CODEX_RELAY_BALANCE) if (re.test(relay)) return id;
      return "";
    }
  } catch {}
  return "";
}
const TRAE_CN_PROVIDER_ID = "trae-cn";
function traeBridgeConfigPath() {
  const override = process.env.TRAE_BRIDGE_HOME;
  if (override) return join(override, "config.json");
  const home = process.env.USERPROFILE || process.env.HOME || "";
  return join(home, ".codex", "data", "trae-codex-bridge", "config.json");
}
const traeCnProvider = {
  id: TRAE_CN_PROVIDER_ID,
  name: "Trae CN",
  timeoutMs: QUERY_BUDGET_MS,
  async fetch({ provider }) {
    const cfg = localObj(JSON.parse(await readFile(traeBridgeConfigPath(), "utf8")));
    if (!cfg) throw new Error("dsh-pet: 桥接配置不是对象");
    const port = localNum(cfg.port, "port");
    const token = localStr(cfg.token, "token");
    const host = typeof cfg.host === "string" && cfg.host.length > 0 ? cfg.host : "127.0.0.1";
    const res = await fetchWithRetry(\`http://\${host}:\${port}/v1/credits\`, token);
    if (!res.ok) {
      let detail = "";
      try {
        const body = localObj(await res.json());
        const message = localObj(body?.error)?.message;
        if (typeof message === "string") detail = " " + message;
      } catch {}
      throw new Error("trae bridge credits HTTP " + res.status + detail);
    }
    const body = localObj(await res.json());
    if (!body) throw new Error("dsh-pet: trae credits 响应不是对象");
    const unit = localStr(body.unit, "unit");
    const remaining = localNum(body.remaining, "remaining");
    const total = localNum(body.total, "total");
    return {
      ok: true,
      provider,
      shape: "points",
      data: { unit, total: String(remaining), ...total > 0 ? { full: String(total) } : {} }
    };
  }
};
function ensureTraeCnProvider() {
  if (resolveBalanceProvider(TRAE_CN_PROVIDER_ID)) return;
  registerBalanceProvider(traeCnProvider);
}
const QIANWEN_CLOUD_PROVIDER_ID = "qianwen-cloud";
function qianwenCliEntry() {
  const home = process.env.USERPROFILE || process.env.HOME || "";
  return join(process.env.APPDATA || join(home, "AppData", "Roaming"), "npm", "node_modules", "@qianwenai", "qianwen-cli", "dist", "bin", "qianwen.js");
}
function qianwenCli(args) {
  return new Promise((resolve, reject) => {
    let stdout = "";
    let stderr = "";
    let child;
    try {
      child = spawn(process.execPath, [qianwenCliEntry(), ...args, "--format", "json"], { windowsHide: true, stdio: ["ignore", "pipe", "pipe"] });
    } catch (e) {
      reject(e instanceof Error ? e : new Error(String(e)));
      return;
    }
    const timer = setTimeout(() => { child.kill(); reject(new Error("qianwen CLI 超时（15 秒）")); }, 15e3);
    timer.unref();
    child.stdout.on("data", (d) => { stdout += d; });
    child.stderr.on("data", (d) => { stderr += d; });
    child.on("error", (e) => { clearTimeout(timer); reject(e); });
    child.on("close", (code) => {
      clearTimeout(timer);
      let doc;
      try { doc = JSON.parse(stdout); } catch { doc = void 0; }
      resolve({ code, doc, stderr });
    });
  });
}
function qianwenRequireAuth(result) {
  if (result.code === 2) throw new Error("千问云未登录：请在终端运行 qianwen auth login 完成授权");
  if (result.doc === void 0) throw new Error("qianwen CLI 无 JSON 输出（exit " + result.code + "）" + (result.stderr ? "：" + result.stderr.slice(0, 200) : ""));
  return result.doc;
}
function qianwenRow(label, value) {
  return { tag: "div", style: { display: "flex", justifyContent: "space-between", gap: "8px" }, children: [
    { tag: "span", text: label },
    { tag: "b", text: value }
  ] };
}
const qianwenCloudProvider = {
  id: QIANWEN_CLOUD_PROVIDER_ID,
  name: "千问云",
  timeoutMs: 45e3,
  async fetch({ provider }) {
    const balance = qianwenRequireAuth(await qianwenCli(["billing", "balance", "summary"]));
    const available = localStr(balance.availableAmount, "availableAmount");
    const currency = localStr(balance.currency, "currency");
    const wallets = [{ currency, total: available, granted: "0", toppedUp: available }];
    const notes = [];
    try {
      const coupons = await qianwenCli(["benefit", "coupon", "--status", "active"]);
      const doc = localObj(coupons.doc);
      const items = Array.isArray(doc?.items) ? doc.items : [];
      let cents = 0;
      let counted = 0;
      for (const raw of items.slice(0, 10)) {
        const item = localObj(raw);
        if (!item) continue;
        const remain = item.remainAmount;
        if (typeof remain === "string" && remain.trim() !== "" && Number.isFinite(Number(remain))) {
          cents += Math.round(Number(remain) * 100);
          counted += 1;
        } else if (typeof item.rawRemainAmount === "string" && item.rawRemainAmount.trim() !== "") {
          notes.push(qianwenRow("代金券", item.rawRemainAmount.slice(0, 40)));
        }
      }
      if (counted > 0) notes.push(qianwenRow("代金券×" + counted, "¥" + (cents / 100).toFixed(2)));
    } catch {}
    const cashView = { tag: "div", style: { display: "flex", flexDirection: "column", gap: "2px" }, children: [qianwenRow("现金余额", "¥" + available)] };
    const views = notes.length > 0 ? [{ tag: "div", style: { display: "flex", flexDirection: "column", gap: "2px" }, children: notes }, cashView] : [cashView];
    return {
      ok: true,
      provider,
      shape: views.length > 1 ? "custom" : "money",
      data: views.length > 1 ? { views } : { wallets }
    };
  }
};
function ensureQianwenCloudProvider() {
  if (resolveBalanceProvider(QIANWEN_CLOUD_PROVIDER_ID)) return;
  registerBalanceProvider(qianwenCloudProvider);
}
// 只在对应依赖确实存在时注册，缺什么就少一家，不报错。
function ensureOptionalBalanceProviders() {
  try { if (localReadable(traeBridgeConfigPath())) ensureTraeCnProvider(); } catch {}
  try { if (localReadable(qianwenCliEntry())) ensureQianwenCloudProvider(); } catch {}
}
//#endregion
`;

const anchor1 = '//#region src/host/voice/builtin-deepseek-asr.ts';
const anchor2 = '\tensureDeepseekAccountProvider();\n';
if (!src.includes(anchor1) || !src.includes(anchor2)) {
  console.error('anchors not found: upstream layout changed, patch needs manual review');
  process.exit(1);
}

mkdirSync(backupDir, { recursive: true });
const stamp = new Date().toISOString().slice(0, 10).replace(/-/g, '');
const backup = join(backupDir, `standalone.js.bak-${stamp}-${Date.now()}`);
copyFileSync(target, backup);

let out = src.replace(anchor1, REGION + anchor1);
out = out.replace(anchor2, anchor2 + '\tensureOptionalBalanceProviders();\n');
const anchor3 = 'const provider = picked !== "" ? picked : configuredBalanceProvider() || follow;';
if (out.includes(anchor3)) out = out.replace(anchor3, 'const provider = picked !== "" ? picked : configuredBalanceProvider() || codexFollowProvider() || follow;');
writeFileSync(target, out, 'utf8');
console.log('patched; backup at ' + backup);
