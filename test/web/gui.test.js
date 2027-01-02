// ブラウザー版GUIの画面(resources/web)のテスト
// 本物のTVerRecを仮のフォルダで起動し、ブラウザーで主な操作を確かめる。TVerやGitHubとは通信しない
const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { chromium } = require('playwright');
const { copyApp, prepareApp, startGui } = require('./helper.js');

const notice = (id, level, title, more = {}) => ({ id, level, title: { ja: title, en: title }, body: { ja: '', en: '' }, url: '', from: '', until: '', minVersion: '', maxVersion: '', os: [], ...more });
const UPDATE_TITLE = () => `新しい版TVerRec 99.0.0 が公開されています(今の版は ${fs.readFileSync(path.join(root, 'VERSION'), 'utf8').trim()})`;
let root;
let gui;
let browser;
const pageErrors = [];

// 画面を開く。初期設定の案内が出たら、閉じて、メイン画面にする
async function openPage({ viewport = { width: 1280, height: 854 }, context = null } = {}) {
	const owner = context || await browser.newContext({ viewport, locale: 'ja-JP' });
	const page = await owner.newPage();
	page.setDefaultTimeout(20000);
	page.on('pageerror', (error) => pageErrors.push(error.message));
	await page.goto(gui.url);
	await page.waitForFunction(() => document.querySelector('[data-job=btnBulk] .job-name').textContent.length > 0);
	await page.waitForFunction(() => !document.getElementById('viewMain').hidden || !document.getElementById('viewWizard').hidden);
	if (await page.isVisible('#viewWizard')) await page.click('#wizLater');
	await page.waitForSelector('#viewMain:not([hidden])');
	return page;
}

// 画面を閉じる。途中の応答の書き換え(route)が残っていると、閉じたあとの読み取りが失敗して、テスト全体が失敗になるので、先に外す
async function closeContext(context) {
	for (const target of [...context.pages(), context]) await target.unrouteAll({ behavior: 'ignoreErrors' });
	await context.close();
}

before(async () => {
	root = copyApp();
	prepareApp(root, {
		notices: [
			notice('test-critical', 'critical', 'TVerの変更で、ダウンロードできなくなっています', { body: { ja: '対応した版を準備しています。', en: '' }, url: 'https://github.com/dongaba/TVerRec/issues' }),
			notice('test-info', 'info', '別のお知らせ'),
			notice('test-old-version', 'warning', '古い版だけのお知らせ', { maxVersion: '0.0.1' }),
		],
		updateTag: 'v99.0.0',
	});
	gui = await startGui(root, 18765 + Math.floor(Math.random() * 1000));
	browser = await chromium.launch();
});

after(async () => {
	if (browser) await browser.close();
	if (gui) await gui.stop();
});

test('メイン画面に、版と処理のボタンを、日本語で表示すること', async () => {
	const page = await openPage();
	const version = fs.readFileSync(path.join(root, 'VERSION'), 'utf8').trim();
	assert.match(await page.textContent('#lblVersion'), new RegExp(version.replace(/\./g, '\\.')));
	assert.equal(await page.textContent('[data-job=btnLoop] .job-name'), 'ループ実行');
	assert.equal(await page.locator('#controls [data-job]').count(), 9);
	// 文言を受け取れなかったときは、キーの名前がそのまま出る
	const texts = await page.locator('#controls .job-desc, .top-nav .btn').allTextContents();
	for (const text of texts) assert.doesNotMatch(text, /^(Web|btn|lbl)[A-Z]/);
	await closeContext(page.context());
});

test('運営からのお知らせを、重要なものから順に表示し、閉じると、開き直しても出ないこと', async () => {
	const page = await openPage();
	await page.waitForSelector('#notices:not([hidden]) .news');
	assert.deepEqual(await page.locator('.news-title').allTextContents(), ['緊急TVerの変更で、ダウンロードできなくなっています', '情報別のお知らせ', UPDATE_TITLE()]);
	assert.equal(await page.textContent('.news-critical .news-body'), '対応した版を準備しています。');
	const link = page.locator('.news-critical .news-link');
	assert.equal(await link.getAttribute('href'), 'https://github.com/dongaba/TVerRec/issues');
	assert.equal(await link.getAttribute('rel'), 'noopener noreferrer');
	await page.click('.news-critical button');
	await page.waitForFunction(() => document.querySelectorAll('.news').length === 2);
	await page.reload();
	await page.waitForSelector('#notices:not([hidden]) .news');
	assert.deepEqual(await page.locator('.news-title').allTextContents(), ['情報別のお知らせ', UPDATE_TITLE()]);
	const saved = JSON.parse(fs.readFileSync(path.join(root, 'db', 'notice.json'), 'utf8'));
	assert.deepEqual(saved.dismissed, ['test-critical']);
	await closeContext(page.context());
});

test('新しい版のお知らせに、更新の方法とリンクを表示し、閉じると、開き直しても出ないこと', async () => {
	const page = await openPage();
	await page.waitForSelector('.news-update');
	assert.match(await page.textContent('.news-update .news-body'), /「終了」.*update_tverrec/);
	assert.equal(await page.getAttribute('.news-update .news-link', 'href'), 'https://github.com/dongaba/TVerRec/releases/tag/v99.0.0');
	await page.click('.news-update button');
	await page.waitForFunction(() => !document.querySelector('.news-update'));
	await page.reload();
	await page.waitForSelector('#notices:not([hidden]) .news');
	assert.equal(await page.locator('.news-update').count(), 0);
	await closeContext(page.context());
});

test('お知らせの文は、文字として表示し、タグとして解釈しないこと', async () => {
	const context = await browser.newContext({ viewport: { width: 1280, height: 854 }, locale: 'ja-JP' });
	// 画面に届く前の状態を書き換えて、タグを含むお知らせを返す
	await context.route('**/api/state*', async (route) => {
		const response = await route.fetch();
		const data = await response.json();
		data.notices = [{ id: 'x', level: 'warning', title: '<img src=x onerror="window.hacked=1">題名', body: '<b>本文</b>', url: 'javascript:alert(1)' }];
		await route.fulfill({ response, json: data });
	});
	const page = await openPage({ context });
	await page.waitForSelector('.news');
	assert.equal(await page.locator('.news img, .news b').count(), 0);
	assert.equal(await page.locator('.news-link').count(), 0);
	assert.equal(await page.evaluate(() => window.hacked), undefined);
	assert.match(await page.textContent('.news-title'), /<img src=x/);
	await closeContext(context);
});

test('ダウンロードの失敗が続いたときの案内に、ボタンを出し、押すと、その操作をすること', async () => {
	const page = await openPage();
	const sent = [];
	await page.route('**/api/ytdl', (route) => { sent.push(route.request().postDataJSON()); return route.fulfill({ json: { ok: true, message: '切り替えました' } }); });
	await page.route('**/api/state*', async (route) => {
		const response = await route.fetch();
		const notices = [{ id: 'download-failure', level: 'warning', title: '5本続けて失敗', body: '本文', url: '', actions: [{ name: 'update', label: '更新する' }, { name: 'nightly', label: '開発版に切り替える' }] }];
		await route.fulfill({ response, json: { ...await response.json(), notices: sent.length ? [] : notices } });
	});
	await page.evaluate(() => refresh());
	await page.waitForSelector('.news-actions');
	assert.deepEqual(await page.locator('.news-actions button').allTextContents(), ['更新する', '開発版に切り替える']);
	await page.click('.news-actions button >> nth=1');
	await page.waitForFunction(() => document.body.textContent.includes('切り替えました') && !document.querySelector('.news-actions'));
	assert.deepEqual(sent, [{ name: 'nightly' }]);
	await closeContext(page.context());
});

test('新しく入れた人には、基本の操作だけを見せ、広げると覚えておくこと', async () => {
	const page = await openPage();
	const jobs = () => page.locator('[data-job]:visible').evaluateAll((nodes) => nodes.map((node) => node.dataset.job));
	// 前から使っている人の画面は、これまでと同じ
	assert.equal((await jobs()).length, 9);
	assert.equal(await page.isVisible('#moreFold'), false);
	assert.equal(await page.isVisible('#linkFold'), false);
	assert.equal(await page.locator('.links .btn:visible').count(), 8);
	// 保存するフォルダを決めていない状態で開く
	const isNew = async (route) => { const response = await route.fetch(); await route.fulfill({ response, json: { ...await response.json(), needSetting: true } }); };
	await page.route('**/api/init', isNew);
	await page.reload();
	await page.waitForSelector('#viewWizard:not([hidden])');
	await page.unroute('**/api/init', isNew);
	await page.reload();
	await page.waitForSelector('#moreFold');
	assert.deepEqual(await jobs(), ['btnLoop', 'btnSingle', 'btnBulk']);
	assert.deepEqual(await page.locator('.links .btn:visible').evaluateAll((nodes) => nodes.map((node) => node.id)), ['btnKeywordOpen']);
	assert.equal(await page.getAttribute('#moreFold', 'aria-expanded'), 'false');
	// ほかの端末などから始めた、たたんだ中の処理は、実行している間だけ見せる
	await page.evaluate(() => showRunning('btnMove'));
	assert.deepEqual(await jobs(), ['btnLoop', 'btnSingle', 'btnBulk', 'btnMove']);
	await page.evaluate(() => showRunning(''));
	await page.click('#linkFold');
	assert.equal(await page.locator('.links .btn:visible').count(), 8);
	await page.click('#moreFold');
	assert.equal((await jobs()).length, 9);
	await page.reload();
	await page.waitForSelector('#moreFold[aria-expanded=true]');
	assert.equal((await jobs()).length, 9);
	await page.click('#moreFold');
	assert.deepEqual(await jobs(), ['btnLoop', 'btnSingle', 'btnBulk']);
	await closeContext(page.context());
});

test('「AIからの提案」のボタンは、メニューの中でも、色のついたボタンとして見えること', async () => {
	const page = await openPage();
	await page.route('**/api/state*', async (route) => {
		const response = await route.fetch();
		await route.fulfill({ response, json: { ...await response.json(), proposals: 1 } });
	});
	await page.evaluate(() => refresh());
	await page.waitForSelector('#btnProposal:not([hidden])');
	// 白い文字なので、背景が透明だと、明るい配色では読めない
	const style = await page.$eval('#btnProposal', (button) => { const css = getComputedStyle(button); return { background: css.backgroundColor, color: css.color }; });
	assert.notEqual(style.background, 'rgba(0, 0, 0, 0)');
	assert.notEqual(style.background, style.color);
	await closeContext(page.context());
});

