#!/usr/bin/env node
// Re-apply the 3-provider balance patch to dsh-pet's built lib/standalone.js.
// Run after any reinstall/upgrade of codex-pet: node patch-standalone-providers.mjs
// Idempotent: exits 0 with "already-patched" when the marker is present.
import { readFileSync, writeFileSync, copyFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';

const root = join(process.env.USERPROFILE, '.codex', 'integrations', 'codex-pet');
const target = join(root, 'lib', 'standalone.js');
const backupDir = join(process.env.USERPROFILE, 'Desktop', 'ALL', 'DeepSeek harness', '存档备份');
const MARKER = 'codex-local providers (migration: trae-cn + qianwen-cloud)';

const src = readFileSync(target, 'utf8');
if (src.includes(MARKER)) {
  console.log('already-patched');
  process.exit(0);
}

const REGION = `//#region ${MARKER}
// Codex 迁移补丁：lib 构建产物缺 trae-cn 路由（src 已有、tsdown 在本机构建不了），
// 以及千问云路由（经本机 qianwen CLI 的 OAuth 登录态取数，不碰 API Key）。
// 与 src/host/balance/providers/trae-cn.ts 同构；升级重装本包后重跑本脚本即可。
function localNum(value, what) {
\tconst n = Number(value);
\tif (!Number.isFinite(n)) throw new Error("dsh-pet: 余额数据非法字段 " + what);
\treturn n;
}
function localStr(value, what) {
\tif (typeof value !== "string" || value.length === 0) throw new Error("dsh-pet: 余额数据非法字段 " + what);
\treturn value;
}
function localObj(value) {
\treturn value !== null && typeof value === "object" && !Array.isArray(value) ? value : undefined;
}
// Codex 迁移补丁：余额跟随当前网关实际在用的供应商。
// 依据 codex-plus.log 里最近的 protocol_proxy.upstream_request 事件（含 relayId），
// 映射到本机余额路由；读不到日志时返回空串，回落原有跟随逻辑。
const CODEX_RELAY_BALANCE = [
\t[/trae/i, "trae-cn"],
\t[/千问|qianwen/i, "qianwen-cloud"],
\t[/deepseek/i, "deepseek-official"],
\t[/火山|volcano|ark|doubao/i, ""]
];
function codexFollowProvider() {
\ttry {
\t\tconst home = process.env.USERPROFILE || process.env.HOME || "";
\t\tconst logPath = join(home, ".codex-session-delete", "codex-plus.log");
\t\tconst fd = openSync(logPath, "r");
\t\tlet text = "";
\t\ttry {
\t\t\tconst size = fstatSync(fd).size;
\t\t\tconst start = Math.max(0, size - 262144);
\t\t\tconst buf = Buffer.alloc(size - start);
\t\t\treadSync(fd, buf, 0, buf.length, start);
\t\t\ttext = buf.toString("utf8");
\t\t} finally { closeSync(fd); }
\t\tconst lines = text.split("\\n");
\t\tfor (let i = lines.length - 1; i >= 0; i--) {
\t\t\tconst line = lines[i];
\t\t\tif (!line.includes("protocol_proxy.upstream_request")) continue;
\t\t\tlet ev;
\t\t\ttry { ev = JSON.parse(line); } catch { continue; }
\t\t\tconst relay = String(ev?.detail?.relayId ?? ev?.detail?.relayName ?? "");
\t\t\tif (!relay) continue;
\t\t\tfor (const [re, id] of CODEX_RELAY_BALANCE) if (re.test(relay)) return id;
\t\t\treturn "";
\t\t}
\t} catch {}
\treturn "";
}
const TRAE_CN_PROVIDER_ID = "trae-cn";
function traeBridgeConfigPath() {
\tconst override = process.env.TRAE_BRIDGE_HOME;
\tif (override) return join(override, "config.json");
\tconst home = process.env.USERPROFILE || process.env.HOME || "";
\treturn join(home, ".codex", "data", "trae-codex-bridge", "config.json");
}
const traeCnProvider = {
\tid: TRAE_CN_PROVIDER_ID,
\tname: "Trae CN",
\ttimeoutMs: QUERY_BUDGET_MS,
\tasync fetch({ provider }) {
\t\tconst cfg = localObj(JSON.parse(await readFile(traeBridgeConfigPath(), "utf8")));
\t\tif (!cfg) throw new Error("dsh-pet: 桥接配置不是对象");
\t\tconst port = localNum(cfg.port, "port");
\t\tconst token = localStr(cfg.token, "token");
\t\tconst host = typeof cfg.host === "string" && cfg.host.length > 0 ? cfg.host : "127.0.0.1";
\t\tconst res = await fetchWithRetry(\`http://\${host}:\${port}/v1/credits\`, token);
\t\tif (!res.ok) {
\t\t\tlet detail = "";
\t\t\ttry {
\t\t\t\tconst body = localObj(await res.json());
\t\t\t\tconst message = localObj(body?.error)?.message;
\t\t\t\tif (typeof message === "string") detail = " " + message;
\t\t\t} catch {}
\t\t\tthrow new Error("trae bridge credits HTTP " + res.status + detail);
\t\t}
\t\tconst body = localObj(await res.json());
\t\tif (!body) throw new Error("dsh-pet: trae credits 响应不是对象");
\t\tconst unit = localStr(body.unit, "unit");
\t\tconst remaining = localNum(body.remaining, "remaining");
\t\tconst total = localNum(body.total, "total");
\t\treturn {
\t\t\tok: true,
\t\t\tprovider,
\t\t\tshape: "points",
\t\t\tdata: {
\t\t\t\tunit,
\t\t\t\ttotal: String(remaining),
\t\t\t\t...total > 0 ? { full: String(total) } : {}
\t\t\t}
\t\t};
\t}
};
function ensureTraeCnProvider() {
\tif (resolveBalanceProvider(TRAE_CN_PROVIDER_ID)) return;
\tregisterBalanceProvider(traeCnProvider);
}
const QIANWEN_CLOUD_PROVIDER_ID = "qianwen-cloud";
function qianwenCliEntry() {
\tconst home = process.env.USERPROFILE || process.env.HOME || "";
\treturn join(process.env.APPDATA || join(home, "AppData", "Roaming"), "npm", "node_modules", "@qianwenai", "qianwen-cli", "dist", "bin", "qianwen.js");
}
function qianwenCli(args) {
\treturn new Promise((resolve, reject) => {
\t\tlet stdout = "";
\t\tlet stderr = "";
\t\tlet child;
\t\ttry {
\t\t\tchild = spawn(process.execPath, [qianwenCliEntry(), ...args, "--format", "json"], { windowsHide: true, stdio: ["ignore", "pipe", "pipe"] });
\t\t} catch (e) {
\t\t\treject(e instanceof Error ? e : new Error(String(e)));
\t\t\treturn;
\t\t}
\t\tconst timer = setTimeout(() => {
\t\t\tchild.kill();
\t\t\treject(new Error("qianwen CLI 超时（15 秒）"));
\t\t}, 15e3);
\t\ttimer.unref();
\t\tchild.stdout.on("data", (d) => { stdout += d; });
\t\tchild.stderr.on("data", (d) => { stderr += d; });
\t\tchild.on("error", (e) => { clearTimeout(timer); reject(e); });
\t\tchild.on("close", (code) => {
\t\t\tclearTimeout(timer);
\t\t\tlet doc;
\t\t\ttry { doc = JSON.parse(stdout); } catch { doc = undefined; }
\t\t\tresolve({ code, doc, stderr });
\t\t});
\t});
}
function qianwenRequireAuth(result) {
\tif (result.code === 2) throw new Error("千问云未登录：请在终端运行 qianwen auth login 完成授权");
\tif (result.doc === undefined) throw new Error("qianwen CLI 无 JSON 输出（exit " + result.code + "）" + (result.stderr ? "：" + result.stderr.slice(0, 200) : ""));
\treturn result.doc;
}
function qianwenRow(label, value) {
\treturn { tag: "div", style: { display: "flex", justifyContent: "space-between", gap: "8px" }, children: [
\t\t{ tag: "span", text: label },
\t\t{ tag: "b", text: value }
\t] };
}
const qianwenCloudProvider = {
\tid: QIANWEN_CLOUD_PROVIDER_ID,
\tname: "千问云",
\ttimeoutMs: 45e3,
\tasync fetch({ provider }) {
\t\t// 现金余额：官方契约 {availableAmount: "0.07", currency: "CNY"}
\t\tconst balance = qianwenRequireAuth(await qianwenCli(["billing", "balance", "summary"]));
\t\tconst available = localStr(balance.availableAmount, "availableAmount");
\t\tconst currency = localStr(balance.currency, "currency");
\t\tconst wallets = [{ currency, total: available, granted: "0", toppedUp: available }];
\t\t// 代金券（学生券在此）：金额缺失时按 raw 文本展示，不伪造 0。
\t\tconst notes = [];
\t\ttry {
\t\t\tconst coupons = await qianwenCli(["benefit", "coupon", "--status", "active"]);
\t\t\tconst doc = localObj(coupons.doc);
\t\t\tconst items = Array.isArray(doc?.items) ? doc.items : [];
\t\t\tlet cents = 0;
\t\t\tlet counted = 0;
\t\t\tfor (const raw of items.slice(0, 10)) {
\t\t\t\tconst item = localObj(raw);
\t\t\t\tif (!item) continue;
\t\t\t\tconst remain = item.remainAmount;
\t\t\t\tif (typeof remain === "string" && remain.trim() !== "" && Number.isFinite(Number(remain))) {
\t\t\t\t\tcents += Math.round(Number(remain) * 100);
\t\t\t\t\tcounted += 1;
\t\t\t\t} else if (typeof item.rawRemainAmount === "string" && item.rawRemainAmount.trim() !== "") {
\t\t\t\t\tnotes.push(qianwenRow("代金券", item.rawRemainAmount.slice(0, 40)));
\t\t\t\t}
\t\t\t}
\t\t\tif (counted > 0) notes.push(qianwenRow("代金券×" + counted, "¥" + (cents / 100).toFixed(2)));
\t\t} catch {
\t\t\t// 代金券查询失败不影响现金余额展示；现金是主口径。
\t\t}
\t\tconst cashView = { tag: "div", style: { display: "flex", flexDirection: "column", gap: "2px" }, children: [qianwenRow("现金余额", "¥" + available)] };
\t\tconst views = notes.length > 0 ? [{ tag: "div", style: { display: "flex", flexDirection: "column", gap: "2px" }, children: notes }, cashView] : [cashView];
\t\treturn {
\t\t\tok: true,
\t\t\tprovider,
\t\t\tshape: views.length > 1 ? "custom" : "money",
\t\t\tdata: views.length > 1 ? { views } : { wallets }
\t\t};
\t}
};
function ensureQianwenCloudProvider() {
\tif (resolveBalanceProvider(QIANWEN_CLOUD_PROVIDER_ID)) return;
\tregisterBalanceProvider(qianwenCloudProvider);
}
//#endregion
`;

// Anchor 1: insert the region right before the DeepSeek ASR region.
const anchor1 = '//#region src/host/voice/builtin-deepseek-asr.ts';
// Anchor 2: register both providers next to the built-in ensure calls.
const anchor2 = '\tensureDeepseekAccountProvider();\n';
if (!src.includes(anchor1) || !src.includes(anchor2)) {
  console.error('anchors not found: upstream layout changed, patch needs manual review');
  process.exit(1);
}

const stamp = new Date().toISOString().slice(0, 10).replace(/-/g, '');
const backup = join(backupDir, `codex-pet-standalone.js.bak-repatch-${stamp}-${Date.now()}`);
if (existsSync(backupDir)) copyFileSync(target, backup);

let out = src.replace(anchor1, REGION + anchor1);
out = out.replace(anchor2, anchor2 + '\tensureTraeCnProvider();\n\tensureQianwenCloudProvider();\n');
const anchor3 = 'const provider = picked !== \"\" ? picked : configuredBalanceProvider() || follow;';
if (out.includes(anchor3)) out = out.replace(anchor3, 'const provider = picked !== \"\" ? picked : configuredBalanceProvider() || codexFollowProvider() || follow;');
writeFileSync(target, out, 'utf8');
console.log('patched; backup at ' + backup);
