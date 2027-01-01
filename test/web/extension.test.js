// Chrome拡張機能「TVerRec Assistant」(resources/crx)のテスト
// 拡張機能の画面(popup.html)を、そのままブラウザーで開いて確かめる。Chromeの機能(chrome.～)とTVerのページは、代わりのものを差し込む
const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { chromium } = require('playwright');
const { repoRoot } = require('./helper.js');

const extensionDir = path.join(repoRoot, 'resources', 'crx', 'TVerRecAssistant');
let browser;

// 拡張機能の画面を開く。tabUrlは、操作中のタブのURL。tverは、TVerのページが公開している window.TVer の代わり(文字で渡す)
async function openPopup({ tabUrl, tver = 'undefined' }) {
	const context = await browser.newContext({ permissions: ['clipboard-read', 'clipboard-write'] });
	const page = await context.newPage();
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.addInitScript(`
		window.testCalls = { created: [], executed: [] };
		window.TVer = ${tver};
		window.chrome = {
			tabs: {
				query: async () => [{ id: 7, url: ${JSON.stringify(tabUrl)} }],
				create: (options) => { window.testCalls.created.push(options.url); },
			},
			scripting: {
				// 本物は、TVerのページの中で関数を実行する。ここでは、この画面の中で実行する
				executeScript: async (options) => { window.testCalls.executed.push({ tabId: options.target.tabId, world: options.world }); return [{ result: await options.func() }]; },
			},
		};
		window.close = () => { window.testCalls.closed = true; };
	`);
	await page.goto(pathToFileURL(path.join(extensionDir, 'html', 'popup.html')).href);
	await page.waitForFunction(() => document.getElementById('status').textContent !== '読み込み中...');
	return { page, context, errors };
}
const shownButtons = (page) => page.evaluate(() => [...document.querySelectorAll('button')].filter((button) => !button.hidden).map((button) => button.id));

before(async () => { browser = await chromium.launch(); });
after(async () => { if (browser) await browser.close(); });

test('設定ファイル(manifest.json)が読めて、指している画面とアイコンのファイルがあること', () => {
	const manifest = JSON.parse(fs.readFileSync(path.join(extensionDir, 'manifest.json'), 'utf8'));
	assert.equal(manifest.manifest_version, 3);
	assert.match(manifest.version, /^\d+\.\d+\.\d+$/);
	for (const file of [manifest.action.default_popup, ...Object.values(manifest.icons)]) assert.ok(fs.existsSync(path.join(extensionDir, file)), file);
	// TVerのページのほかには、手を出さない
	assert.deepEqual(manifest.host_permissions, ['https://tver.jp/*']);
	assert.deepEqual([...manifest.permissions].sort(), ['activeTab', 'scripting']);
});

test('画面(popup.html)が読み込むファイルが、すべてあること', () => {
	const html = fs.readFileSync(path.join(extensionDir, 'html', 'popup.html'), 'utf8');
	const files = [...html.matchAll(/(?:src|href)="([^"]+)"/g)].map((match) => match[1]);
	assert.ok(files.length >= 3);
	for (const file of files) assert.ok(fs.existsSync(path.join(extensionDir, 'html', file)), file);
});

for (const url of ['https://example.com/', 'https://tver.jp.example.com/', 'http://tver.jp/', 'https://eviltver.jp/', 'chrome://extensions/']) {
	test(`TVerではないページ(${url})では、認証情報を読まず、「TVerを開く」だけを出すこと`, async () => {
		const { page, context, errors } = await openPopup({ tabUrl: url, tver: '{ getStatus: async () => ({ login: false, platform_uid: "u", platform_token: "t" }) }' });
		assert.match(await page.textContent('#status'), /TVerのページではありません/);
		assert.deepEqual(await shownButtons(page), ['open']);
		assert.deepEqual(await page.evaluate(() => window.testCalls.executed), []);
		await page.click('#open');
		assert.deepEqual(await page.evaluate(() => window.testCalls.created), ['https://tver.jp/mypage/fav']);
		assert.deepEqual(errors, []);
		await context.close();
	});
}