test('ダウンロード中は、速度の合計と本数を状態の帯に、番組ごとの速度をプロセスの一覧に表示すること', async () => {
	const page = await openPage();
	let speed = { bps: 82400000, count: 2 };
	await page.route('**/api/state*', async (route) => {
		const response = await route.fetch();
		await route.fulfill({ response, json: { ...await response.json(), speed } });
	});
	await page.route('**/api/processes', (route) => route.fulfill({ json: { id: 1, processes: [
		{ id: 2, parent: 0, name: 'yt-dlp', target: '番組A.mp4', seconds: 5, own: true, bps: 4740000 },
		{ id: 3, parent: 0, name: 'yt-dlp', target: '番組B.mp4', seconds: 5, own: true, bps: null },
	] } }));
	await page.evaluate(() => refresh());
	assert.equal(await page.textContent('#speedValue'), '82 Mbps');
	assert.equal(await page.textContent('#speedCount'), '2本をダウンロード中');
	await page.click('#processPanel summary');
	await page.waitForSelector('.process-speed');
	assert.deepEqual(await page.locator('.process-speed').allTextContents(), ['4.7 Mbps']);
	speed = null;
	await page.evaluate(() => refresh());
	assert.equal(await page.isVisible('#speed'), false);
	await closeContext(page.context());
});

test('左のメニューをたたむと、アイコンだけになり、開き直しても、たたんだままであること', async () => {
	const page = await openPage();
	const width = () => page.evaluate(() => document.getElementById('controls').getBoundingClientRect().width);
	const before = await width();
	await page.click('#menuFold');
	assert.equal(await page.getAttribute('#menuFold', 'aria-expanded'), 'false');
	assert.ok(await width() < before / 3);
	await page.reload();
	await page.waitForFunction(() => document.getElementById('viewMain').classList.contains('is-compact'));
	await page.click('#menuFold');
	assert.equal(await page.getAttribute('#menuFold', 'aria-expanded'), 'true');
	await closeContext(page.context());
});

test('iPadの縦向きの幅でも、メニューをたためて、実行ログが上に来ること', async () => {
	const page = await openPage({ viewport: { width: 820, height: 1180 } });
	assert.ok(await page.isVisible('#menuFold'));
	const box = (selector) => page.evaluate((target) => { const rect = document.querySelector(target).getBoundingClientRect(); return { top: rect.top + window.scrollY, height: rect.height }; }, selector);
	const open = await box('#controls');
	const logOpen = await box('.log-panel');
	await page.click('#menuFold');
	const folded = await box('#controls');
	const logFolded = await box('.log-panel');
	assert.ok(folded.height < open.height / 3, `たたんだメニューの高さ ${folded.height} / ${open.height}`);
	assert.ok(logFolded.top < logOpen.top - 300);
	// たたんでも、すべての処理のボタンを押せる
	assert.equal(await page.locator('#controls [data-job]:visible').count(), 9);
	await page.click('#menuFold');
	await closeContext(page.context());
});

test('スマートフォンの幅では、上のメニューを右上のボタンにまとめ、処理とクイックリンクを見出しの1行にたためること', async () => {
	const page = await openPage({ viewport: { width: 390, height: 760 } });
	const height = (selector) => page.evaluate((target) => document.querySelector(target).getBoundingClientRect().height, selector);
	assert.ok(await height('.brand') < 110);
	for (const id of ['#btnMain', '#btnVideo', '#btnStats', '#navToggle']) assert.ok(await page.isVisible(id), id);
	for (const id of ['#btnWiki', '#btnSetting', '#themeSwitch']) assert.equal(await page.isVisible(id), false, id);
	// 開いて、配色を変えても、開いたまま。Escapeか、外を押すと閉じる
	await page.click('#navToggle');
	assert.equal(await page.getAttribute('#navToggle', 'aria-expanded'), 'true');
	await page.click('[data-theme-choice=dark]');
	assert.ok(await page.isVisible('#btnSetting'));
	await page.keyboard.press('Escape');
	assert.equal(await page.isVisible('#btnSetting'), false);
	await page.click('#navToggle');
	await page.mouse.click(4, 400);
	assert.equal(await page.isVisible('#btnSetting'), false);
	// 返事を待つものがあるときは、ボタンに印を付ける
	const mark = () => page.evaluate(() => getComputedStyle(document.getElementById('navToggle'), '::after').content);
	assert.equal(await mark(), 'none');
	await page.evaluate(() => { state.stopped = true; showProposalCount(1); });
	assert.equal(await mark(), '""');
	// 処理とクイックリンクは、名前を見出しに出し、たたむと見出しだけになる
	assert.equal(await page.textContent('#menuFold'), '処理とクイックリンク');
	assert.equal(await page.locator('#controls .job:visible').count(), 9);
	assert.ok(await height('#controls') < 320);
	assert.equal(await page.evaluate(() => [...document.querySelectorAll('.job')].filter((job) => job.scrollWidth > job.clientWidth).length), 0);
	// クイックリンクは、初めはたたんであり、開くと、開き直しても残る
	assert.equal(await page.locator('.links .btn:visible').count(), 0);
	await page.click('#linkFold');
	assert.equal(await page.locator('.links .btn:visible').count(), 8);
	assert.equal(await page.evaluate(() => localStorage.getItem('tverrec.links')), 'open');
	await page.click('#menuFold');
	assert.ok(await height('#controls') < 60);
	assert.equal(await page.locator('#controls .group .btn:visible').count(), 0);
	assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), 390);
	await page.click('#navToggle');
	await page.click('#btnSetting');
	await page.waitForSelector('#viewSetting:not([hidden])');
	assert.equal(await page.isVisible('#btnWiki'), false);
	// 幅を広げると、これまでの並びに戻る
	await page.setViewportSize({ width: 1280, height: 854 });
	assert.ok(await page.isVisible('#btnWiki'));
	assert.equal(await page.isVisible('#navToggle'), false);
	assert.equal(await page.isVisible('#linkFold'), false);
	// 幅が変わった知らせは、少し遅れて届く
	await page.waitForFunction(() => document.querySelector('.brand').lastElementChild.id === 'themeSwitch');
	await closeContext(page.context());
});

test('スマートフォンの幅では、実行中の状態を、処理の名前と件数だけにたためること', async () => {
	const page = await openPage({ viewport: { width: 390, height: 760 } });
	assert.equal(await page.isVisible('#statusFold'), false);	// 待機中は、たたむものがない
	await page.route('**/api/state*', async (route) => {
		const response = await route.fetch();
		await route.fulfill({ response, json: { ...await response.json(), running: 'btnLoop', status: 'ループ処理を実行中 ...', statusKind: 'running', progress: { text: '検証中', count: '82/220', rate: 0.37 }, speed: { bps: 82000000, count: 2 } } });
	});
	await page.evaluate(() => refresh());
	assert.ok(await page.isVisible('#btnKillAll'));
	await page.click('#statusFold');
	assert.equal(await page.getAttribute('#statusFold', 'aria-expanded'), 'false');
	assert.ok(await page.evaluate(() => document.getElementById('statusRow').getBoundingClientRect().height) < 70);
	assert.equal(await page.textContent('#statusCount'), '82/220');
	for (const id of ['#lblStatus', '#statusCount', '#workProgressBar']) assert.ok(await page.isVisible(id), id);
	for (const id of ['#workProgressText', '#speed', '#btnKillAll']) assert.equal(await page.isVisible(id), false, id);
	// 開き直しても、たたんだまま。広い画面では、たたまない
	await page.reload();
	await page.waitForFunction(() => document.getElementById('statusRow').dataset.kind === 'running');
	assert.equal(await page.isVisible('#btnKillAll'), false);
	await page.setViewportSize({ width: 1280, height: 854 });
	assert.ok(await page.isVisible('#btnKillAll'));
	assert.equal(await page.isVisible('#statusFold'), false);
	await closeContext(page.context());
});

test('裏の処理を待つ間は、押したボタンと案内に、動いている印を出し、終わると消すこと', async () => {
	const page = await openPage();
	const busy = () => page.locator('.is-busy:visible').evaluateAll((items) => items.map((item) => item.id));
	let release;
	const hold = async (route) => { await new Promise((resolve) => { release = resolve; }); await route.continue(); };
	// 返事が遅いときだけ、押したボタンに出す
	await page.route('**/api/settings', hold);
	await page.click('#btnSetting');
	assert.deepEqual(await busy(), []);
	await page.waitForSelector('#btnSetting.is-busy');
	release();
	await page.waitForSelector('#viewSetting:not([hidden])');
	assert.equal(await page.locator('#btnSetting.is-busy').count(), 0);
	await page.click('#btnCancel');
	// 統計は、集計の案内と、中身の仮の枠に出す。タブには出さない
	await page.route('**/api/stats*', hold);
	await page.click('#btnStats');
	await page.waitForTimeout(400);
	assert.deepEqual(await busy(), ['statsNote', 'statsBody']);
	release();
	await page.waitForFunction(() => document.getElementById('statsBody').childElementCount > 0);
	assert.deepEqual(await busy(), []);
	// 失敗したときも、消える
	await page.unroute('**/api/stats*');
	await page.route('**/api/stats*', (route) => route.abort());
	await page.click('#statsPeriod [data-period=all]');
	await page.waitForFunction(() => !document.querySelector('#statsBody.is-busy'));
	await closeContext(page.context());
});

test('配色を切り替えられること', async () => {
	const page = await openPage();
	// アイコンだけを表示し、名前は、マウスを乗せたときの説明と、読み上げ用の名前で伝える
	const buttons = await page.$$eval('[data-theme-choice]', (nodes) => nodes.map((node) => [node.title, node.getAttribute('aria-label'), node.textContent, node.querySelector('use').getAttribute('href')]));
	assert.deepEqual(buttons, [['OSに合わせる', 'OSに合わせる', '', '#i-display'], ['ライト', 'ライト', '', '#i-sun'], ['ダーク', 'ダーク', '', '#i-moon']]);
	await page.click('[data-theme-choice=dark]');
	assert.equal(await page.evaluate(() => document.documentElement.dataset.theme), 'dark');
	await page.click('[data-theme-choice=light]');
	assert.equal(await page.evaluate(() => document.documentElement.dataset.theme), 'light');
	await closeContext(page.context());
});

