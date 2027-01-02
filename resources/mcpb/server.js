// TVerRec: Claudeのデスクトップアプリと、TVerRecのAI専用の窓口(MCP)をつなぐ中継
//   「AIとつなぐ」で作る配布ファイル(TVerRec.mcpb)に入れて、Claudeのデスクトップアプリの中のNode.jsで動かす
//   Claudeから標準入力に届いた要求を、TVerRecに渡し、応答を標準出力に書く。標準出力には、応答のほかには何も書かない
//   つなぐ相手はconfig.json、つながらないときの応答はoffline.jsonにある(どちらも、TVerRecが配布ファイルを作るときに入れる)
'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const readline = require('node:readline');

const load = (name) => JSON.parse(fs.readFileSync(path.join(__dirname, name), 'utf8'));
const config = load('config.json');
const versionKey = 'io.modelcontextprotocol/protocolVersion';
// Claudeは、つなぐときの要求に早く応答しないと、起動に失敗した扱いにする。TVerRecがそれまでに答えなければ、offline.jsonの応答を返す
const quickMethods = ['initialize', 'ping', 'server/discover', 'tools/list'];
const quickTimeout = 2500;
const callTimeout = 120000;

// ---------------------------------------------------------------- TVerRecが動いているPCのClaude
// 起動中のGUIを探す処理は、mcp_bridge.ps1にあるので、それを動かして、そのまま渡す
function runLocal() {
	const child = spawn(config.command, config.args, { stdio: ['pipe', 'pipe', 'pipe'], windowsHide: true });
	const fail = (text) => { process.stderr.write(`TVerRec: ${text}\n`, () => process.exit(1)); };
	child.on('error', (error) => fail(error.message));
	child.on('close', (code) => { if (code) fail(`exit code ${code}`); else process.exit(0); });
	// 書き込みの失敗は、ここでは何もしない。終わった理由は、上で伝える
	child.stdin.on('error', () => undefined);
	process.stdin.pipe(child.stdin);
	child.stdout.pipe(process.stdout);
	child.stderr.pipe(process.stderr);
}

// ---------------------------------------------------------------- ほかの端末のClaudeと、Dockerで動いているTVerRec
// 2026-07-28版では、本文と同じ内容を、ヘッダーにも付ける
function getHeaders(message) {
	const headers = { 'Content-Type': 'application/json', Accept: 'application/json, text/event-stream' };
	// Dockerで動いているTVerRecは、合言葉で確かめる
	if (config.token) headers.Authorization = `Bearer ${config.token}`;
	const version = message.params?._meta?.[versionKey];
	if (version) {
		headers['MCP-Protocol-Version'] = String(version);
		headers['Mcp-Method'] = String(message.method);
		if (message.params.name) headers['Mcp-Name'] = `=?base64?${Buffer.from(String(message.params.name), 'utf8').toString('base64')}?=`;
	}
	return headers;
}

// TVerRecにつながらないときの応答。起動に失敗した扱いにならないように、操作の一覧までは返し、操作を頼まれたら理由を伝える
function getOfflineAnswer(message, reason) {
	const offline = load('offline.json');
	const isModern = Boolean(message.params?._meta?.[versionKey]);
	const results = offline[isModern ? 'modern' : 'old'];
	if (!Object.hasOwn(results, message.method)) return { jsonrpc: '2.0', id: message.id, error: { code: -32601, message: 'Method not found' } };
	const result = results[message.method];
	const requested = message.params?.protocolVersion;
	if (message.method === 'initialize' && offline.versions.includes(requested)) result.protocolVersion = requested;
	if (message.method === 'tools/call') result.content = [{ type: 'text', text: reason || offline.reason }];
	return { jsonrpc: '2.0', id: message.id, result };
}

// TVerRecの応答を読む。要求への応答でなければ、つながらない理由だけを返す
async function readAnswer(response, id) {
	let answer = null;
	try { answer = JSON.parse(await response.text()); } catch (error) { /* TVerRecが起動していないと、Tailscaleが、JSONではない応答を返す */ }
	if (answer?.jsonrpc === '2.0' && answer.id === id) return { answer };
	// まだ許可されていないとき。直し方が、応答に書いてある
	return { reason: response.status === 403 ? answer?.error?.message : '' };
}

async function relay(message) {
	let reason = '';
	const limit = quickMethods.includes(message.method) ? quickTimeout : callTimeout;
	try {
		const response = await fetch(config.url, { method: 'POST', headers: getHeaders(message), body: JSON.stringify(message), redirect: 'error', signal: AbortSignal.timeout(limit) });
		const result = await readAnswer(response, message.id);
		if (message.id === undefined) return null;
		if (result.answer) return result.answer;
		reason = result.reason;
	} catch (error) { process.stderr.write(`TVerRec: ${error.cause?.message || error.message}\n`); }
	return message.id === undefined ? null : getOfflineAnswer(message, reason);
}

function runRemote() {
	// 時間のかかる操作の間も、次の要求を渡せるように、応答を待たずに次の行を読む
	readline.createInterface({ input: process.stdin }).on('line', async (line) => {
		let message;
		try { message = JSON.parse(line); } catch (error) { return; }
		// 応答(methodがないもの)は、こちらから要求を送らないので、届かない
		if (typeof message?.method !== 'string') return;
		const answer = await relay(message);
		if (answer) process.stdout.write(`${JSON.stringify(answer)}\n`);
	});
}

if (config.url) runRemote(); else runLocal();