test('未ログインのときは、platform_uidとplatform_tokenを表示し、設定ファイルに貼る形でコピーできること', async () => {
	const { page, context, errors } = await openPopup({ tabUrl: 'https://tver.jp/mypage/fav', tver: '{ waitForInit: async () => {}, getStatus: async () => ({ login: false, platform_uid: "uid-123", platform_token: "token-456" }) }' });
	assert.match(await page.textContent('#status'), /未ログイン/);
	assert.equal(await page.textContent('#uid'), 'platform_uid : uid-123');
	assert.equal(await page.textContent('#token'), 'platform_token : token-456');
	assert.equal(await page.textContent('#sid'), '');
	assert.deepEqual(await shownButtons(page), ['copy', 'refresh']);
	// TVerのページの中(MAIN)で読む
	assert.deepEqual(await page.evaluate(() => window.testCalls.executed), [{ tabId: 7, world: 'MAIN' }]);
	await page.click('#copy');
	await page.waitForFunction(() => document.getElementById('copy').textContent === 'コピーしました');
	// Windowsのクリップボードは、改行をCRLFにして返す
	assert.equal((await page.evaluate(() => navigator.clipboard.readText())).replace(/\r\n/g, '\n'), "$script:myPlatformUID = 'uid-123'\n$script:myPlatformToken = 'token-456'");
	assert.deepEqual(errors, []);
	await context.close();
});

test('TVer IDにログイン中は、member_sidだけを表示すること', async () => {
	const { page, context } = await openPopup({ tabUrl: 'https://tver.jp/', tver: '{ getStatus: async () => ({ login: true, session_id: "sid-789", platform_uid: "uid-123", platform_token: "token-456" }) }' });
	assert.match(await page.textContent('#status'), /ログイン中/);
	assert.equal(await page.textContent('#sid'), 'member_sid : sid-789');
	assert.equal(await page.textContent('#uid'), '');
	assert.equal(await page.textContent('#token'), '');
	await page.click('#copy');
	await page.waitForFunction(() => document.getElementById('copy').textContent === 'コピーしました');
	assert.equal(await page.evaluate(() => navigator.clipboard.readText()), "$script:myMemberSID = 'sid-789'");
	await context.close();
});

test('ログイン中で、状態にセッションIDがないときは、別の方法(getSessionID)で読むこと', async () => {
	const { page, context } = await openPopup({ tabUrl: 'https://tver.jp/', tver: '{ getStatus: async () => ({ login: true }), getSessionID: async () => "sid-from-api" }' });
	assert.equal(await page.textContent('#sid'), 'member_sid : sid-from-api');
	await context.close();
});

test('TVerのページの作りが変わって読めないときは、その旨を表示し、再取得できること', async () => {
	const { page, context, errors } = await openPopup({ tabUrl: 'https://tver.jp/' });
	assert.match(await page.textContent('#status'), /SDKが見つかりません/);
	assert.deepEqual(await shownButtons(page), ['refresh']);
	// 読めるようになってから再取得すると、表示する
	await page.evaluate(() => { window.TVer = { getStatus: async () => ({ login: false, platform_uid: 'u2', platform_token: 't2' }) }; });
	await page.click('#refresh');
	await page.waitForFunction(() => document.getElementById('uid').textContent !== '');
	assert.equal(await page.textContent('#uid'), 'platform_uid : u2');
	assert.deepEqual(errors, []);
	await context.close();
});

test('読み取りの途中で失敗したとき、認証情報がそろわないときは、値を表示しないこと', async () => {
	const failed = await openPopup({ tabUrl: 'https://tver.jp/', tver: '{ getStatus: async () => { throw new Error("boom"); } }' });
	assert.match(await failed.page.textContent('#status'), /取得に失敗しました。.*boom/);
	assert.deepEqual(await shownButtons(failed.page), ['refresh']);
	await failed.context.close();
	const partial = await openPopup({ tabUrl: 'https://tver.jp/', tver: '{ getStatus: async () => ({ login: false, platform_uid: "only-uid" }) }' });
	assert.match(await partial.page.textContent('#status'), /取得できませんでした/);
	assert.equal(await partial.page.textContent('#uid'), '');
	assert.deepEqual(await shownButtons(partial.page), ['refresh']);
	await partial.context.close();
});