test('設定画面で変えた値を、user_setting.ps1に保存すること', async () => {
	const page = await openPage();
	await page.click('#btnSetting');
	await page.waitForFunction(() => document.querySelectorAll('#settingItems .item').length > 0);
	// 項目のある分類(タブ)を開く
	const tab = await page.evaluate(() => document.querySelector('[data-setting=loopIntervalMin]').closest('section').dataset.tab);
	await page.click(`#settingTabs [data-tab="${tab}"]`);
	const input = page.locator('[data-setting=loopIntervalMin]');
	assert.equal(await input.inputValue(), '60');
	await input.fill('120');
	await page.click('#btnSave');
	await page.waitForSelector('#viewMain:not([hidden])');
	const setting = fs.readFileSync(path.join(root, 'conf', 'user_setting.ps1'), 'utf8');
	assert.match(setting, /\$script:loopIntervalMin = 120/);
	// 秒で書かれた以前の行は、残さない
	assert.doesNotMatch(setting, /loopCycle/);
	// ほかの行は、そのまま残す
	assert.match(setting, /\$script:disableUpdateFfmpeg = \$true/);
	await closeContext(page.context());
});

test('表示している分類の説明を、まとめて開いたり、たたんだりできること', async () => {
	const page = await openPage();
	await page.click('#btnSetting');
	await page.waitForFunction(() => document.querySelectorAll('#settingItems .item').length > 0);
	await page.click('#settingTabs [data-tab="tabYtdlFfmpeg"]');
	const count = () => page.evaluate(() => {
		const heads = [...document.querySelectorAll('#settingItems .item-label')];
		const shown = heads.filter((head) => !head.closest('section').hidden);
		const open = (list) => list.filter((head) => head.getAttribute('aria-expanded') === 'true' && !document.getElementById(head.getAttribute('aria-controls')).hidden).length;
		return { all: shown.length, open: open(shown), others: open(heads) - open(shown) };
	});
	const { all } = await count();
	assert.ok(all > 5);
	await page.click('#helpExpand');
	assert.deepEqual(await count(), { all, open: all, others: 0 });
	// 選択肢の説明は箇条書きにし、くわしい説明のある項目には、Wikiへのリンクを付ける
	assert.equal(await page.locator('#help-windowShowStyle li').count(), 4);
	assert.match(await page.locator('#help-ffmpegDecodeOption a').getAttribute('href'), /^https:\/\/github\.com\/dongaba\/TVerRec\/wiki\/youtube-dl%[0-9A-F%]+ffmpeg%[0-9A-F%]+#ffmpeg/);
	// 1つだけたたんだあとでも、まとめてたためる
	await page.click('#label-windowShowStyle');
	assert.equal((await count()).open, all - 1);
	await page.click('#helpCollapse');
	assert.deepEqual(await count(), { all, open: 0, others: 0 });
	await closeContext(page.context());
});

test('設定画面のボタンで、起動用のアイコンを作れること', async () => {
	const page = await openPage();
	// 本物のデスクトップなどに作らないように、返事だけを差し替える
	let exists = false;
	let fails = true;
	await page.route('**/api/launcher', (route) => {
		if (route.request().method() === 'POST') {
			if (fails) { fails = false; return route.fulfill({ status: 500, json: { error: 'アイコンを作れませんでした: 理由' } }); }
			exists = true;
		}
		return route.fulfill({ json: { path: '/home/me/TVerRec', exists } });
	});
	const open = async (os) => { await page.evaluate((name) => { state.launcherOs = name; }, os); await page.click('#btnSetting'); await page.waitForSelector('#settingItems .item'); };
	// ほかの端末やコンテナでは、項目を出さない
	await open('');
	assert.equal(await page.locator('#launcherCreate').count(), 0);
	await page.click('#btnCancel');
	await open('macos');
	assert.equal(await page.textContent('#launcherCreate'), 'アイコンを作る');
	await page.click('#label-launcher');
	assert.match(await page.textContent('#help-launcher'), /ホームフォルダの「アプリケーション」/);
	await page.click('#launcherCreate');
	await page.waitForFunction(() => /理由/.test(document.getElementById('launcherStatus').textContent));
	await page.click('#launcherCreate');
	await page.waitForFunction(() => /作りました: \/home\/me\/TVerRec/.test(document.getElementById('launcherStatus').textContent));
	assert.equal(await page.textContent('#launcherCreate'), 'アイコンを作り直す');
	await closeContext(page.context());
});

test('本編ではない番組の種類を、チェックで選んで保存でき、判定する言葉も見えること', async () => {
	const page = await openPage();
	await page.click('#btnSetting');
	await page.waitForFunction(() => document.querySelectorAll('#settingItems .item').length > 0);
	const tab = await page.evaluate(() => document.querySelector('[data-setting=skipNonMainEpisode]').closest('section').dataset.tab);
	await page.click(`#settingTabs [data-tab="${tab}"]`);
	const field = page.locator('.field.is-checks', { has: page.locator('[data-setting=skipNonMainEpisode]') });
	assert.equal(await field.locator('input[type=checkbox]').count(), 7);
	assert.equal(await field.locator('input[type=checkbox]:checked').count(), 0);
	// 種類ごとに、どの言葉で判定するかを見せる
	assert.match(await field.locator('label', { hasText: '解説放送' }).first().innerText(), /解説放送、解説放送版、解説放送付き/);
	await field.locator('input[value=sign]').check();
	await field.locator('input[value=trailer]').check();
	await page.click('#btnSave');
	await page.waitForSelector('#viewMain:not([hidden])');
	assert.match(fs.readFileSync(path.join(root, 'conf', 'user_setting.ps1'), 'utf8'), /\$script:skipNonMainEpisode = 'trailer,sign'/);
	// 開き直すと、選んだものにチェックが付いている
	await page.click('#btnSetting');
	await page.waitForFunction(() => document.querySelectorAll('#settingItems .item').length > 0);
	assert.deepEqual(await page.evaluate(() => [...document.querySelectorAll('.field.is-checks input:checked')].map((box) => box.value)), ['trailer', 'sign']);
	await closeContext(page.context());
});

test('起動時に自動で始めるPCとして、このPCを設定画面で選んで保存でき、外せること', async () => {
	const settingFile = path.join(root, 'conf', 'user_setting.ps1');
	const before = fs.readFileSync(settingFile, 'utf8');
	const page = await openPage();
	const open = async () => {
		await page.click('#btnSetting');
		await page.waitForFunction(() => document.querySelectorAll('#settingItems .item').length > 0);
		await page.click('#settingTabs [data-tab=tabOperation]');
		return page.locator('.field.is-checks', { has: page.locator('[data-setting=guiStartLoop]') });
	};
	const save = async () => { await page.click('#btnSave'); await page.waitForSelector('#viewMain:not([hidden])'); };
	let field = await open();
	assert.equal(await field.locator('input[type=checkbox]').count(), 1);
	assert.match(await field.locator('label').innerText(), /^このPC \(.+\)/);
	const name = await field.locator('input[type=checkbox]').getAttribute('value');
	await field.locator('input[type=checkbox]').check();
	await save();
	assert.ok(fs.readFileSync(settingFile, 'utf8').includes(`$script:guiStartLoop = '${name}'`));
	field = await open();
	assert.equal(await field.locator('input[type=checkbox]').isChecked(), true);
	await field.locator('input[type=checkbox]').uncheck();
	await save();
	assert.ok(!fs.readFileSync(settingFile, 'utf8').includes('guiStartLoop'));
	fs.writeFileSync(settingFile, before);
	await closeContext(page.context());
});

test('「困ったときは」から、診断の結果・設定・最近のログをまとめた内容を表示し、認証情報を載せないこと', async () => {
	const page = await openPage();
	await page.click('#btnSupport');
	await page.waitForSelector('#viewWizard:not([hidden])');
	await page.waitForSelector('#diagReportBox:not([hidden])', { timeout: 90000 });
	assert.equal(await page.evaluate(() => document.getElementById('diagReportBox').open), true);
	const report = await page.inputValue('#diagReport');
	assert.match(report, /^TVerRec \d+\.\d+\.\d+/);
	assert.match(report, /--- Settings \(user_setting\.ps1\) ---/);
	assert.match(report, /disableUpdateFfmpeg = \$true/);
	// フォルダの場所は伏せる
	assert.match(report, /downloadBaseDir = <hidden>/);
	assert.ok(!report.includes(root), 'TVerRecのフォルダの場所が残っています');
	// 報告先への案内と、ファイルに保存するボタンがある
	assert.equal(await page.isVisible('#diagSave'), true);
	assert.match(await page.getAttribute('.diag-links a', 'href'), /^https:\/\/github\.com\/dongaba\/TVerRec\/issues$/);
	await closeContext(page.context());
});

test('除外リストを画面で編集して、保存できること', async () => {
	const page = await openPage();
	await page.click('[data-file=btnIgnoreOpen]');
	await page.waitForSelector('#dlgFile[open]');
	const text = await page.inputValue('#fileText');
	await page.fill('#fileText', `${text}テストで足した番組\n`);
	await page.click('#fileSave');
	await page.waitForSelector('#dlgFile', { state: 'hidden' });
	assert.match(fs.readFileSync(path.join(root, 'conf', 'ignore.conf'), 'utf8'), /テストで足した番組\n$/);
	await closeContext(page.context());
});

test('ダウンロードリストと履歴を、表で表示し、リストの番組を対象から外して保存できること', async () => {
	// 引用符の中のコンマ、2つ重ねた引用符、対象外の行(先頭の#)
	const list = [
		'episodeID,episodePageURL,seriesName,episodeName',
		'"epsample01","https://tver.jp/episodes/epsample01","架空の刑事","第1話 はじまり, そして朝"',
		'"#epsample02","https://tver.jp/episodes/epsample02","架空の刑事","第2話 ""手紙"""',
		'',
	].join('\n');
	fs.writeFileSync(path.join(root, 'db', 'list.csv'), list);
	fs.writeFileSync(path.join(root, 'db', 'history.csv'), '"videoPage","videoSeries","videoTitle","downloadDate"\n"https://tver.jp/episodes/epsample03","海辺の食堂","第3話","2027-01-01 00:00:00"\n');
	const page = await openPage();
	await page.click('[data-table=btnListOpen]');
	await page.waitForSelector('#dlgTable[open] tbody tr');
	assert.equal(await page.locator('#tableGrid tbody tr').count(), 2);
	const text = await page.textContent('#tableGrid tbody');
	assert.match(text, /第1話 はじまり, そして朝/);
	assert.match(text, /第2話 "手紙"/);
	await page.fill('#tableFilter', 'はじまり');
	await page.waitForFunction(() => document.querySelectorAll('#tableGrid tbody tr').length === 1);
	await page.click('[data-bulk=off]');
	await page.click('#tableSave');
	await page.waitForSelector('#dlgTable', { state: 'hidden' });
	assert.equal(fs.readFileSync(path.join(root, 'db', 'list.csv'), 'utf8').replace(/^\uFEFF/, '').replace(/\r\n/g, '\n'), list.replace('"epsample01"', '"#epsample01"'));
	await page.click('[data-table=btnHistoryOpen]');
	await page.waitForSelector('#dlgTable[open] tbody tr');
	assert.match(await page.textContent('#tableGrid tbody'), /海辺の食堂/);
	// あとのテストに影響しないように、元に戻す
	for (const name of ['list.csv', 'history.csv']) fs.rmSync(path.join(root, 'db', name));
	await closeContext(page.context());
});

test('ダウンロードする番組を、一覧から選んで保存できること', async () => {
	const page = await openPage();
	await page.click('#btnKeywordOpen');
	await page.waitForSelector('.kw-group');
	await page.evaluate(() => { document.querySelector('.kw-group').open = true; });
	const item = page.locator('.kw-group li').first();
	const keyword = (await item.locator('small').textContent()).trim();
	await item.locator('input').check();
	assert.match(await page.textContent('#kwCount'), /1件/);
	await page.click('#kwSave');
	await page.waitForSelector('#viewMain:not([hidden])');
	const lines = fs.readFileSync(path.join(root, 'conf', 'keyword.conf'), 'utf8').split(/\r?\n/);
	assert.ok(lines.some((line) => line.split(/[\t ]/)[0] === keyword), keyword);
	await closeContext(page.context());
});

test('番組を選ぶ画面で、保存先に名前を付けて、キーワードごとに選べること', async () => {
	const conf = path.join(root, 'conf', 'keyword.conf');
	const setting = path.join(root, 'conf', 'user_setting.ps1');
	const before = [conf, setting].map((file) => fs.readFileSync(file, 'utf8'));
	const dirs = ['anime $x', 'family'].map((name) => path.join(root, 'save', name));
	for (const dir of dirs) fs.mkdirSync(dir, { recursive: true });
	fs.writeFileSync(conf, '#series/sra\t#番組A\nseries/srb to:なくした\t#番組B\nseries/src\t#番組C\n');
	const page = await openPage();
	const posted = [];
	page.on('request', (request) => { if (request.method() === 'POST' && request.url().endsWith('/api/keyword')) posted.push(request.postDataJSON()); });
	const open = async () => { await page.click('#btnKeywordOpen'); await page.waitForSelector('#kwSave:not([disabled])'); };
	const save = async () => { await page.click('#kwSave'); await page.waitForSelector('#viewMain:not([hidden])'); };
	const row = (name) => page.locator('#kwOthers li', { hasText: name });
	const lines = () => fs.readFileSync(conf, 'utf8').split(/\r?\n/);

	// 保存先を登録するまでは、選ぶ欄を出さない。登録のない名前が書かれている行にだけ出す
	await open();
	assert.equal(await page.isVisible('#kwSaveDirs'), false);
	assert.equal(await row('番組C').locator('select').count(), 0);
	assert.match(await row('番組B').locator('select option:checked').textContent(), /なくした/);

	// 登録すると、選んでいるキーワードに欄が出る。名前を後から変えても、選んだ保存先は変わらない
	await page.click('#kwSaveDirTitle');
	for (const [index, name] of ['anime', '家族用'].entries()) {
		await page.click('#kwSaveDirAdd');
		await page.locator('.save-dir-name').nth(index).fill(name);
		await page.locator('.save-dir-path').nth(index).fill(dirs[index]);
	}
	assert.equal(await row('番組A').locator('select').count(), 0);
	await row('番組A').locator('input').check();
	await row('番組A').locator('select').selectOption({ label: 'anime' });
	await row('番組C').locator('select').selectOption({ label: '家族用' });
	await page.locator('.save-dir-name').nth(0).fill('アニメ');
	assert.equal(await row('番組A').locator('select option:checked').textContent(), 'アニメ');
	await save();
	assert.deepEqual(lines().slice(0, 3), ['series/sra to:アニメ\t#番組A', 'series/srb to:なくした\t#番組B', 'series/src to:家族用\t#番組C']);

	// 何も変えずに保存しても、何も送らない
	await open();
	assert.deepEqual(await page.locator('.save-dir-path').evaluateAll((list) => list.map((node) => node.value)), dirs);
	await save();
	assert.equal(posted.length, 1);

	// 使っている保存先は、確かめてから消す。選んでいたキーワードは、いつもの場所に戻る
	await open();
	const remove = page.locator('.save-dir').first().locator('button').last();
	await remove.click();
	assert.match(await page.textContent('.save-dir-confirm'), /1件/);
	await remove.click();
	assert.equal(await page.locator('.save-dir').count(), 1);
	assert.equal(await row('番組A').locator('select option:checked').textContent(), 'いつもの場所');
	// 使えないフォルダは、画面に理由を出して、保存しない
	await page.locator('.save-dir-path').fill(path.join(root, 'none'));
	await page.click('#kwSave');
	await page.waitForSelector('#kwError:not([hidden])');
	assert.match(await page.textContent('#kwError'), /家族用/);
	assert.equal(lines()[0], 'series/sra to:アニメ\t#番組A');
	await page.locator('.save-dir-path').fill(dirs[1]);
	await save();
	assert.equal(lines()[0], 'series/sra\t#番組A');

	// 設定ファイルに式で書かれていれば、見せるだけにする
	fs.appendFileSync(setting, `\n$script:namedSaveDir = '家族用=${dirs[1]}' + ''\n`);
	await open();
	assert.equal(await page.isVisible('#kwSaveDirAdd'), false);
	assert.equal(await page.isVisible('#kwSaveDirLocked'), true);
	await page.click('#kwCancel');
	await closeContext(page.context());
	[conf, setting].forEach((file, index) => fs.writeFileSync(file, before[index]));
});

test('番組を選ぶ画面に、配信中の回の数を、分かったものから順に表示すること', async () => {
	const file = path.join(root, 'conf', 'keyword.conf');
	const before = fs.readFileSync(file, 'utf8');
	fs.writeFileSync(file, 'series/srended\t#終わった番組\nseries/srfail\t#調べられない番組\nフリーワード\n');
	const page = await openPage();
	const asked = [];
	page.on('request', (request) => { if (request.url().endsWith('/api/keyword/count')) asked.push(request.postDataJSON()); });
	await page.click('#btnKeywordOpen');
	// 数を待たずに、一覧が表示されて、選べること
	await page.waitForSelector('#kwSave:not([disabled])');
	const number = (text) => page.locator('#kwOthers li', { hasText: text }).locator('.kw-num');
	await page.waitForFunction(() => [...document.querySelectorAll('#kwOthers .kw-num')].every((node) => node.textContent), null, { timeout: 30000 });
	assert.equal(await number('終わった番組').textContent(), '0件');
	assert.equal(await number('調べられない番組').textContent(), '—');
	assert.equal(await number('フリーワード').textContent(), '1,234件');
	// 選んでいるものから調べ、閉じた見出しの中は、開くまで調べない
	assert.equal(asked[0].start, true);
	assert.deepEqual(asked[0].keywords.slice(0, 3), ['series/srended', 'series/srfail', 'フリーワード']);
	const closed = page.locator('.kw-group:not([open])').first();
	const title = await closed.locator('summary').textContent();
	assert.equal(await closed.locator('.kw-num').first().textContent(), '');
	await closed.locator('summary').click();
	const opened = page.locator('.kw-group', { has: page.locator('summary', { hasText: title }) }).first();
	await opened.locator('.kw-num', { hasText: '1,234件' }).first().waitFor({ timeout: 30000 });
	// 画面を閉じたら、問い合わせをやめること
	await page.click('#kwCancel');
	await page.waitForTimeout(1500);
	const count = asked.length;
	await page.waitForTimeout(2500);
	assert.equal(asked.length, count);
	await closeContext(page.context());
	fs.writeFileSync(file, before);
});

test('AIが提案した対象外リストの行を、画面で確かめてから加えられること', async () => {
	const page = await openPage();
	const { origin, searchParams } = new URL(gui.url);
	const call = { jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: 'propose_ignore', arguments: { text: 'AIが提案した番組', reason: 'テストの理由' } } };
	// 起動した直後は、保存した番組の一覧ができるまで、待つように返る
	let result;
	for (let count = 0; count < 50; count++) {
		const answer = await fetch(`${origin}/mcp`, { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${searchParams.get('token')}` }, body: JSON.stringify(call) });
		({ result } = await answer.json());
		if (!result.isError) break;
		await new Promise((resolve) => setTimeout(resolve, 200));
	}
	assert.ok(!result.isError, JSON.stringify(result));
	const file = path.join(root, 'conf', 'ignore.conf');
	assert.doesNotMatch(fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : '', /AIが提案した番組/);
	await page.click('#btnProposal');
	await page.waitForSelector('#dlgProposal[open]');
	assert.match(await page.textContent('#dlgProposal'), /テストの理由/);
	await page.click('#proposalYes');
	await page.waitForSelector('#dlgProposal', { state: 'hidden' });
	assert.match(fs.readFileSync(file, 'utf8'), /^AIが提案した番組/m);
	await closeContext(page.context());
});

// 同じ名前の関数があると、エラーにならずに、後の関数が前の関数を置き換える
test('個別ダウンロードの入力欄で、ダウンロードが終わったときだけ案内を出し、終えるボタンで終わらせること', async () => {
	const page = await openPage();
	const answer = { input: true, inputDone: false };
	const sent = [];
	// 待ち受けが返す状態のうち、入力待ちかどうかだけを差し替える
	await page.route('**/api/state*', async (route) => {
		const response = await route.fetch();
		await route.fulfill({ response, json: { ...(await response.json()), ...answer } });
	});
	await page.route('**/api/input', async (route) => { sent.push(route.request().postDataJSON()); answer.input = false; await route.fulfill({ json: { ok: true } }); });
	await page.waitForSelector('#inputPanel:not([hidden])');
	assert.equal(await page.textContent('#inputFinish'), '個別ダウンロードを終える');
	assert.equal(await page.isVisible('#inputDone'), false);
	await page.fill('#inputUrls', 'https://tver.jp/episodes/ep');
	answer.inputDone = true;
	await page.waitForSelector('#inputDone:not([hidden])');
	assert.match(await page.textContent('#inputDone'), /終わりました.*「個別ダウンロードを終える」/);
	assert.equal(await page.inputValue('#inputUrls'), 'https://tver.jp/episodes/ep');
	answer.inputDone = false;
	await page.waitForSelector('#inputDone', { state: 'hidden' });
	await page.click('#inputFinish');
	await page.waitForSelector('#inputPanel', { state: 'hidden' });
	assert.deepEqual(sent, [{ text: '' }]);
	await closeContext(page.context());
});

test('画面のスクリプトに、同じ名前の関数がないこと', () => {
	const source = fs.readFileSync(path.join(root, 'resources', 'web', 'app.js'), 'utf8');
	const names = [...source.matchAll(/^(?:async )?function (\w+)/gm)].map(([, name]) => name);
	assert.ok(names.length > 100);
	assert.deepEqual(names.filter((name, index) => names.indexOf(name) !== index), []);
});

test('「ダウンロード」「番組を見る」「統計」を、タブで切り替えられること', async () => {
	const page = await openPage();
	await page.click('#btnVideo');
	await page.waitForSelector('#viewVideo:not([hidden])');
	// タブは、いつでも切り替えられる。設定を閉じると、元のタブに戻る
	await page.click('#btnStats');
	await page.waitForSelector('#viewStats:not([hidden])');
	assert.equal(await page.getAttribute('#btnStats', 'aria-current'), 'page');
	await page.click('#btnSetting');
	await page.waitForSelector('#viewSetting:not([hidden])');
	assert.equal(await page.isDisabled('#btnMain'), true, '入力中の内容を捨てないように、設定を閉じるまで切り替えられない');
	await page.click('#btnCancel');
	await page.waitForSelector('#viewStats:not([hidden])');
	await page.click('#btnMain');
	await page.waitForSelector('#viewMain:not([hidden])');
	// 「番組を見る」で選んだ番組は、ほかのタブに移っても残る
	await page.click('#btnVideo');
	await page.evaluate(() => { document.getElementById('videoName').textContent = '選んだ番組'; });
	await page.click('#btnMain');
	await page.click('#btnVideo');
	assert.equal(await page.textContent('#videoName'), '選んだ番組');
	await closeContext(page.context());
});

test('Netflixの視聴履歴から、保存した番組に、視聴済みの印を付けて、取り消せること', async () => {
	// Netflixの題名の形は、公開されている視聴履歴の例に合わせた。番組は、架空のもの
	const videos = {
		'架空の刑事 シーズン1': ['架空の刑事 シーズン1 2026年04月05日放送 Ep01 第1話 はじまりの朝', '架空の刑事 シーズン1 2026年04月12日放送 Ep02 第2話 消えた手紙', '架空の刑事 シーズン1 2026年04月19日放送 Ep03 第3話 別の題名'],
		'架空の刑事 シーズン2': ['架空の刑事 シーズン2 2026年10月04日放送 Ep01 第1話 帰ってきた男'],
		'TVアニメ「まぼろし☆学園」 第2期': ['TVアニメ「まぼろし☆学園」 第2期 2026年07月01日放送 Ep13 HOT LINE'],
		'まだ帰れない男': ['まだ帰れない男 2026年05月01日放送 Ep10 #10'],
		'まぼろし学園': ['まぼろし学園 2026年01月08日放送 Ep01 第一話'],
		// 放送日などをファイル名に付けず、フォルダの名前に番組IDを付ける設定のとき
		'遠い町の灯台 (sraaaa1111)': ['第1話 出発の日'],
	};
	for (const [folder, names] of Object.entries(videos)) {
		fs.mkdirSync(path.join(root, 'save', folder), { recursive: true });
		for (const name of names) fs.writeFileSync(path.join(root, 'save', folder, `${name}.mp4`), 'x');
	}
	const page = await openPage();
	await page.click('#btnVideo');
	await page.click('#videoRefresh');
	await page.waitForFunction(() => /^8本/.test(document.getElementById('videoCount').textContent) || document.querySelectorAll('.video-item').length >= 7);
	await page.click('#videoVod');
	const choose = (text) => page.setInputFiles('#vodFile', { name: 'NetflixViewingHistory.csv', mimeType: 'text/csv', buffer: Buffer.from(text) });
	await choose('"Profile Name","Start Time","Title"\n"a","b","c"\n');
	await page.waitForFunction(() => document.getElementById('vodNote').textContent.includes('読めませんでした'));
	await choose(['\uFEFFTitle,Date',
		'"架空の刑事: シーズン1: 第1話「はじまりの朝」","2026/12/1"',
		'"架空の刑事: シーズン1: エピソード２","2026/12/2"',
		'"架空の刑事: シーズン1: 第3話 本当の題名","2026/12/3"',
		'"まぼろし☆学園: 第2期: HOT LINE","2026/12/4"',
		'"帰れない男: まだ帰れない男: 第10話","2026/12/5"',
		'"遠い町の灯台: シーズン1: 第1話「出発の日」","2026/12/7"',
		'"見ていない ""引用"" の番組, その2: シーズン1: 第1話","2026/12/6"',
		''].join('\r\n'));
	await page.waitForSelector('#vodSave:not([hidden])');
	const names = (level) => page.locator(`#vodBody section:nth-child(${level}) .proposal-name`).allTextContents();
	assert.deepEqual(await names(1), [videos['TVアニメ「まぼろし☆学園」 第2期'][0], videos['まだ帰れない男'][0], videos['架空の刑事 シーズン1'][0], videos['架空の刑事 シーズン1'][1], videos['遠い町の灯台 (sraaaa1111)'][0]]);
	assert.deepEqual(await names(2), [videos['架空の刑事 シーズン1'][2]]);
	// 確かでないものは、選ぶまで印を付けない
	assert.match(await page.textContent('#vodSave'), /5本/);
	await page.click('#vodSave');
	await page.waitForSelector('#vodUndo:not([hidden])');
	const saved = () => fs.readFileSync(path.join(root, 'db', 'watch_history.csv'), 'utf8');
	assert.equal(saved().match(/"watched"/g).length, 5);
	await page.waitForFunction(() => document.querySelectorAll('#videoList .video-mark').length === 5);
	await page.click('#vodUndo');
	await page.waitForFunction(() => document.querySelectorAll('#videoList .video-mark').length === 0);
	assert.equal(saved().match(/"none"/g).length, 5);
	await closeContext(page.context());
});

test('Prime Videoの視聴履歴から、保存した番組に、視聴済みの印を付けられること', async () => {
	// 列の名前と値の書き方は、公開されている視聴履歴の例に合わせた。日本語の題名の形は、実物で未確認。番組は、架空のもの
	const videos = {
		'海辺の探偵 シーズン1': ['海辺の探偵 シーズン1 2026年04月05日放送 Ep01 第1話 白い-波', '海辺の探偵 シーズン1 2026年04月12日放送 Ep02 第2話 消えた船', '海辺の探偵 シーズン1 2026年04月19日放送 Ep03 第3話 予告だけの回', '海辺の探偵 シーズン1 2026年04月26日放送 Ep04 第4話 消した回', '海辺の探偵 シーズン1 2026年05月03日放送 Ep05 第5話 一瞬だけの回'],
		'海辺の探偵 シーズン2': ['海辺の探偵 シーズン2 2026年10月04日放送 Ep02 第2話 別の船'],
		'雪国の映画': ['雪国の映画 2026年05月01日放送 雪国の映画'],
	};
	for (const [folder, names] of Object.entries(videos)) {
		fs.mkdirSync(path.join(root, 'save', folder), { recursive: true });
		for (const name of names) fs.writeFileSync(path.join(root, 'save', folder, `${name}.mp4`), 'x');
	}
	const page = await openPage();
	await page.click('#btnVideo');
	await page.click('#videoRefresh');
	await page.waitForFunction(() => document.querySelector('#videoList').textContent.includes('海辺の探偵') && document.querySelector('#videoList').textContent.includes('雪国の映画'));
	await page.click('#videoVod');
	// 実物で確かめるまで、ベータ版と明記する
	assert.match(await page.textContent('#dlgVod'), /Prime Video\(ベータ版\)/);
	assert.equal(await page.locator('#videoVod .icon, #dlgVod .pick-tools .icon').count(), 4);
	const row = (type, start, seconds, title, deleted = 'No') => `"""東京""","""${deleted}""","""${type}""",${start},${seconds},"""${title}"""`;
	await page.setInputFiles('#vodFile', { name: 'PrimeVideo.ViewingHistory.csv', mimeType: 'text/csv', buffer: Buffer.from(['\uFEFFCity,Is Deleted,Material Type Description,Playback Start Datetime (UTC),Seconds Viewed,Title',
		row('Full', '2026-11-30T03:00:00Z', 400, '第1話 白い-波-海辺の探偵【TBSオンデマンド】 - シーズン1'),
		row('Full', '2026-12-01 03:00:00', 2000.5, '第1話 白い-波-海辺の探偵【TBSオンデマンド】 - シーズン1'),
		row('Full', '2026-12-02T03:00:00Z', 300, '第2話 消えた船-海辺の探偵 - シーズン1'),
		row('Trailer', '2026-12-03T03:00:00Z', 2700, '第3話 予告だけの回-海辺の探偵 - シーズン1'),
		row('Full', '2026-12-04T03:00:00Z', 2700, '第4話 消した回-海辺の探偵 - シーズン1', 'Yes'),
		row('Full', '2026-12-05T03:00:00Z', 20, '第5話 一瞬だけの回-海辺の探偵 - シーズン1'),
		row('Feature', '2026-12-06T03:00:00Z', 6000, '雪国の映画(字幕版)'),
		''].join('\r\n')) });
	await page.waitForSelector('#vodSave:not([hidden])');
	const names = (level) => page.locator(`#vodBody section:nth-child(${level}) .proposal-name`).allTextContents();
	assert.deepEqual(await names(1), [videos['海辺の探偵 シーズン1'][0]]);
	// 10分も見ていない番組と、映画は、確かめてもらう
	assert.deepEqual(await names(2), [videos['海辺の探偵 シーズン1'][1], videos['雪国の映画'][0]]);
	// 何度かに分けて見た時間は足し、日付はいちばん新しいものにする
	assert.match(await page.locator('#vodBody .pick-note').first().textContent(), /^Prime Video: .* · 2026\/12\/1 · 40分$/);
	assert.match(await page.textContent('#vodNote'), /3件のうち/);
	await page.click('#vodSave');
	await page.waitForSelector('#vodUndo:not([hidden])');
	await page.click('#vodUndo');
	await page.waitForSelector('#vodUndo[hidden]', { state: 'attached' });
	await closeContext(page.context());
});

test('視聴済みの番組を選んで、移動先へ移せること', async () => {
	const name = '移動の番組 2026年04月05日放送 Ep01 第1話';
	const other = '新しい番組 2026年04月05日放送 Ep01 第1話';
	for (const folder of ['download/移動の番組', 'download/新しい番組', 'save/移動の番組', 'save/ドラマ/ほかの番組']) fs.mkdirSync(path.join(root, folder), { recursive: true });
	fs.writeFileSync(path.join(root, 'download', '移動の番組', `${name}.mp4`), 'x');
	fs.writeFileSync(path.join(root, 'download', '新しい番組', `${other}.mp4`), 'x');
	fs.writeFileSync(path.join(root, 'save', 'ドラマ', 'ほかの番組', 'ほかの番組.mp4'), 'x');
	fs.writeFileSync(path.join(root, 'db', 'watch_history.csv'), ['"updateDate","videoName","position","duration","status"', ...[name, other].map((video) => `"2027-01-01 00:00:00","${video}","0","0","watched"`), ''].join('\n'));
	const page = await openPage();
	await page.click('#btnVideo');
	await page.waitForFunction(() => !document.getElementById('videoRefresh').disabled);
	await page.click('#videoRefresh');
	await page.waitForFunction((text) => !document.getElementById('videoRefresh').disabled && document.getElementById('videoList').textContent.includes(text), name);
	await page.click('#videoMove');
	await page.waitForSelector('#moveStart:not([hidden])');
	// 移動先が決まっていない番組は、置く場所を選ぶまで、移動しない
	assert.match(await page.textContent('#moveStart'), /1本/);
	// たたんだままでも、移動先を選べる
	const other2 = page.locator('.pick-group', { hasText: other });
	await other2.locator('summary span').click();
	// 本当に押すと、選ぶ一覧が開く。閉じるためのEscapeが、macOSでは画面のほうを閉じるので、押した合図だけを送る
	const isCanceled = await other2.locator('select').evaluate((node) => !node.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true })));
	assert.equal(isCanceled, true, '選ぶときに、たたむ動きを止めること');
	assert.equal(await other2.locator('.pick-item').isVisible(), false);
	await page.selectOption('#moveBody select', { label: 'save/ドラマ/新しい番組' });
	assert.equal(await other2.locator('.pick-item').isVisible(), false);
	assert.match(await page.textContent('#moveStart'), /2本を移動する\(0\.0 GB\)/);
	// 移動元と移動先の場所を、フォルダの名前まで表示する
	const text = await page.textContent('#moveBody');
	for (const folder of ['download/移動の番組', 'save/移動の番組', 'download/新しい番組', 'save/ドラマ/新しい番組']) assert.ok(text.includes(path.join(root, folder)), folder);
	// 見出しを押すと、たたむ。たたんだまま、チェックボックスでまとめて選べる
	const group = page.locator('.pick-group', { hasText: name });
	await group.locator('summary span').click();
	assert.equal(await group.locator('.pick-item').isVisible(), false);
	await group.locator('summary input').click();
	assert.match(await page.textContent('#moveStart'), /1本/);
	assert.equal(await group.locator('.pick-item').isVisible(), false);
	await group.locator('summary input').click();
	await page.click('#moveExpand');
	assert.equal(await group.locator('.pick-item').isVisible(), true);
	// 番組の一覧が変わっていて断られたら、選んだ内容を残して一覧を新しくし、理由をボタンのすぐ上に出す
	await group.locator('.pick-item input').uncheck();
	await page.route('**/api/videos/move', (route) => route.fulfill({ status: 400, json: { error: '一覧が変わった' } }));
	const isRefreshed = page.waitForResponse(/videos\/move\?plan=1/);
	await page.click('#moveStart');
	await isRefreshed;
	await page.waitForFunction(() => document.getElementById('moveStart').textContent.includes('1本'));
	assert.equal(await page.textContent('#moveError'), '一覧が変わった');
	assert.equal(await page.inputValue('#moveBody select'), path.join(root, 'save', 'ドラマ'));
	assert.equal(await group.locator('.pick-item input').isChecked(), false);
	await page.unroute('**/api/videos/move');
	await group.locator('.pick-item input').check();
	// 途中の進み具合は、TVerRecの返事を差し替えて確かめる
	let isMoving = true;
	await page.route('**/api/videos/move', async (route) => {
		if (route.request().method() === 'POST' || !isMoving) { await route.continue(); return; }
		await route.fulfill({ json: { state: { moving: true, total: 2, done: 0, moved: 0, current: name, source: 'FROM', target: 'TO', bytes: 4 * 1024 ** 3, doneBytes: 1024 ** 3, endAt: Date.now() + 10 * 60000 - 1000, exists: [], failed: [] } } });
	});
	await page.click('#moveStart');
	await page.waitForSelector('#moveProgress:not([hidden])');
	assert.match(await page.textContent('#moveProgressText'), /移動中\(1\/2本\) · 1\.0\/4\.0 GB · 残り約10分/);
	assert.equal(await page.evaluate(() => document.getElementById('moveProgressBar').value), 0.25);
	assert.match(await page.textContent('#moveNote'), /移動元: FROM\n移動先: TO/);
	assert.match(await page.textContent('#videoMove'), /移動中\(1\/2本\)/);
	assert.equal(await page.locator('#videoMove.btn-primary').count(), 1, '移動中は、目立つ色にする');
	// 「番組を見る」を閉じても、ページを開き直しても、移動中と分かる。終了はできない
	await page.route('**/api/state*', async (route) => { const response = await route.fetch(); await route.fulfill({ response, json: { ...await response.json(), moving: isMoving } }); });
	await page.click('#dlgMove button[type=submit]');
	assert.equal(await page.isVisible('#btnMoving'), false, '「番組を見る」では、右上のボタンだけに表示する');
	await page.click('#btnMain');
	assert.match(await page.textContent('#btnMoving'), /移動中\(1\/2本\) · 残り約10分/);
	assert.equal(await page.isDisabled('#btnExit'), true);
	assert.match(await page.getAttribute('#btnExit', 'title'), /移動が終わるまで/);
	await page.reload();
	await page.click('#btnMoving');
	await page.waitForSelector('#moveProgress:not([hidden])');
	const stop = page.waitForRequest(/videos\/move\/stop/);
	await page.click('#moveStop');
	await stop;
	isMoving = false;
	await page.waitForFunction(() => document.getElementById('moveNote').textContent.includes('2本を移動しました'));
	assert.equal(await page.isVisible('#moveProgress'), false);
	assert.match(await page.textContent('#videoMove'), /視聴済みを移動する/);
	assert.equal(await page.locator('#videoMove.btn-primary').count(), 0);
	assert.equal(await page.isVisible('#moveStop'), false);
	assert.equal(await page.isVisible('#btnMoving'), false);
	assert.equal(await page.isDisabled('#btnExit'), false);
	assert.ok(fs.existsSync(path.join(root, 'save', '移動の番組', `${name}.mp4`)));
	assert.ok(fs.existsSync(path.join(root, 'save', 'ドラマ', '新しい番組', `${other}.mp4`)));
	assert.ok(!fs.existsSync(path.join(root, 'download', '移動の番組', `${name}.mp4`)));
	await closeContext(page.context());
});

test('番組の一覧を、フォルダの構成のとおりに並べて、たためること', async () => {
	const name = 'ツリーの番組 2026年04月05日放送 Ep01 第1話';
	const folder = path.join(root, 'save', 'アニメ', '2026', 'ツリーの番組');
	fs.mkdirSync(folder, { recursive: true });
	fs.writeFileSync(path.join(folder, `${name}.mp4`), 'x');
	const page = await openPage();
	await page.click('#btnVideo');
	await page.waitForFunction(() => !document.getElementById('videoRefresh').disabled);
	await page.click('#videoRefresh');
	await page.waitForFunction((text) => !document.getElementById('videoRefresh').disabled && document.getElementById('videoList').textContent.includes(text), name);
	await page.click('[data-sort=folder]');
	// 前のテストで、saveとdownloadの両方に番組があるときも、ないときもある
	const open = async (text) => { const details = page.locator(`#videoList details:has(> summary span:text-is("${text}"))`); if (await details.getAttribute('open') === null) await details.locator('> summary').click(); return details; };
	for (const text of ['save', 'アニメ', '2026', 'ツリーの番組']) await open(text);
	const branch = page.locator('#videoList details:has(> summary span:text-is("ツリーの番組")) > .video-branch');
	assert.equal(await branch.locator('.video-path').textContent(), folder);
	await branch.locator('.video-item').click();
	assert.equal(await page.textContent('#videoPath'), folder);
	// 一覧が新しくなっても、開いたフォルダは開いたまま
	await page.evaluate(() => showVideos(true));
	assert.equal(await branch.locator('.video-item').isVisible(), true);
	await page.click('#videoCollapse');
	assert.equal(await page.locator('#videoList .video-item:visible').count(), 0);
	await page.click('[data-sort=series]');
	await open('ツリーの番組');
	assert.equal(await branch.locator('.video-path').textContent(), folder);
	await page.click('[data-sort=new]');
	assert.equal(await page.isVisible('#videoCollapse'), false);
	await closeContext(page.context());
});

test('「AIとつなぐ」で、ほかの端末のAIを選ぶと、そのAIに設定する内容に変わること', async () => {
	const page = await openPage();
	// Tailscaleがないところでも確かめられるように、TVerRecの返事だけを差し替える
	const url = 'https://mini.example.ts.net/mcp';
	const config = (content) => JSON.stringify({ mcpServers: { tverrec: content } }, null, 2);
	const build = (link, args) => ({ config: config({ command: 'pwsh', args }), command: ['pwsh', ...args].join(' '), url: link, remotes: [{ id: 'Claude', text: '' }, { id: 'ClaudeMac', text: `{\n  "url": "${link}"\n}` }, { id: 'Muse', text: `URL: ${link}\n` }, { id: 'ChatGpt', text: link }, { id: 'LmStudio', text: config({ url: link }) }] });
	const answer = { ...build(url, ['番組/mcp_bridge.ps1']), basic: build(`${url}/basic`, ['番組/mcp_bridge.ps1', '-Basic']), toolCount: { all: 34, basic: 13 } };
	await page.route('**/api/mcp', (route) => route.fulfill({ json: answer }));
	await page.click('#btnMcp');
	// Claudeのデスクトップアプリには、ファイルを渡す
	assert.equal(await page.getAttribute('#mcpSetup a[download]', 'href'), '/api/mcp/bundle');
	await page.selectOption('#mcpPick', 'ClaudeMac');
	assert.match(await page.inputValue('#mcpSetup textarea'), /^\{\n {2}"url"/);
	assert.match(await page.textContent('#mcpHint'), /claude_desktop_config\.json/);
	await page.selectOption('#mcpPick', { label: 'ChatGPT デスクトップアプリ' });
	assert.equal(await page.inputValue('#mcpSetup input'), url);
	assert.match(await page.textContent('#mcpHint'), /Streamable HTTP/);
	// 「基本だけ」を選ぶと、設定する内容が変わる。自分のPCで動くLM Studioでは、はじめから選んでおく
	assert.equal(await page.inputValue('#mcpTools'), 'all');
	// 選ぶ前に違いが分かるように、どちらを選んでも説明を出す
	assert.match(await page.textContent('#mcpToolsText'), /^保存した番組の字幕/);
	assert.equal(decodeURIComponent(await page.getAttribute('#mcpToolsText a', 'href')), 'https://github.com/dongaba/TVerRec/wiki/AIに任せる操作の範囲');
	await page.selectOption('#mcpTools', { label: '基本だけ(13個)' });
	assert.equal(await page.inputValue('#mcpSetup input'), `${url}/basic`);
	const readLink = async (selector) => {
		const link = new URL(await page.getAttribute(`${selector} a[href^="lmstudio:"]`, 'href'));
		assert.equal(link.searchParams.get('name'), 'tverrec');
		const json = Buffer.from(link.searchParams.get('config'), 'base64').toString();
		assert.match(json, /^[ -~]+$/);
		return JSON.parse(json);
	};
	await page.selectOption('#mcpPick', 'Claude');
	assert.equal(await page.inputValue('#mcpTools'), 'all');
	await page.selectOption('#mcpPick', 'LmStudio');
	assert.equal(await page.inputValue('#mcpTools'), 'basic');
	assert.match(await page.textContent('#mcpToolsText'), /^番組を探す/);
	assert.equal(decodeURIComponent(await page.getAttribute('#mcpToolsText a', 'href')), 'https://github.com/dongaba/TVerRec/wiki/AIに任せる操作の範囲');
	assert.deepEqual(await readLink('#mcpSetup'), { url: `${url}/basic` });
	await page.selectOption('#mcpLocalPick', 'LmStudio');
	assert.deepEqual(await readLink('#mcpLocalSetup'), { command: 'pwsh', args: ['番組/mcp_bridge.ps1', '-Basic'] });
	await page.selectOption('#mcpLocalTools', 'all');
	assert.deepEqual(await readLink('#mcpLocalSetup'), { command: 'pwsh', args: ['番組/mcp_bridge.ps1'] });
	await page.selectOption('#mcpLocalPick', 'Other');
	assert.equal(await page.inputValue('#mcpLocalSetup input'), 'pwsh 番組/mcp_bridge.ps1');
	// Dockerで動いているときは、URLと合言葉の入った設定を出す。ほかの端末からつなぐ欄は、使えるようにするまで、その案内だけを出す
	const docker = { config: config({ url: 'http://127.0.0.1:9000/mcp', headers: { Authorization: 'Bearer x' } }), command: 'claude mcp add', url: '', remotes: [] };
	await page.click('#dlgMcp button[type="submit"]');
	await page.route('**/api/mcp', (route) => route.fulfill({ json: { ...answer, ...docker, container: true, basic: docker } }));
	await page.click('#btnMcp');
	await page.waitForFunction(() => !document.getElementById('mcpContainerNote').hidden);
	assert.equal(await page.isVisible('#mcpRemoteText'), true);
	assert.equal(await page.isVisible('#mcpRemoteSetup'), false);
	await page.selectOption('#mcpLocalPick', 'Other');
	assert.match(await page.textContent('#mcpLocalSetup'), /Claude Code/);
	assert.match(await page.inputValue('#mcpLocalSetup textarea'), /Bearer x/);
	await page.selectOption('#mcpLocalPick', 'LmStudio');
	assert.deepEqual(await readLink('#mcpLocalSetup'), { url: 'http://127.0.0.1:9000/mcp', headers: { Authorization: 'Bearer x' } });
	await page.unroute('**/api/mcp');
	await page.route('**/api/mcp', (route) => route.fulfill({ json: answer }));
	// ほかの端末から開けるようにしていなければ、選ぶところも出さない
	await page.click('#dlgMcp button[type=submit]');
	answer.url = '';
	answer.remotes = [];
	await page.click('#btnMcp');
	await page.waitForSelector('#dlgMcp[open]');
	assert.equal(await page.isVisible('#mcpPick'), false);
	await closeContext(page.context());
});

test('Dockerで動いているときは、使えない機能の説明を出し、使えない設定を変えられなくすること。値はそのまま保存すること', async () => {
	const page = await openPage();
	assert.equal(await page.isVisible('#btnContainer'), false);
	const change = (edit) => async (route) => {
		if (route.request().method() !== 'GET') { await route.fallback(); return; }
		const response = await route.fetch();
		const json = await response.json();
		edit(json);
		await route.fulfill({ response, json });
	};
	await page.route('**/api/init', change((json) => { json.container = true; }));
	await page.route('**/api/settings', change((json) => {
		for (const item of json.items) {
			if (item.name === 'saveBaseDir') item.note = '説明だけ';
			if (item.name === 'preventSleep' || item.name === 'guiStartLoop') Object.assign(item, { note: '使えない', locked: true });
			if (item.name === 'preventSleep') item.value = item.options[0];
		}
	}));
	let saved;
	await page.route('**/api/settings', async (route) => {
		if (route.request().method() === 'GET') { await route.fallback(); return; }
		saved = route.request().postDataJSON();
		await route.fulfill({ json: {} });
	});
	const isNoteHidden = () => page.evaluate(() => document.getElementById('saveDirContainer').hidden);
	assert.equal(await isNoteHidden(), true);
	await page.reload();
	await page.click('#btnContainer');
	assert.equal(await isNoteHidden(), false);
	await page.waitForSelector('#dlgContainer[open]');
	assert.equal(await page.locator('#containerItems dt').count(), 7);
	assert.equal(await page.locator('#containerItems :is(dt, dd)').evaluateAll((list) => list.every((item) => item.textContent && !/^Web|^btn/.test(item.textContent))), true);
	assert.equal(decodeURIComponent(await page.getAttribute('#containerItems a', 'href')), 'https://github.com/dongaba/TVerRec/wiki/Dockerの画面を別のPCで開く');
	await page.click('#dlgContainer button[type=submit]');
	await page.click('#btnSetting');
	await page.waitForSelector('#set-saveBaseDir');
	assert.equal(await page.isDisabled('#set-saveBaseDir'), false);
	assert.equal(await page.locator('#settingItems section:not([hidden]) .setting-note').innerText(), '説明だけ');
	await page.click('#settingTabs [data-tab=tabOperation]');
	assert.equal(await page.isDisabled('#set-preventSleep'), true);
	assert.equal(await page.locator('.field.is-checks', { has: page.locator('[data-setting=guiStartLoop]') }).locator('input[type=checkbox]').isDisabled(), true);
	const value = await page.inputValue('#set-preventSleep');
	assert.ok(value);
	await page.click('#btnSave');
	await page.waitForSelector('#viewMain:not([hidden])');
	assert.equal(saved.values.preventSleep, value);
	await closeContext(page.context());
});

test('Dockerの「ほかの端末で開く」は、ログインが終わるまで状態を調べ直し、使えるようになったらURLを出すこと。途中でやめられること', async () => {
	const page = await openPage();
	await page.route('**/api/init', async (route) => {
		const response = await route.fetch();
		await route.fulfill({ response, json: { ...await response.json(), container: true, canRemote: true } });
	});
	const base = { canChange: true, pending: [], devices: [], urls: [], url: '', link: '' };
	let status = { ...base, status: 'off' };
	const sent = [];
	await page.route('**/api/remote', async (route) => {
		if (route.request().method() === 'POST') {
			sent.push(route.request().postDataJSON().enable);
			status = { ...base, status: sent.at(-1) ? 'starting' : 'off' };
		}
		await route.fulfill({ json: status });
	});
	await page.reload();
	await page.waitForSelector('#btnContainer:not([hidden])');
	await page.evaluate(() => openRemote());
	await page.waitForSelector('#dlgRemote[open]');
	assert.match(await page.textContent('#remoteText'), /Dockerに入っています/);
	assert.equal(await page.isVisible('#remoteLink'), false);
	await page.click('#remoteOn');
	await page.waitForFunction(() => /準備しています/.test(document.getElementById('remoteText').textContent));
	assert.equal(await page.isVisible('#remoteOff'), true);
	status = { ...base, status: 'login', link: 'https://login.tailscale.com/a/abc' };
	await page.waitForSelector('#remoteLink:not([hidden])');
	assert.equal(await page.getAttribute('#remoteLink', 'href'), status.link);
	assert.equal(await page.textContent('#remoteLink'), 'Tailscaleにログインする');
	status = { ...base, status: 'on', url: 'https://tverrec.example.ts.net/' };
	await page.waitForSelector('#remoteUrls input');
	assert.equal(await page.inputValue('#remoteUrls input'), status.url);
	assert.equal(await page.isVisible('#remoteLink'), false);
	await page.click('#remoteOff');
	await page.waitForSelector('#remoteOn:not([hidden])');
	assert.deepEqual(sent, [true, false]);
	await closeContext(page.context());
});

test('TailscaleでのこのPCの名前が変わったら、前のURLを示して知らせ、ボタンを押すと新しいURLを出すこと', async () => {
	const page = await openPage();
	const base = { canChange: true, pending: [], devices: [], urls: [], url: '' };
	await page.route('**/api/remote', (route) => route.fulfill({
		json: route.request().method() === 'POST' ? { ...base, status: 'on', url: 'https://new.example.ts.net/' } : { ...base, status: 'renamed', oldUrl: 'https://old.example.ts.net/' },
	}));
	await page.evaluate(() => openRemote());
	await page.waitForSelector('#dlgRemote[open]');
	assert.match(await page.textContent('#remoteText'), /名前が変わったため、今までのURL\(https:\/\/old\.example\.ts\.net\/\)では開けません/);
	assert.equal(await page.isVisible('#remoteOff'), false);
	assert.equal(await page.isVisible('#remoteUrls input'), false);
	await page.click('#remoteOn');
	await page.waitForSelector('#remoteUrls input');
	assert.equal(await page.inputValue('#remoteUrls input'), 'https://new.example.ts.net/');
	assert.equal(await page.isVisible('#remoteOn'), false);
	await closeContext(page.context());
});

test('AIがつなぐと、上の帯に数を出し、一覧に、名乗った名前と最後の操作を表示すること', async () => {
	const page = await openPage();
	const { origin, searchParams } = new URL(gui.url);
	const send = (body) => fetch(`${origin}/mcp`, { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${searchParams.get('token')}` }, body: JSON.stringify({ jsonrpc: '2.0', id: 1, ...body }) });
	assert.equal((await send({ method: 'initialize', params: { protocolVersion: '2025-06-18', clientInfo: { name: '<b>test</b>', version: '1' } } })).status, 200);
	assert.equal((await send({ method: 'tools/call', params: { name: 'list_keywords', arguments: {} } })).status, 200);
	await page.click('#btnConnection');
	assert.equal((await page.textContent('#btnConnection')).trim(), '接続中 1');
	const row = await page.textContent('#connectionList .is-active');
	assert.match(row, /このPC/);
	// 名乗った名前は、文字として表示する
	assert.match(row, /<b>test<\/b>/);
	assert.match(row, /最後の操作: .+ \(1分以内\)/);
	assert.equal(await page.isVisible('#connectionPending'), false);
	await page.click('#connectionRemote');
	await page.waitForSelector('#dlgRemote[open]');
	assert.equal(await page.isVisible('#dlgConnection'), false);
	await closeContext(page.context());
});

test('「操作の記録」で、AIがしたことを表示し、絞り込めること', async () => {
	const page = await openPage();
	const { origin, searchParams } = new URL(gui.url);
	const send = (name, args) => fetch(`${origin}/mcp`, { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${searchParams.get('token')}` }, body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name, arguments: args } }) });
	await send('list_keywords', {});
	await send('search_saved_videos', { query: '<i>x</i>' });
	await send('search_saved_videos', { query: '<i>x</i>' });
	await send('stop_download', {});
	await page.click('#btnConnection');
	await page.click('#connectionTabs [data-view=log]');
	// 検索した言葉は、文字として表示する。続けた同じ操作は、1件にまとめる
	const row = page.locator('#activityList li', { hasText: '<i>x</i>' });
	await row.first().waitFor();
	assert.equal(await row.count(), 1);
	assert.match(await row.textContent(), /2回/);
	assert.equal(await page.isVisible('#connectionList'), false);
	await page.click('#activityFilter [data-filter=change]');
	await row.waitFor({ state: 'detached' });
	assert.match(await page.textContent('#activityList'), /ダウンロードを止める.*できませんでした/);
	await page.click('#activityFilter [data-filter=screen]');
	await page.waitForSelector('#activityList > p');
	await closeContext(page.context());
});

// 「AIとつなぐ」でダウンロードした、Claude用の配布ファイルを展開する
async function getBundle(page, selector, name) {
	const [download] = await Promise.all([page.waitForEvent('download'), page.click(selector)]);
	assert.equal(download.suggestedFilename(), 'TVerRec.mcpb');
	const zip = path.join(root, `${name}.zip`);
	await download.saveAs(zip);
	const dir = path.join(root, name);
	const quote = (text) => `'${text.replace(/'/g, "''")}'`;
	spawnSync(process.env.PWSH || 'pwsh', ['-NoProfile', '-Command', `Expand-Archive -LiteralPath ${quote(zip)} -DestinationPath ${quote(dir)}`]);
	return dir;
}

// Claudeのアプリの代わりに、配布ファイルの中継を動かし、要求を1つずつ送って、応答を返す
async function askBundle(dir, messages) {
	const child = spawn(process.execPath, [path.join(dir, 'server.js')]);
	let output = '';
	child.stdout.on('data', (data) => { output += data; });
	const exited = new Promise((resolve) => child.on('close', resolve));
	for (const message of messages) child.stdin.write(`${JSON.stringify({ jsonrpc: '2.0', ...message })}\n`);
	child.stdin.end();
	assert.equal(await exited, 0);
	return output.trim().split('\n').map((line) => JSON.parse(line)).sort((a, b) => a.id - b.id);
}

const askAll = [
	{ id: 1, method: 'initialize', params: { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'test', version: '1' } } },
	{ method: 'notifications/initialized' },
	{ id: 2, method: 'tools/list' },
	{ id: 3, method: 'tools/call', params: { name: 'get_status', arguments: {} } },
];

test('このPCのClaude用の配布ファイルをダウンロードして動かすと、起動中のTVerRecにつながること', async () => {
	const page = await openPage();
	await page.click('#btnMcp');
	const dir = await getBundle(page, '#mcpLocal a[download]', 'bundle-local');
	const answers = await askBundle(dir, askAll);
	assert.deepEqual(answers.map(({ id }) => id), [1, 2, 3]);
	assert.equal(answers[0].result.serverInfo.name, 'tverrec');
	assert.ok(answers[1].result.tools.length > 30);
	assert.equal(answers[2].result.isError, false);
	await closeContext(page.context());
});

test('ほかの端末のClaude用の中継は、TVerRecの応答をそのまま返し、つながらないときは、一覧と理由を返すこと', async () => {
	const page = await openPage();
	await page.click('#btnMcp');
	const dir = await getBundle(page, '#mcpLocal a[download]', 'bundle-remote');
	await closeContext(page.context());
	// TVerRecの代わり。送られてきた要求を覚えて、決めた応答を返す
	const requests = [];
	let reply = (message) => [200, JSON.stringify({ jsonrpc: '2.0', id: message.id, result: { echo: message.method } })];
	const server = http.createServer((request, response) => {
		let body = '';
		request.on('data', (data) => { body += data; });
		request.on('end', () => {
			const message = JSON.parse(body);
			requests.push({ headers: request.headers, message });
			const answer = message.id === undefined ? [202, ''] : reply(message);
			if (answer) response.writeHead(answer[0]).end(answer[1]);
		});
	});
	await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
	fs.writeFileSync(path.join(dir, 'config.json'), JSON.stringify({ url: `http://127.0.0.1:${server.address().port}/mcp`, token: 'aikotoba' }));
	try {
		let answers = await askBundle(dir, askAll);
		// Dockerで動いているTVerRecにつなぐファイルには、合言葉が入っている
		assert.equal(requests[0].headers.authorization, 'Bearer aikotoba');
		assert.deepEqual(answers.map(({ result }) => result.echo), ['initialize', 'tools/list', 'tools/call']);
		assert.equal(requests.length, 4);
		// 2026-07-28版では、ヘッダーにも同じ内容を付ける
		const meta = { 'io.modelcontextprotocol/protocolVersion': '2026-07-28', 'io.modelcontextprotocol/clientCapabilities': {} };
		await askBundle(dir, [{ id: 1, method: 'tools/call', params: { name: 'get_status', arguments: {}, _meta: meta } }]);
		const { headers } = requests.at(-1);
		assert.equal(headers['mcp-protocol-version'], '2026-07-28');
		assert.equal(headers['mcp-method'], 'tools/call');
		assert.equal(Buffer.from(headers['mcp-name'].slice(9, -2), 'base64').toString(), 'get_status');
		// まだ許可されていないとき
		reply = () => [403, JSON.stringify({ jsonrpc: '2.0', error: { code: 403, message: '許可を待っています' } })];
		answers = await askBundle(dir, askAll);
		assert.equal(answers[0].result.protocolVersion, '2025-06-18');
		assert.ok(answers[1].result.tools.length > 30);
		assert.equal(answers[2].result.isError, true);
		assert.equal(answers[2].result.content[0].text, '許可を待っています');
		// TVerRecが起動していないと、Tailscaleが502を返す
		reply = () => [502, ''];
		answers = await askBundle(dir, askAll);
		assert.match(answers[2].result.content[0].text, /Tailscaleにつながっているか/);
		// 知らない名前の要求には、JavaScriptにもとからある名前(constructorなど)でも、知らないと答える
		answers = await askBundle(dir, [{ id: 1, method: 'unknown' }, { id: 2, method: 'constructor' }]);
		assert.deepEqual(answers.map(({ error }) => error?.code), [-32601, -32601]);
		// TVerRecが答えないままでも、つなぐときの要求には、Claudeが待つのをやめる前に応答を返す
		const started = Date.now();
		reply = () => null;
		answers = await askBundle(dir, askAll.slice(0, 3));
		assert.equal(answers[0].result.serverInfo.name, 'tverrec');
		assert.ok(Date.now() - started < 4000);
	} finally { server.closeAllConnections(); await new Promise((resolve) => server.close(resolve)); }
	// Tailscaleにつながっていないとき
	const answers = await askBundle(dir, askAll);
	assert.equal(answers[0].result.serverInfo.name, 'tverrec');
	assert.match(answers[2].result.content[0].text, /Tailscaleにつながっているか/);
});

test('保存した番組を、言葉で絞り込んで、視聴済みにできること', async () => {
	const [name, other] = ['印を付ける番組 第1話', '絞り込みで隠れる番組 第1話'];
	for (const title of [name, other]) fs.writeFileSync(path.join(root, 'save', `${title}.mp4`), 'x');
	const page = await openPage();
	await page.click('#btnVideo');
	await page.waitForFunction(() => !document.getElementById('videoRefresh').disabled);
	await page.click('#videoRefresh');
	await page.waitForFunction((text) => !document.getElementById('videoRefresh').disabled && document.getElementById('videoList').textContent.includes(text), other);
	await page.fill('#videoFilter', '印を付ける');
	await page.waitForFunction((text) => !document.getElementById('videoList').textContent.includes(text), other);
	await page.locator('.video-item', { hasText: name }).click();
	await Promise.all([page.waitForResponse((answer) => answer.url().endsWith('/api/videos/watch') && answer.request().method() === 'POST'), page.click('#videoWatched')]);
	await page.waitForFunction((text) => /視聴済み/.test([...document.querySelectorAll('.video-item')].find((item) => item.textContent.includes(text)).textContent), name);
	assert.match(fs.readFileSync(path.join(root, 'db', 'watch_history.csv'), 'utf8'), new RegExp(`"${name}".*"watched"`));
	await closeContext(page.context());
});

test('画面で、スクリプトのエラーが起きていないこと', () => {
	assert.deepEqual(pageErrors, []);
});
