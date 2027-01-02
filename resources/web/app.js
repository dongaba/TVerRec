// TVerRec ブラウザー版GUI
'use strict';

const $ = (id) => document.getElementById(id);
const el = (tag, props = {}, children = []) => {
	const node = Object.assign(document.createElement(tag), props);
	for (const child of [].concat(children)) node.append(child);
	return node;
};

// 画面の文言は、すべてTVerRecから受け取る(resources/lang/messages.json)。受け取る前に接続できなかったときの文言だけ、ここに持つ
const CONNECT_FAILED = 'TVerRecに接続できません。TVerRecを起動し直してください。\nCannot connect to TVerRec. Start TVerRec again.';

const state = { labels: {}, gen: 0, seq: 0, running: '', logLimit: 0, fails: 0, stopped: false, sendingInput: false, setting: null };

// メッセージのキーから文言を得る。文言の{0}・{1}…は、valuesに順に置き換える
function label(key, ...values) {
	const text = state.labels[key] || key;
	return text.replace(/\{(\d)\}/g, (mark, index) => (values[index] === undefined ? mark : values[index]));
}

// 裏で動いている処理を待つ間の表示。文の前に回る印を、中身が空の一覧には、流れる仮の枠を出す(見た目はapp.cssのis-busy)
function setBusy(isBusy, ...ids) { for (const id of ids) $(id).classList.toggle('is-busy', isBusy); }

// いま押したボタン。押してすぐに始まる要求の返事が遅いときに、そのボタンに回る印を出す
const BUSY_DELAY = 300;
let pressed = null;

document.addEventListener('click', (event) => {
	// 画面の切り替えと期間の選択は、移った先の画面に表示を出すので、除く
	pressed = event.target.closest?.('button:not(.theme-switch *, #btnMain, #btnVideo, #btnStats)') || null;
	setTimeout(() => { pressed = null; }, 0);
}, true);

async function api(...request) {
	const button = pressed;
	if (!button) return callApi(...request);
	const timer = setTimeout(() => button.classList.add('is-busy'), BUSY_DELAY);
	try { return await callApi(...request); } finally { clearTimeout(timer); button.classList.remove('is-busy'); }
}

async function callApi(method, path, body, isKeepAlive = false) {
	// X-TVerRecヘッダーは、この画面からの要求であることを示す(TVerRecは、このヘッダーの無い変更の要求を断る)
	const options = { method, cache: 'no-store', headers: { 'X-TVerRec': '1' }, keepalive: isKeepAlive };
	if (body !== undefined) { options.headers['Content-Type'] = 'application/json'; options.body = JSON.stringify(body); }
	const response = await fetch(path, options);
	const isJson = (response.headers.get('content-type') || '').includes('json');
	const data = isJson ? await response.json() : { error: await response.text() };
	if (!response.ok) throw Object.assign(new Error(data.error || response.statusText), { status: response.status, data });
	return data;
}

// ---------------------------------------------------------------- 配色(OSに合わせる、ライト、ダーク)
// 選んだ配色は、このブラウザーに覚えさせる(PCごとに好みが違ってよいように、TVerRecの設定ファイルには書かない)
const THEME_KEY = 'tverrec.theme';
const darkQuery = window.matchMedia('(prefers-color-scheme: dark)');

function readTheme() {
	// ブラウザーの設定で保存が使えないときは、OSに合わせる
	try { const saved = localStorage.getItem(THEME_KEY); return (saved === 'light' || saved === 'dark') ? saved : 'auto'; }
	catch (error) { return 'auto'; }
}

let themeChoice = readTheme();

function applyTheme() {
	document.documentElement.dataset.theme = themeChoice === 'auto' ? (darkQuery.matches ? 'dark' : 'light') : themeChoice;
	for (const button of document.querySelectorAll('[data-theme-choice]')) button.setAttribute('aria-pressed', String(button.dataset.themeChoice === themeChoice));
}

function chooseTheme(choice) {
	themeChoice = choice;
	// 保存できないときも、このタブを開いている間は、選んだ配色で表示する
	try { if (choice === 'auto') localStorage.removeItem(THEME_KEY); else localStorage.setItem(THEME_KEY, choice); }
	catch (error) { /* 表示だけを切り替える */ }
	applyTheme();
}

// このスクリプトは、HTMLのheadで読み込む。画面を描く前に配色を決めて、違う配色が一瞬見えるのを防ぐ
applyTheme();
// OSの配色が変わったときと、ほかのタブで配色を選び直したときに、表示を合わせる
darkQuery.addEventListener('change', applyTheme);
window.addEventListener('storage', (event) => { if (event.key === THEME_KEY || event.key === null) { themeChoice = readTheme(); applyTheme(); } });

function showMessage(text) { $('messageText').textContent = text; $('dlgMessage').showModal(); }
function showOverlay(text) { $('overlayText').textContent = text; $('overlay').hidden = false; }

// ---------------------------------------------------------------- ラベル
// ラベルのキーと、その文字の前に付けるアイコン(絵は index.html の symbol)。
// btnで始まるラベルは、Windowsの専用ウィンドウのGUIと共用で、先頭に絵文字が付いている。この画面では、絵文字を外して、アイコンに置き換える
const ICONS = {
	btnLoop: 'loop', btnSingle: 'download', btnBulk: 'download-all', btnListGen: 'list-update', btnList: 'list-download',
	btnDelete: 'trash', btnValidate: 'verify', btnMove: 'folder-move', WebMoveOpen: 'folder-move', btnRepair: 'captions', WebProposalOpen: 'ai', WebProposalCleanupYes: 'trash', WebProposalIgnoreYes: 'exclude', WebProposalSettingYes: 'settings', WebProposalNo: 'close',
	btnWorkOpen: 'folder-work', btnDownloadOpen: 'folder-download', btnSaveOpen: 'folder-save',
	btnKeywordOpen: 'search', btnIgnoreOpen: 'exclude', btnListOpen: 'table', btnHistoryOpen: 'history', btnUserSettingOpen: 'settings-file',
	WebStatsOpen: 'chart', WebStatsOk: 'ok', WebStatsNg: 'error', WebStatsMissing: 'warning', WebStatsPending: 'pending', WebStatsNoRecord: 'warning',
	WebTabMain: 'download', WebVideoOpen: 'play', WebVideoWatched: 'check', WebVideoNotPlayable: 'warning', WebVideoRefresh: 'loop', WebVideoRebuild: 'list-update', WebVideoRebuildStart: 'list-update', McpBundleGet: 'download', McpLmStudioAdd: 'external', WebVodOpen: 'history', WebNetflixLink: 'external', WebPrimeLink: 'external', WebVodFile: 'folder', WebVodSave: 'check', WebVodUndo: 'undo', WebRemoteOpen: 'devices', WebConnAllow: 'check', WebRemoteCopy: 'copy', WebRemoteAllow: 'check', WebRemoteAllowAi: 'ai', McpOpen: 'ai', McpCopy: 'copy',
	btnWiki: 'book', WebWizardOpen: 'guide', WebContainerOpen: 'info', btnSetting: 'settings', btnExit: 'power',
	btnCancel: 'close', btnSave: 'save', WebSettingExpandAll: 'expand-all', WebSettingCollapseAll: 'collapse-all',
	WebLogPause: 'pause', WebLogFollow: 'latest', WebLogCopy: 'copy', WebLogCopied: 'check', btnClearLog: 'trash', WebSupportOpen: 'guide',
	WebFolderParent: 'up', WebKeywordAdded: 'check',
	WebTrialDone: 'ok', WebTrialNotFound: 'warning', WebTrialFailed: 'error',
	WebNavMenu: 'nav', WebMenuFold: 'menu', WebMenuUnfold: 'menu', WebMoreJobs: 'more', WebProcSide: 'side', WebProcStack: 'stack',
	WebThemeAuto: 'display', WebThemeLight: 'sun', WebThemeDark: 'moon',
};
const SVG = 'http://www.w3.org/2000/svg';

// アイコンを作る。読み上げ用の名前(title)が無ければ、飾りとして扱う(名前は、隣の文字で伝わる)
function buildIcon(name, title = '') {
	const svg = document.createElementNS(SVG, 'svg');
	const use = document.createElementNS(SVG, 'use');
	use.setAttribute('href', `#i-${name}`);
	svg.setAttribute('class', 'icon');
	if (title) { svg.setAttribute('role', 'img'); svg.setAttribute('aria-label', title); } else svg.setAttribute('aria-hidden', 'true');
	svg.append(use);
	return svg;
}

// ラベルの先頭の絵文字を除く
const stripEmoji = (text) => text.replace(/^[^\p{L}\p{N}\s(]+\s+/u, '');

// 部品に、アイコンとラベルの文字を入れる。data-icon="only"の部品は、アイコンだけを表示し、文字は、マウスを乗せたときの説明と読み上げ用の名前にする
function setLabel(node, key, value) {
	const text = label(key, value);
	if (node.dataset.icon === 'only') { node.replaceChildren(buildIcon(ICONS[key])); node.title = text; node.setAttribute('aria-label', text); }
	else if (ICONS[key]) node.replaceChildren(buildIcon(ICONS[key]), el('span', { textContent: stripEmoji(text) }));
	else node.textContent = node.dataset.icon === 'none' ? stripEmoji(text) : text;
	return node;
}

function applyLabels() {
	for (const node of document.querySelectorAll('[data-label]')) setLabel(node, node.dataset.label);
	// 処理のボタンは、アイコンを枠に、名前をその右に表示する(説明は、上のdata-labelで表示している)
	for (const node of document.querySelectorAll('[data-job]')) {
		node.querySelector('.chip').replaceChildren(buildIcon(ICONS[node.dataset.job]));
		node.querySelector('.job-name').textContent = stripEmoji(label(node.dataset.job));
	}
	for (const node of document.querySelectorAll('[data-aria-label]')) node.setAttribute('aria-label', label(node.dataset.ariaLabel));
	for (const node of document.querySelectorAll('[data-placeholder]')) node.placeholder = label(node.dataset.placeholder);
	$('tbOutText').dataset.empty = label('WebLogEmpty');
}

// ---------------------------------------------------------------- 実行ログと状態
// 実行ログの自動スクロール。''なら、新しい行に合わせて動かす。'scroll'は、上にさかのぼったので止めている(一番下に戻ると再開する)、
// 'button'は、「スクロールを止める」を押したので止めている(「最新行へ」を押すまで再開しない)
const logView = { pause: '', top: 0 };
const isAtBottom = (box) => box.scrollHeight - box.scrollTop - box.clientHeight < 40;

function setLogPause(pause) {
	logView.pause = pause;
	$('logPause').setAttribute('aria-pressed', String(Boolean(pause)));
	$('logFollow').setAttribute('aria-pressed', String(!pause));
	if (!pause) { const box = $('tbOutText'); box.scrollTop = box.scrollHeight; }
}

function onLogScroll() {
	const box = $('tbOutText');
	// 設定画面などに切り替えて、表示していない間は、位置が0になるので見ない
	if (!box.clientHeight) return;
	const isUp = box.scrollTop < logView.top;
	logView.top = box.scrollTop;
	if (!logView.pause && isUp && !isAtBottom(box)) setLogPause('scroll');
	else if (logView.pause === 'scroll' && isAtBottom(box)) setLogPause('');
}

async function copyLog() {
	const box = $('tbOutText');
	const text = [...box.children].map((line) => line.textContent).join('\n');
	try {
		await navigator.clipboard.writeText(text);
		setLabel($('logCopy'), 'WebLogCopied');
		setTimeout(() => setLabel($('logCopy'), 'WebLogCopy'), 2000);
	} catch (error) {
		// コピーできない環境では、すべて選択した状態にして、手でコピーできるようにする
		getSelection().selectAllChildren(box);
		showMessage(label('WebLogCopyFailed'));
	}
}

function appendLogs(logs, box, isFollowing) {
	const fragment = document.createDocumentFragment();
	for (const log of logs) {
		const text = log.t === 'Output' ? log.m : `${log.t}: ${log.m}`;
		fragment.append(el('div', { className: `t-${log.t}`, textContent: text }));
	}
	box.append(fragment);
	const top = box.scrollTop;
	const height = box.scrollHeight;
	if (state.logLimit > 0) { while (box.childElementCount > state.logLimit) box.firstElementChild.remove(); }
	if (isFollowing) box.scrollTop = box.scrollHeight;
	// 止めている間に、上限を超えた古い行を上から消したときは、その分だけ戻して、読んでいる行を動かさない
	else if (box.scrollHeight < height) box.scrollTop = top - (height - box.scrollHeight);
}

// 届いた実行ログを表示する
function showLogs(data) {
	if (data.gen !== state.gen) { $('tbOutText').replaceChildren(); state.gen = data.gen; state.seq = 0; setLogPause(''); $('supportHint').hidden = true; }
	// 処理が始まったら、止めていても、最新行に追いつく(始まったことが見えるように)
	if (data.running && !state.running && logView.pause) setLogPause('');
	// 定期確認と、操作の直後の確認が重なっても、同じ行を2回表示しないよう、受け取り済みの行は除く
	const logs = data.logs.filter((log) => log.s > state.seq);
	if (logs.length) { appendLogs(logs, $('tbOutText'), !logView.pause); logView.top = $('tbOutText').scrollTop; }
	// エラーが出たら、原因を調べるための情報の集め方を案内する(ログを消すまで出しておく)
	if (logs.some((log) => log.t === 'Error')) $('supportHint').hidden = false;
	if (logs.length && wizard.trial) appendLogs(logs, $('trialLog'), isAtBottom($('trialLog')));
	$('logCopy').disabled = !$('tbOutText').childElementCount;
	state.seq = Math.max(state.seq, data.seq);
}

// 実行中の処理に合わせて、処理のボタンと強制停止ボタンを切り替える
function showRunning(running) {
	const busy = Boolean(running);
	for (const button of document.querySelectorAll('[data-job]')) {
		button.disabled = busy;
		button.classList.toggle('is-running', button.dataset.job === running);
	}
	$('btnKillAll').disabled = !busy;
	document.title = busy ? '▶ TVerRec' : 'TVerRec';
}

function showStatus(data) {
	// 何も実行していないときは、次にすることを案内する
	const status = data.status ? stripEmoji(data.status) : label('WebStatusIdle');
	// 同じ内容を書き直すと、読み上げソフトが何度も読むので、変わったときだけ書く
	if ($('lblStatus').textContent !== status || $('statusRow').dataset.kind !== data.statusKind) $('lblStatus').replaceChildren(...(data.statusKind === 'failed' ? [buildIcon('error'), ' '] : []), status);
	$('lblStatus').classList.toggle('is-idle', !data.status);
	$('statusRow').dataset.kind = data.statusKind;
}

// 「終わったらPCの電源を切る」。実行中だけ選べる。処理が終わったあとは、電源を切るまでの秒数と、取り消すボタンを出す
function showPowerOff(data) {
	const { on, sec } = data.powerOff;
	const isWaiting = sec !== null;
	$('powerOff').hidden = !state.canPowerOff || !data.running;
	if (!state.sendingPowerOff) $('powerOffCheck').checked = on;
	$('powerOffCancel').hidden = !isWaiting;
	if (isWaiting) $('lblStatus').textContent = label('WebPowerOffCountdown', sec);
}

async function setPowerOff(on) {
	state.sendingPowerOff = true;
	try { await api('POST', '/api/poweroff', { on }); } catch (error) { showMessage(error.message); }
	state.sendingPowerOff = false;
	try { await refresh(); } catch (error) { /* 定期確認に任せる */ }
}

// 残り時間(「1時間5分」など)と、終わる時刻。日付が変わるときは、日付も付ける
function describeEnd(endAt) {
	const minutes = Math.ceil((endAt - Date.now()) / 60000);
	const end = new Date(endAt);
	const sameDay = end.toDateString() === new Date().toDateString();
	const clock = end.toLocaleString(document.documentElement.lang, { ...(sameDay ? {} : { month: 'numeric', day: 'numeric' }), hour: 'numeric', minute: '2-digit' });
	return [minutes < 60 ? label('WebProgressMinutes', minutes) : label('WebProgressHours', Math.floor(minutes / 60), minutes % 60), clock];
}

// 実行中の処理の進み具合と、終わる見込み。件数の分からない処理では、処理の名前だけを表示する
function showWorkProgress(progress) {
	$('workProgress').hidden = !progress;
	$('statusCount').textContent = progress?.count || '';
	if (!progress) return;
	const parts = [progress.text, progress.count];
	if (progress.endAt && progress.endAt <= Date.now()) { if (!progress.waiting) parts.push(label('WebProgressSoon')); }
	else if (progress.endAt) parts.push(label(progress.waiting ? 'WebProgressNext' : 'WebProgressRemain', ...describeEnd(progress.endAt)));
	else if (progress.count) parts.push(label('WebProgressCalculating'));
	$('workProgressText').textContent = parts.filter(Boolean).join(' · ');
	$('workProgressBar').hidden = !progress.count;
	$('workProgressBar').value = progress.rate;
}

// ダウンロードの速度(「82 Mbps」の形)。単位は、ダウンロード帯域制限の設定に合わせる
function formatSpeed(bps) {
	const mbps = bps / 1000000;
	return `${mbps >= 10 ? Math.round(mbps) : mbps.toFixed(1)} Mbps`;
}

// 速度の合計と、ダウンロード中の本数。分からない間は表示しない
function showSpeed(speed) {
	$('speed').hidden = !speed;
	if (!speed) return;
	$('speed').title = label('WebSpeedHint');
	$('speedValue').textContent = formatSpeed(speed.bps);
	$('speedCount').textContent = label('WebSpeedCount', speed.count);
}

// ---------------------------------------------------------------- メイン画面の並べ方(左のメニューをたたむ、実行中のプロセスの位置)
// 選んだ並べ方は、配色と同じように、このブラウザーに覚えさせる
const MENU_KEY = 'tverrec.menu';
const LAYOUT_KEY = 'tverrec.layout';
const STATUS_KEY = 'tverrec.status';
const LINK_KEY = 'tverrec.links';
const MORE_KEY = 'tverrec.more';
const layoutChoice = { isCompact: false, isStack: false, isFolded: false, isLinkOpen: false, more: '' };
// moreは、基本の操作のほかの処理を、たたんでいるか('folded')、広げているか('open')。前から使っている人は空で、すべての処理をそのまま見せる
// 縦に並べる狭い画面(iPadの縦向きなど)では、たたんだメニューを、アイコンの帯にする(app.css)。左右に並べるのは、実行ログの幅も十分に残るときだけにする
const menuQuery = window.matchMedia('(min-width: 901px)');
const phoneQuery = window.matchMedia('(max-width: 600px)');
const sideQuery = window.matchMedia('(min-width: 1400px)');
const compactSideQuery = window.matchMedia('(min-width: 1040px)');

function applyLayout() {
	const { isCompact } = layoutChoice;
	const canSide = menuQuery.matches && $('processPanel').open && (isCompact ? compactSideQuery : sideQuery).matches;
	$('viewMain').classList.toggle('is-compact', isCompact);
	$('viewMain').classList.toggle('is-side', canSide && !layoutChoice.isStack);
	$('processLayout').hidden = !canSide;
	for (const [layout, name] of [['side', label('WebProcSide')], ['stack', label('WebProcStack')]]) {
		const button = document.querySelector(`[data-layout=${layout}]`);
		button.setAttribute('aria-pressed', String((layout === 'stack') === layoutChoice.isStack));
		button.title = name;
		button.replaceChildren(buildIcon(layout, name));
	}
	const fold = $('menuFold');
	fold.setAttribute('aria-expanded', String(!isCompact));
	fold.title = label(isCompact ? 'WebMenuUnfold' : 'WebMenuFold');
	// スマートフォンの幅では、見出しの形にする(app.css)
	fold.replaceChildren(...(phoneQuery.matches ? [label('WebMenuTitle')] : [buildIcon('menu', fold.title)]));
	$('viewMain').classList.toggle('is-guided', layoutChoice.more !== '');
	$('viewMain').classList.toggle('is-basic', layoutChoice.more === 'folded');
	$('moreFold').setAttribute('aria-expanded', String(layoutChoice.more === 'open'));
	$('linkGroup').classList.toggle('is-open', layoutChoice.isLinkOpen);
	$('linkFold').setAttribute('aria-expanded', String(layoutChoice.isLinkOpen));
	$('statusRow').classList.toggle('is-folded', layoutChoice.isFolded);
	$('statusFold').setAttribute('aria-expanded', String(!layoutChoice.isFolded));
	$('statusFold').title = label(layoutChoice.isFolded ? 'WebStatusUnfold' : 'WebStatusFold');
	$('statusFold').setAttribute('aria-label', $('statusFold').title);
	$('menuTip').hidden = true;
}

function saveLayout(key, value) {
	try { localStorage.setItem(key, value); } catch (error) { /* 保存できないブラウザーでは、覚えないだけ */ }
	applyLayout();
}

// 新しく入れた人には、はじめは基本の操作(ループ実行、個別・一括ダウンロード、キーワード)だけを見せる。一度決めたら、そのブラウザーでは変えない
function startBasic() {
	if (layoutChoice.more) return;
	layoutChoice.more = 'folded';
	saveLayout(MORE_KEY, layoutChoice.more);
}

// たたんだメニューのボタンの名前と説明を、ボタンの右に表示する
function showMenuTip(event) {
	const button = event.target.closest('#controls .group .btn');
	// 縦に並べる狭い画面では、ボタンの右に場所がないので、出さない
	const isShown = Boolean(button) && menuQuery.matches && $('viewMain').classList.contains('is-compact');
	$('menuTip').hidden = !isShown;
	if (!isShown) return;
	const box = button.getBoundingClientRect();
	$('menuTip').style.top = `${box.top + box.height / 2}px`;
	$('menuTip').replaceChildren(...(button.dataset.job
		? [el('strong', { textContent: button.querySelector('.job-name').textContent }), el('span', { textContent: button.querySelector('.job-desc').textContent })]
		: [button.textContent]));
}

function bindLayout() {
	try {
		layoutChoice.isCompact = localStorage.getItem(MENU_KEY) === 'compact';
		layoutChoice.isStack = localStorage.getItem(LAYOUT_KEY) === 'stack';
		layoutChoice.isLinkOpen = localStorage.getItem(LINK_KEY) === 'open';
		layoutChoice.isFolded = localStorage.getItem(STATUS_KEY) === 'folded';
		const more = localStorage.getItem(MORE_KEY);
		layoutChoice.more = ['folded', 'open'].includes(more) ? more : '';
	} catch (error) { /* はじめの並べ方にする */ }
	$('moreFold').addEventListener('click', () => { layoutChoice.more = layoutChoice.more === 'open' ? 'folded' : 'open'; saveLayout(MORE_KEY, layoutChoice.more); });
	$('linkFold').addEventListener('click', () => { layoutChoice.isLinkOpen = !layoutChoice.isLinkOpen; saveLayout(LINK_KEY, layoutChoice.isLinkOpen ? 'open' : ''); });
	$('statusFold').addEventListener('click', () => { layoutChoice.isFolded = !layoutChoice.isFolded; saveLayout(STATUS_KEY, layoutChoice.isFolded ? 'folded' : ''); });
	$('menuFold').addEventListener('click', () => { layoutChoice.isCompact = !layoutChoice.isCompact; saveLayout(MENU_KEY, layoutChoice.isCompact ? 'compact' : ''); });
	for (const button of document.querySelectorAll('[data-layout]')) button.addEventListener('click', () => { layoutChoice.isStack = button.dataset.layout === 'stack'; saveLayout(LAYOUT_KEY, button.dataset.layout); });
	for (const type of ['pointerover', 'focusin']) $('controls').addEventListener(type, showMenuTip);
	for (const type of ['pointerleave', 'focusout', 'scroll', 'click']) $('controls').addEventListener(type, () => { $('menuTip').hidden = true; });
	for (const query of [menuQuery, phoneQuery, sideQuery, compactSideQuery]) query.addEventListener('change', applyLayout);
	applyLayout();
}

// ---------------------------------------------------------------- 上のメニュー(スマートフォンの幅では、主な画面のほかを、右上のボタンで開く)
function toggleNav(isOpen) {
	$('navMore').classList.toggle('is-open', isOpen);
	$('navToggle').setAttribute('aria-expanded', String(isOpen));
}

// 配色の切り替えは、スマートフォンの幅では、メニューの中に移す
function applyNav() {
	const hasNav = !document.querySelector('.top-nav').hidden;
	const brand = document.querySelector('.brand');
	brand.classList.toggle('has-nav', hasNav);
	(hasNav && phoneQuery.matches ? $('navMore') : brand).append($('themeSwitch'));
	toggleNav(false);
}

function bindNav() {
	$('navToggle').addEventListener('click', () => toggleNav($('navToggle').getAttribute('aria-expanded') !== 'true'));
	// メニューの外か、メニューの項目を押したら閉じる。配色は、見比べながら選べるように、開いたままにする
	document.addEventListener('click', (event) => {
		if (!event.target.closest('#navToggle, #themeSwitch')) toggleNav(false);
	});
	document.addEventListener('keydown', (event) => {
		if (event.key !== 'Escape' || !$('navMore').classList.contains('is-open')) return;
		toggleNav(false);
		$('navToggle').focus();
	});
	phoneQuery.addEventListener('change', applyNav);
	applyNav();
}

// ---------------------------------------------------------------- 実行中のプロセス(yt-dlpとffmpeg)
// 開いているかどうかは、このブラウザーに覚えさせる
const PROCESS_KEY = 'tverrec.process';
const processView = { loading: false };

// 経過時間(「3:05」「1:02:09」の形)
function formatElapsed(seconds) {
	const parts = [Math.floor(seconds / 60) % 60, seconds % 60];
	if (seconds >= 3600) parts.unshift(Math.floor(seconds / 3600));
	return parts.map((part, index) => (index ? String(part).padStart(2, '0') : part)).join(':');
}

function buildProcessRow(name, target, id, seconds, bps) {
	return el('div', { className: 'process-row' }, [
		el('span', { className: 'process-name', textContent: name }),
		el('span', { className: 'process-target', textContent: target, title: target }),
		...(typeof bps === 'number' ? [el('span', { className: 'process-speed', textContent: formatSpeed(bps), title: label('WebSpeedHint') })] : []),
		el('span', { className: 'process-id', textContent: id ? `PID ${id}` : '' }),
		el('span', { className: 'process-time', textContent: seconds === undefined ? '' : formatElapsed(seconds) }),
	]);
}

// 親の下に、そのプロセスが起動したものを、字下げして並べる
function buildProcessTree(processes, all) {
	return el('ul', {}, processes.map((item) => {
		const children = all.filter((child) => child.parent === item.id);
		return el('li', {}, [buildProcessRow(item.name, item.target, item.id, item.seconds, item.bps), ...(children.length ? [buildProcessTree(children, all)] : [])]);
	}));
}

function showProcesses(data) {
	const all = data.processes;
	// 親が一覧にないものは、いちばん上に並べる
	const tops = all.filter((item) => !all.some((parent) => parent.id === item.parent));
	const groups = [['WebProcGui', data.id, tops.filter((item) => item.own)], ['WebProcOther', 0, tops.filter((item) => !item.own)]];
	const lists = groups.filter(([, , items]) => items.length).map(([key, id, items]) => el('ul', {}, el('li', {}, [buildProcessRow(label(key), '', id), buildProcessTree(items, all)])));
	$('processCount').textContent = all.length || '';
	$('processTree').replaceChildren(...(lists.length ? lists : [label('WebProcNone')]));
}

// 開いていて、画面が見えている間だけ、調べる(プロセスを調べるのは、状態の確認より重いため)
async function updateProcesses() {
	if (processView.loading || state.stopped || !$('processPanel').open || $('viewMain').hidden || document.hidden) return;
	processView.loading = true;
	try { showProcesses(await api('GET', '/api/processes')); }
	catch (error) { $('processCount').textContent = ''; $('processTree').replaceChildren(label('WebProcError')); }
	processView.loading = false;
}

function toggleProcesses() {
	const isOpen = $('processPanel').open;
	try { localStorage.setItem(PROCESS_KEY, isOpen ? 'open' : ''); } catch (error) { /* 保存できないブラウザーでは、覚えないだけ */ }
	if (!isOpen) $('processCount').textContent = '';
	applyLayout();
	updateProcesses();
}

function bindProcess() {
	$('processPanel').addEventListener('toggle', toggleProcesses);
	try { $('processPanel').open = localStorage.getItem(PROCESS_KEY) === 'open'; } catch (error) { /* 閉じたままにする */ }
	setInterval(updateProcesses, 3000);
}

// 個別ダウンロードのURL入力欄。入力待ちの間だけ、実行ログの上に表示する(実行ログと強制停止ボタンは、そのまま使える)
function showInputPanel(isInput) {
	const panel = $('inputPanel');
	const waiting = isInput && !state.sendingInput;
	if (waiting && panel.hidden) { $('inputUrls').value = ''; panel.hidden = false; $('inputUrls').focus(); }
	if (!waiting && !panel.hidden) panel.hidden = true;
}

function applyState(data) {
	showLogs(data);
	state.running = data.running;
	showRunning(data.running);
	updateNav();
	showStatus(data);
	showPowerOff(data);
	showWorkProgress(data.progress);
	showSpeed(data.speed);
	showInputPanel(data.input);
	showProposalCount(data.proposals);
	showConnectionCount(data.connections);
	// 始めたダウンロードがすべて終わったら、入力欄の上に、続けるか終えるかの案内を出す
	$('inputDone').hidden = !data.inputDone;
	// ページを開き直したときや、ほかの端末で始めた移動も表示する
	if (data.moving && !move.isMoving) watchMove();
	showNotices(data.notices || []);
	updateTrial();
}

async function refresh() { applyState(await api('GET', `/api/state?since=${state.seq}&gen=${state.gen}`)); }

async function poll() {
	if (state.stopped) return;
	let more = false;
	try {
		const data = await api('GET', `/api/state?since=${state.seq}&gen=${state.gen}`);
		applyState(data);
		more = data.more;
		if (state.fails >= 3) $('overlay').hidden = true;
		state.fails = 0;
	} catch (error) {
		// 許可が「番組を見る」だけに変わったときは、開き直して、その画面にする
		if (error.status === 403) { state.stopped = true; location.reload(); return; }
		if (error.status === 401) { state.stopped = true; showOverlay(label('WebExpired')); return; }
		state.fails += 1;
		if (state.fails === 3) showOverlay(label('WebDisconnected'));
	}
	// 実行ログの続きが残っていれば、すぐに取りに行く。実行中は短い間隔、待機中は長い間隔で確認する
	setTimeout(poll, more ? 0 : (state.running ? 400 : 1200));
}

// ---------------------------------------------------------------- メイン画面の操作
async function runJob(name) {
	try { await api('POST', '/api/run', { name }); } catch (error) { showMessage(error.message); }
	// 次の定期確認を待たずに、すぐに状態を反映する
	try { await refresh(); } catch (error) { /* 定期確認に任せる */ }
}

async function openFolder(target) {
	try {
		const data = await api('POST', '/api/open', { target });
		// このPCの画面で開けなかったときは、フォルダの場所を表示する
		if (!data.opened) showMessage([label(data.error ? 'WebFolderOpenFailed' : 'WebFolderLocation'), ...data.paths, ...(state.isContainer ? ['', label('WebContainerFolder')] : [])].join('\n'));
	} catch (error) { showMessage(error.message); }
}

// ファイルごとの、コメントの見分け方(TVerRecがファイルを読むときの決まりに合わせる)。1つめのかっこに入った部分がコメント
const COMMENT_PATTERNS = {
	// 「#」から行末まで
	btnKeywordOpen: /(#.*)/g,
	// 行頭が「;」の行だけ(行の途中の「;」や「#」は、番組名の一部)
	btnIgnoreOpen: /^(;.*)/gm,
	// PowerShellのコメント(<# #> と、# から行末まで)。文字列の中や、単語の途中の「#」はコメントではないので、文字列と単語を先に読み飛ばす
	btnUserSettingOpen: /(<#[^]*?(?:#>|$(?![^])))|@(['"])[ \t]*\n[^]*?(?:\n\2@|$(?![^]))|'[^']*'?|"(?:[^"`]|`[^])*"?|(#.*)|(?:[^\s'"`#(){}[\];,|&<=]|`[^])(?:[^\s'"`(){}[\];,|&=]|`[^])*/g,
};

// 編集欄の後ろに重ねた表示を、今の文字に合わせて作り直す
function paintComments() {
	const text = $('fileText').value;
	const parts = [];
	let last = 0;
	for (const match of text.matchAll(COMMENT_PATTERNS[$('fileText').dataset.comments] || [])) {
		const comment = match[1] || match[3];
		if (!comment) continue;
		parts.push(text.slice(last, match.index), el('span', { textContent: comment }));
		last = match.index + comment.length;
	}
	$('fileView').firstElementChild.replaceChildren(...parts, text.slice(last));
	scrollComments();
}

function scrollComments() {
	$('fileView').firstElementChild.style.transform = `translate(${-$('fileText').scrollLeft}px, ${-$('fileText').scrollTop}px)`;
}

// 文字のまま編集するファイル(キーワード、除外リスト、ユーザー設定ファイル)を開く。noteは、場所の下に表示する説明
function showFile(name, data, note = '') {
	const isScript = data.kind === 'script';
	const remark = data.editable ? (data.exists ? '' : label('WebFileNew')) : label(isScript && !data.exists ? 'WebSettingFileNone' : 'WebFileReadOnly');
	setLabel($('fileTitle'), name);
	$('filePath').textContent = `${data.path} ${remark}`;
	const isMasked = isScript && /\*hidden-[0-9a-f]{12}\*/.test(data.text);
	$('fileNote').textContent = note || (isScript && data.editable ? `${label('WebSettingFileHint')}${isMasked ? `\n${label('WebSecretMaskedFile')}` : ''}` : '');
	$('fileNote').hidden = !$('fileNote').textContent;
	$('fileText').value = data.text;
	$('fileText').readOnly = !data.editable;
	$('fileText').dataset.comments = name;
	$('fileSave').hidden = !data.editable;
	$('fileSave').onclick = async () => {
		try {
			await api('POST', '/api/file', { name, text: $('fileText').value, stamp: data.stamp });
			$('dlgFile').close();
			// ユーザー設定ファイルで言語などを変えたときに、すぐに表示へ反映する
			if (isScript) { await loadInit(); await refresh(); }
		} catch (error) { showMessage(error.message); }
	};
	$('dlgFile').showModal();
	paintComments();
}

async function openFile(name) {
	try { showFile(name, await api('GET', `/api/file?name=${encodeURIComponent(name)}`)); }
	catch (error) { showMessage(error.message); }
}

// ---------------------------------------------------------------- 表で開くファイル(ダウンロードリスト、ダウンロード履歴)
// 先に表示する列(ここに無い列は、ファイルの順で後ろに続ける)。列の名前は、ファイルの見出しのまま表示する
const TABLE_COLUMNS = {
	btnListOpen: ['seriesName', 'seasonName', 'episodeNo', 'episodeName', 'media', 'broadcastDate', 'endTime', 'keyword', 'destination', 'ignoreWord', 'descriptionText', 'provider', 'episodeID'],
	btnHistoryOpen: ['downloadDate', 'series', 'season', 'title', 'media', 'broadcastDate', 'videoValidated', 'subtitle', 'genre', 'videoDir', 'videoName', 'videoPath'],
};
// 行は、スクロールに合わせて、この数ずつ表に足す(履歴は数万行になることがある)
const TABLE_CHUNK = 200;
const tableCollator = new Intl.Collator(undefined, { numeric: true });
const table = { name: '', data: null, records: [], header: null, rows: [], view: [], order: [], shown: 0, sort: { column: -1, direction: 0 }, hasMark: false, newestFirst: false, editing: null, confirmClose: false };
const tableRowOf = new WeakMap();

// 引用符で囲んだ項目を、開く引用符の次の位置から読む(中の "" は、引用符1つ。改行やカンマも含められる)
function parseQuoted(text, start) {
	let value = '';
	let pos = start;
	for (;;) {
		const close = text.indexOf('"', pos);
		if (close < 0) return { value: value + text.slice(pos), pos: text.length };
		value += text.slice(pos, close);
		if (text[close + 1] !== '"') return { value, pos: close + 1 };
		value += '"';
		pos = close + 2;
	}
}

// 項目を1つ読む(posは、項目のすぐ後ろの、カンマか改行の位置)
function parseField(text, start) {
	const quoted = text[start] === '"' ? parseQuoted(text, start + 1) : { value: '', pos: start };
	let pos = quoted.pos;
	while (pos < text.length && text[pos] !== ',' && text[pos] !== '\n' && text[pos] !== '\r') pos++;
	return { value: quoted.value + text.slice(quoted.pos, pos), pos };
}

// 1行分を読む
function parseRecord(text, start) {
	const first = parseField(text, start);
	const fields = [first.value];
	let pos = first.pos;
	while (text[pos] === ',') {
		const field = parseField(text, pos + 1);
		fields.push(field.value);
		pos = field.pos;
	}
	const eol = text[pos] === '\r' && text[pos + 1] === '\n' ? '\r\n' : text.charAt(pos);
	return { raw: text.slice(start, pos), eol, fields };
}

// CSVの文字を、行ごとに「元の文字(raw)・改行(eol)・項目(fields)」へ分ける。
// 変えていない行は、保存するときに元の文字のまま書くので、1文字も変わらない
function parseCsv(text) {
	const records = [];
	let pos = 0;
	while (pos < text.length) {
		const record = parseRecord(text, pos);
		records.push(record);
		pos += record.raw.length + record.eol.length;
	}
	return records;
}

const quoteCsv = (value) => `"${value.replace(/"/g, '""')}"`;
const isRowEdited = (row) => row.cells.some((cell, index) => cell !== row.orig.cells[index]);
// 保存すると、リストから無くなる行(削除する行と、履歴に移す行)
const isRowGone = (row) => row.deleted || row.moved;
const isRowChanged = (row) => isRowGone(row) || row.off !== row.orig.off || isRowEdited(row);

// 保存するときの、1行の文字。リストから無くなる行はnull
function rowText(row) {
	if (isRowGone(row)) return null;
	// 項目を書き換えた行は、すべての項目を引用符で囲んで書き直す
	if (isRowEdited(row)) return row.cells.map((cell, index) => quoteCsv(index === 0 && row.off ? `#${cell}` : cell)).join(',');
	const raw = row.record.raw;
	if (row.off === row.orig.off) return raw;
	// 「対象」を切り替えただけの行は、先頭の # を付け外しするだけで、ほかの文字は変えない
	const isQuoted = raw.startsWith('"');
	if (row.off) return isQuoted ? `"#${raw.slice(1)}` : `#${raw}`;
	return isQuoted ? `"${raw.slice(2)}` : raw.slice(1);
}

function tableText() {
	const eol = table.header.eol || '\n';
	const rowOf = new Map(table.rows.map((row) => [row.record, row]));
	const parts = [];
	for (const record of table.records) {
		const row = rowOf.get(record);
		const text = row ? rowText(row) : record.raw;
		if (text !== null) parts.push(text, record.eol || eol);
	}
	return parts.join('');
}

// 履歴に移す行だけの、見出し付きのCSV。無ければ空
function movedText() {
	const moved = table.rows.filter((row) => row.moved);
	return moved.length ? [table.header.raw, ...moved.map((row) => row.cells.map(quoteCsv).join(','))].join('\n') : '';
}

function buildTableTools(row, isEditing) {
	const td = el('td', { className: 'col-tools' });
	const button = (key, action, disabled = false) => el('button', { type: 'button', className: 'btn btn-small', textContent: label(key), disabled, onclick: action });
	if (isEditing) { td.append(button('WebTableEditDone', () => finishTableEdit(true)), button('WebTableEditCancel', () => finishTableEdit(false))); return td; }
	if (table.hasMark) {
		const check = el('input', { type: 'checkbox', checked: !row.off, disabled: isRowGone(row), title: label('WebTableTargetOn') });
		check.setAttribute('aria-label', label('WebTableTargetOn'));
		check.addEventListener('change', () => { row.off = !check.checked; touchTable(row); });
		td.append(check);
	}
	const mark = (name) => () => { row[name] = true; touchTable(row); };
	td.append(button('WebTableEdit', () => startTableEdit(row), isRowGone(row)));
	if (row.moved) td.append(el('span', { className: 'table-mark', textContent: label('WebTableMove') }));
	if (isRowGone(row)) td.append(button('WebTableRestore', () => { row.deleted = false; row.moved = false; touchTable(row); }));
	else {
		if (table.hasMark) td.append(button('WebTableMove', mark('moved')));
		td.append(button('WebTableDelete', mark('deleted')));
	}
	return td;
}

// 編集中の項目の入力欄を作る
function buildTableInput(column, value) {
	// 改行を含む項目は、改行が消えないように、複数行の入力欄にする
	const isMulti = /[\r\n]/.test(value);
	const input = el(isMulti ? 'textarea' : 'input', { value, spellcheck: false });
	if (isMulti) input.rows = 3; else input.type = 'text';
	input.dataset.column = column;
	input.setAttribute('aria-label', table.header.fields[column]);
	input.addEventListener('keydown', (event) => {
		if (event.key === 'Enter' && (!isMulti || event.ctrlKey || event.metaKey)) { event.preventDefault(); finishTableEdit(true); }
		if (event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); finishTableEdit(false); }
	});
	return input;
}

// 1つの項目の表示を作る
function buildTableCell(row, column, isEditing) {
	const value = row.cells[column] ?? '';
	if (isEditing) return el('td', { className: 'is-editing' }, buildTableInput(column, value));
	const td = el('td', { title: value });
	if (/^https?:\/\/\S+$/.test(value)) td.append(el('a', { href: value, target: '_blank', rel: 'noopener noreferrer', textContent: value }));
	else td.textContent = value;
	if (value !== (row.orig.cells[column] ?? '')) td.className = 'is-edited';
	return td;
}

// 1行分の表示を作る(作り直すときは、同じ行の要素を使い回す)
function buildTableRow(row) {
	const tr = row.node || el('tr');
	const isEditing = table.editing === row;
	tr.replaceChildren();
	tr.className = [row.deleted && 'is-deleted', row.moved && 'is-moved', row.off && 'is-off', isRowChanged(row) && 'is-changed'].filter(Boolean).join(' ');
	if (table.data.editable) tr.append(buildTableTools(row, isEditing));
	for (const column of table.order) tr.append(buildTableCell(row, column, isEditing));
	row.node = tr;
	tableRowOf.set(tr, row);
	return tr;
}

function updateTableStatus() {
	const total = table.rows.length.toLocaleString();
	const shown = table.view.length.toLocaleString();
	const changed = table.data.editable ? table.rows.filter(isRowChanged).length : 0;
	$('tableCount').textContent = table.view.length === table.rows.length ? label('WebTableCountAll', total) : label('WebTableCountShown', shown, total);
	$('tableChanges').textContent = changed ? label('WebTableChanges', changed.toLocaleString()) : '';
	$('tableChanges').classList.toggle('is-warning', table.confirmClose);
	$('tableSave').disabled = !changed;
	setLabel($('tableCancel'), !table.data.editable ? 'WebTableClose' : table.confirmClose ? 'WebTableDiscard' : 'btnCancel');
	$('tableEmpty').hidden = table.view.length > 0;
}

// 変更のあとで、その行の表示と、件数・保存ボタンを更新する
function touchTable(row) {
	table.confirmClose = false;
	row.search = null;
	buildTableRow(row);
	updateTableStatus();
}

function appendTableRows() {
	const next = table.view.slice(table.shown, table.shown + TABLE_CHUNK);
	$('tableGrid').tBodies[0].append(...next.map(buildTableRow));
	table.shown += next.length;
}

function renderTableHead() {
	const tr = el('tr');
	if (table.data.editable) tr.append(el('th', { className: 'col-tools', textContent: table.hasMark ? label('WebTableTarget') : '' }));
	for (const column of table.order) {
		const direction = table.sort.column === column ? table.sort.direction : 0;
		const th = el('th', {}, el('button', { type: 'button', textContent: `${table.header.fields[column]}${direction > 0 ? ' ▲' : direction < 0 ? ' ▼' : ''}` }));
		th.setAttribute('aria-sort', direction > 0 ? 'ascending' : direction < 0 ? 'descending' : 'none');
		// 見出しを押すたびに、昇順、降順、元の順、と切り替える
		th.firstChild.addEventListener('click', () => { table.sort = { column, direction: direction === 0 ? 1 : direction > 0 ? -1 : 0 }; applyTableView(); });
		tr.append(th);
	}
	$('tableGrid').tHead.replaceChildren(tr);
}

// 絞り込みと並べ替えをかけて、表を表示し直す
function applyTableView() {
	finishTableEdit(true);
	const words = $('tableFilter').value.toLowerCase().split(/\s+/).filter(Boolean);
	let view = table.rows.slice();
	if (words.length) {
		view = view.filter((row) => {
			row.search ??= row.cells.join('\n').toLowerCase();
			return words.every((word) => row.search.includes(word));
		});
	}
	const { column, direction } = table.sort;
	if (direction) view.sort((a, b) => direction * tableCollator.compare(a.cells[column] ?? '', b.cells[column] ?? ''));
	else if (table.newestFirst) view.reverse();
	table.view = view;
	table.shown = 0;
	renderTableHead();
	$('tableGrid').tBodies[0].replaceChildren();
	$('tableWrap').scrollTop = 0;
	appendTableRows();
	updateTableStatus();
}

function startTableEdit(row, column) {
	if (!table.data.editable || isRowGone(row) || table.editing === row) return;
	finishTableEdit(true);
	table.editing = row;
	buildTableRow(row);
	const input = row.node.querySelector(`[data-column="${column}"]`) || row.node.querySelector('[data-column]');
	if (input) { input.focus(); input.select(); }
}

function finishTableEdit(isCommit) {
	const row = table.editing;
	if (!row) return;
	if (isCommit) {
		for (const input of row.node.querySelectorAll('[data-column]')) {
			const column = Number(input.dataset.column);
			// 入力欄は改行をLFにそろえるので、書き換えていない項目は、元の文字のまま残す
			if (input.value !== (row.cells[column] ?? '').replace(/\r\n?/g, '\n')) row.cells[column] = input.value;
		}
	}
	table.editing = null;
	touchTable(row);
}

// 表示中の行(絞り込んだ結果)に、まとめて同じ操作をする
function bulkTable(action) {
	finishTableEdit(true);
	for (const row of table.view) {
		if (action === 'reset') { row.cells = row.orig.cells.slice(); row.off = row.orig.off; row.deleted = false; row.moved = false; row.search = null; }
		else if (action === 'delete') { row.deleted = true; row.moved = false; }
		else if (isRowGone(row)) continue;
		else if (action === 'move') row.moved = true;
		else row.off = action === 'off';
	}
	table.confirmClose = false;
	for (const row of table.view.slice(0, table.shown)) buildTableRow(row);
	updateTableStatus();
}

// 受け取ったファイルの内容を、表の形に読み込む。表として読めなければfalse
function readTable(name, data) {
	const records = parseCsv(data.text);
	if (!records.length || records.map((record) => record.raw + record.eol).join('') !== data.text) return false;
	const names = records[0].fields;
	const hasMark = data.editable && names[0] === 'episodeID';
	const rows = [];
	for (const record of records.slice(1)) {
		// 空行は表に出さない(保存するときは、そのまま残す)
		if (record.raw === '') continue;
		const cells = record.fields.slice();
		while (cells.length < names.length) cells.push('');
		// ダウンロードしない行は、最初の項目(episodeID)の先頭に # が付いている
		const off = hasMark && cells[0].startsWith('#');
		if (off) cells[0] = cells[0].slice(1);
		rows.push({ record, cells, off, orig: { cells: cells.slice(), off }, deleted: false, moved: false, node: null, search: null });
	}
	const first = (TABLE_COLUMNS[name] || []).map((column) => names.indexOf(column)).filter((index) => index >= 0);
	const order = first.concat(names.map((_, index) => index).filter((index) => !first.includes(index)));
	Object.assign(table, { name, data, records, header: records[0], rows, view: [], order, shown: 0, sort: { column: -1, direction: 0 }, hasMark, newestFirst: !data.editable, editing: null, confirmClose: false });
	return true;
}

// 読み込み直した表に、保存しようとしていた変更をかけ直す。元の行が見つからなかった変更の数を返す
function applyTableChanges(changes) {
	const found = new Map();
	for (const row of table.rows) { if (!found.has(row.record.raw)) found.set(row.record.raw, []); found.get(row.record.raw).push(row); }
	let lost = 0;
	for (const change of changes) {
		const row = (found.get(change.raw) || []).shift();
		if (!row) { lost++; continue; }
		Object.assign(row, { cells: change.cells.slice(), off: change.off, deleted: change.deleted, moved: change.moved });
	}
	return lost;
}

async function openTable(name) {
	try {
		const data = await api('GET', `/api/file?name=${encodeURIComponent(name)}`);
		if (!data.exists) { showMessage(`${label('WebTableNoFile')}\n${data.path}`); return; }
		if (!readTable(name, data)) { showFile(name, { ...data, editable: false }, label('WebTableUnreadable')); return; }
		setLabel($('tableTitle'), name);
		$('tablePath').textContent = data.path;
		$('tableHint').textContent = label(table.hasMark ? 'WebTableListHint' : data.editable ? '' : 'WebTableHistoryHint');
		$('tableHint').hidden = !$('tableHint').textContent;
		$('tableBulk').hidden = !data.editable;
		$('tableSave').hidden = !data.editable;
		for (const button of document.querySelectorAll('[data-bulk="on"], [data-bulk="off"], [data-bulk="move"]')) button.hidden = !table.hasMark;
		$('tableFilter').value = '';
		$('dlgTable').showModal();
		applyTableView();
	} catch (error) { showMessage(error.message); }
}

async function saveTable() {
	finishTableEdit(true);
	$('tableSave').disabled = true;
	try {
		for (let attempt = 1; ; attempt++) {
			try {
				await api('POST', '/api/file', { name: table.name, text: tableText(), stamp: table.data.stamp, moved: movedText() });
				$('dlgTable').close();
				return;
			} catch (error) {
				if (error.status !== 409 || error.data.reason !== 'changed') throw error;
				// 開いている間に、ほかの処理(リスト更新など)が行を書き足していた。読み込み直して、変更をかけ直してから、もう一度保存する
				const changes = table.rows.filter(isRowChanged).map((row) => ({ raw: row.record.raw, cells: row.cells, off: row.off, deleted: row.deleted, moved: row.moved }));
				const headerText = table.header.raw;
				const data = await api('GET', `/api/file?name=${encodeURIComponent(table.name)}`);
				if (!data.exists || !readTable(table.name, data)) throw error;
				const lost = table.header.raw === headerText ? applyTableChanges(changes) : changes.length;
				applyTableView();
				if (lost) { showMessage(label('WebTableRebased', lost.toLocaleString())); return; }
				if (attempt >= 3) throw error;
			}
		}
	} catch (error) { showMessage(error.message); updateTableStatus(); }
}

// 保存していない変更があるときは、1回目は確かめるだけにして、もう1回押したら閉じる
function closeTable() {
	if (table.editing) finishTableEdit(false);
	if (table.data.editable && !table.confirmClose && table.rows.some(isRowChanged)) { table.confirmClose = true; updateTableStatus(); return; }
	$('dlgTable').close();
}

async function submitInput(text) {
	// 送信が済むまでは、送信前の状態(入力待ち)が届いても、入力欄を出し直さない
	state.sendingInput = true;
	$('inputPanel').hidden = true;
	try { await api('POST', '/api/input', { text }); }
	catch (error) { if (error.status !== 409) showMessage(error.message); }
	state.sendingInput = false;
	try { await refresh(); } catch (error) { /* 定期確認に任せる */ }
}

// ---------------------------------------------------------------- フォルダ選択
async function chooseFolder(input, title) {
	const dialog = $('dlgFolder');
	let current = '';
	const load = async (path) => {
		const data = await api('GET', `/api/browse?path=${encodeURIComponent(path)}`);
		current = data.path;
		$('folderPath').textContent = data.path;
		$('folderRoots').replaceChildren(...data.roots.map((root) => el('button', { type: 'button', className: 'btn', textContent: root, onclick: () => load(root) })));
		const rows = [];
		if (data.parent) rows.push(el('li', {}, setLabel(el('button', { type: 'button', onclick: () => load(data.parent) }), 'WebFolderParent')));
		for (const name of data.dirs) {
			const next = data.path.endsWith(data.sep) ? data.path + name : data.path + data.sep + name;
			rows.push(el('li', {}, el('button', { type: 'button', onclick: () => load(next) }, [buildIcon('folder'), el('span', { textContent: name })])));
		}
		$('folderList').replaceChildren(...rows);
	};
	$('folderTitle').textContent = title;
	$('folderOk').onclick = () => { input.value = current; input.dispatchEvent(new Event('input')); dialog.close(); };
	// 保存先のように「;」で区切って複数書ける項目は、最初のフォルダから選び始める
	try { await load(input.value.split(';')[0].trim()); dialog.showModal(); } catch (error) { showMessage(error.message); }
}

// ---------------------------------------------------------------- 設定画面
// 未設定のときに、入力欄に薄く表示する文言。既定値のある項目は、「デフォルト値: 1000」のように、そのときに使われる値を添える
// (既定値のない項目と、既定値を読み取れなかった項目は、TVerRecから受け取った文言のまま)
function defaultLabel(item) {
	if (item.defaultText === null || item.defaultText === undefined) return item.placeholder;
	if (item.defaultText !== '') return label('WebSettingDefaultValue', item.defaultText);
	// 既定値が空の項目。言語は、指定しなければ、OSの言語に合わせて切り替わる
	return label('WebSettingDefaultValue', item.name === 'preferredLanguage' ? label('WebSettingDefaultLanguage') : label('WebSettingDefaultNone'));
}

function buildField(item) {
	// 選択肢と数値の欄は短いままにし、フォルダや引数などの文字を入れる欄は、画面の幅に合わせて広げる
	const short = item.kind === 'combo' || /^\d+$/.test(item.defaultText ?? '');
	const field = el('div', { className: short ? 'field is-short' : 'field' });
	let input;
	if (item.kind === 'checks') {
		// いくつでも選べる項目。保存する値(選んだものをカンマで区切った文字)は、見えない欄に持つ
		// 何も変えなければ、読み込んだ値($trueや、手で書かれた式)のまま保存する
		field.className = 'field is-checks';
		input = el('input', { type: 'hidden', id: `set-${item.name}`, value: item.value });
		const boxes = item.checks.map((check) => el('input', { type: 'checkbox', value: check.value, checked: check.checked }));
		const sync = () => { input.value = boxes.filter((box) => box.checked).map((box) => box.value).join(','); note.hidden = true; };
		const note = el('p', { className: 'is-expr', textContent: label('WebSettingExpression', item.value), hidden: !item.custom });
		item.checks.forEach((check, index) => {
			boxes[index].addEventListener('change', sync);
			field.append(el('label', { className: 'check' }, [boxes[index], el('span', { className: 'check-name', textContent: check.label }), el('span', { className: 'check-words', textContent: check.words })]));
		});
		field.append(note);
	} else if (item.kind === 'combo') {
		input = el('select', { id: `set-${item.name}` });
		input.append(el('option', { value: '', textContent: defaultLabel(item) }));
		for (const option of item.options) input.append(el('option', { value: option, textContent: option }));
		// 手で書かれた式など、選択肢に無い値は、そのまま残せるように選択肢に加える
		if (item.value && !item.options.includes(item.value)) {
			input.append(el('option', { value: item.value, textContent: label('WebSettingExpression', item.value) }));
			input.classList.add('is-expr');
		}
		input.value = item.value;
	} else {
		input = el('input', { type: 'text', id: `set-${item.name}`, value: item.value, placeholder: defaultLabel(item), spellcheck: false, autocomplete: 'off' });
		// 変数や式を含む値は、読み違えないように等幅の文字で表示する
		const markExpression = () => input.classList.toggle('is-expr', /[${}]/.test(input.value));
		input.addEventListener('input', markExpression);
		markExpression();
	}
	input.dataset.setting = item.name;
	// Dockerでは使えない項目。値は変えられないが、保存しても、いまの値のまま残る
	if (item.locked) for (const control of [input, ...field.querySelectorAll('input')]) control.disabled = true;
	field.append(input);
	// 認証情報は、画面を見られても読めないように伏せる。passwordの欄にすると、ブラウザーがパスワードとして保存しようとするので、見た目だけを変える
	if (item.secret) {
		input.classList.add('is-secret');
		const button = el('button', { type: 'button', className: 'btn', textContent: label('WebSecretShow') });
		button.addEventListener('click', () => { button.textContent = label(input.classList.toggle('is-secret') ? 'WebSecretShow' : 'WebSecretHide'); });
		field.append(button);
	}
	if (item.folder) field.append(el('button', { type: 'button', className: 'btn', textContent: '…', title: item.label, onclick: () => chooseFolder(input, item.label) }));
	return { field, input };
}

function buildSchedule(setting) {
	const table = el('table', { className: 'schedule' });
	const headRow = el('tr', {}, [el('th', { textContent: label('scheduleStopTextTime') }), el('th', { className: 'all', textContent: label('scheduleStopTextWeek') })]);
	for (const day of setting.days) headRow.append(el('th', { textContent: label(`scheduleStopText${day}`) }));
	table.append(el('thead', {}, headRow));
	const body = el('tbody');
	const box = (day, hour) => body.querySelector(`[data-day="${day}"][data-hour="${hour}"]`);
	const syncAll = () => {
		for (const day of setting.days) body.querySelector(`[data-allday="${day}"]`).checked = [...Array(24).keys()].every((hour) => box(day, hour).checked);
		for (let hour = 0; hour < 24; hour++) body.querySelector(`[data-allhour="${hour}"]`).checked = setting.days.every((day) => box(day, hour).checked);
	};
	const allDayRow = el('tr', { className: 'all' }, [el('th', { textContent: label('scheduleStopTextDay') }), el('td')]);
	for (const day of setting.days) {
		const check = el('input', { type: 'checkbox', ariaLabel: `${label(`scheduleStopText${day}`)} ${label('scheduleStopTextDay')}` });
		check.dataset.allday = day;
		check.onchange = () => { for (let hour = 0; hour < 24; hour++) box(day, hour).checked = check.checked; syncAll(); };
		allDayRow.append(el('td', {}, check));
	}
	body.append(allDayRow);
	for (let hour = 0; hour < 24; hour++) {
		const hourText = `${hour}:00 - ${hour}:59`;
		const row = el('tr', {}, el('th', { textContent: hourText }));
		const all = el('input', { type: 'checkbox', ariaLabel: `${hourText} ${label('scheduleStopTextWeek')}` });
		all.dataset.allhour = hour;
		all.onchange = () => { for (const day of setting.days) box(day, hour).checked = all.checked; syncAll(); };
		row.append(el('td', { className: 'all' }, all));
		for (const day of setting.days) {
			const check = el('input', { type: 'checkbox', checked: (setting.schedule[day] || []).includes(hour), ariaLabel: `${label(`scheduleStopText${day}`)} ${hourText}` });
			check.dataset.day = day;
			check.dataset.hour = hour;
			check.onchange = syncAll;
			row.append(el('td', {}, check));
		}
		body.append(row);
	}
	table.append(body);
	syncAll();
	return el('div', {}, [el('p', { className: 'desc', textContent: label('scheduleSpecify') }), table]);
}

// 説明の文章を、段落と箇条書きに分ける(改行ごとに1つの段落。「・」か「- 」で始まる行は、箇条書き)
function buildDescription(text) {
	const blocks = [];
	for (const line of text.split('\n').map((part) => part.trim()).filter(Boolean)) {
		const point = line.match(/^(?:・|- )(.+)$/);
		if (!point) { blocks.push(el('p', { textContent: line })); continue; }
		if (blocks.at(-1)?.tagName !== 'UL') blocks.push(el('ul'));
		blocks.at(-1).append(el('li', { textContent: point[1] }));
	}
	return el('div', { className: 'desc' }, blocks);
}

// 項目の説明を開く・たたむ
function setHelpOpen(head, isOpen) {
	$(head.getAttribute('aria-controls')).hidden = !isOpen;
	head.setAttribute('aria-expanded', String(isOpen));
}

// 表示している分類の、すべての項目の説明を開く・たたむ
function setAllHelpOpen(isOpen) {
	for (const head of document.querySelectorAll('#settingItems section:not([hidden]) .item-label')) setHelpOpen(head, isOpen);
}

function showSettingTab(tabName) {
	for (const button of $('settingTabs').children) button.setAttribute('aria-selected', String(button.dataset.tab === tabName));
	for (const section of $('settingItems').children) section.hidden = section.dataset.tab !== tabName;
	$('settingItems').parentElement.scrollTop = 0;
}

// ---------------------------------------------------------------- TVerとの連携(マイページの番組をダウンロードするための認証情報の受け取り)
const CONNECT_KEY = 'tverrec.connect';
const CONNECT_ITEMS = { member_sid: 'myMemberSID', platform_uid: 'myPlatformUID', platform_token: 'myPlatformToken' };

// ブックマークとして登録してもらい、TVerのページの中で動かす関数。この関数の外の変数は使えない
// Chrome拡張機能(resources/crx)のpopup.jsと同じく、TVerのページが公開しているSDK(window.TVer)から読み取る
async function sendFromTVer(address, text) {
	if (location.protocol !== 'https:' || !/(^|\.)tver\.jp$/.test(location.hostname)) {
		if (confirm(text.notTVer)) location.assign('https://tver.jp/mypage/fav');
		return;
	}
	try {
		const tver = window.TVer;
		if (typeof tver.waitForInit === 'function') await Promise.race([tver.waitForInit(), new Promise((resolve) => setTimeout(resolve, 3000))]);
		const status = await tver.getStatus();
		const values = {};
		if (status.login) values.member_sid = status.session_id || (typeof tver.getSessionID === 'function' ? await tver.getSessionID() : '');
		else { values.platform_uid = status.platform_uid; values.platform_token = status.platform_token; }
		if (Object.values(values).some((value) => !value)) throw new Error('empty');
		location.assign(`${address}#${new URLSearchParams(values)}`);
	} catch (error) { alert(text.failed); }
}

// ブックマークのアドレス。このGUIのアドレス(ポート番号を含む)に戻ってくるようにする
function buildBookmarklet() {
	const text = { notTVer: label('WebConnectNotTVer'), failed: label('WebConnectReadFailed') };
	return `javascript:${encodeURIComponent(`void (${sendFromTVer})(${JSON.stringify(`${location.origin}/connect`)}, ${JSON.stringify(text)})`)}`;
}

// 受け取った認証情報を確かめて、設定の項目と値の組にする。使えないときはnull
// 値はほかのサイトからも送り込めるので、設定ファイル(PowerShellのスクリプト)で式になる文字($や引用符など)を含むものは、受け付けない
function toConnectSetting(values) {
	const valid = (name) => typeof values[name] === 'string' && /^[\w.~+/=:%-]{8,512}$/.test(values[name]);
	if (valid('member_sid')) return { myMemberSID: values.member_sid };
	// member_sidがあると、ログイン用が優先されて未ログイン用の値が使われないので、空にする
	if (valid('platform_uid') && valid('platform_token')) return { myMemberSID: '', myPlatformUID: values.platform_uid, myPlatformToken: values.platform_token };
	return null;
}

// 貼り付けられた文字から認証情報を読み取る(受け取りページのコピーと、Chrome拡張機能のコピーの、どちらの形でもよい)
function parseConnectText(text) {
	const values = {};
	for (const [name, item] of Object.entries(CONNECT_ITEMS)) {
		const match = new RegExp(`(?:${name}|${item})\\s*[:=]\\s*['"]?([^\\s'"&]+)`).exec(text);
		if (match) values[name] = match[1];
	}
	return values;
}

// 受け取りページ(connect.js)が置いた認証情報を取り出す。無ければnull
function takeConnectValues() {
	try {
		const text = sessionStorage.getItem(CONNECT_KEY);
		sessionStorage.removeItem(CONNECT_KEY);
		return text ? JSON.parse(text) : null;
	} catch (error) { return null; }
}

function showConnectNotice(key, isError) {
	$('connectNotice').textContent = label(key);
	$('connectNotice').classList.toggle('is-error', isError);
	$('connectNotice').hidden = false;
	$('connectNotice').scrollIntoView({ block: 'nearest' });
}

// 認証情報を入力欄に入れる。設定ファイルには、「保存」が押されるまで書かない
function fillConnectValues(values) {
	const setting = toConnectSetting(values);
	if (!setting) { showConnectNotice('WebConnectInvalid', true); return; }
	for (const [name, value] of Object.entries(setting)) {
		$(`set-${name}`).value = value;
		$(`set-${name}`).dispatchEvent(new Event('input'));
	}
	showConnectNotice(setting.myMemberSID ? 'WebConnectFilledLogin' : 'WebConnectFilledGuest', false);
}

function buildConnect() {
	const bookmark = el('a', { className: 'btn btn-primary', href: buildBookmarklet(), textContent: label('WebConnectBookmark') });
	// この画面の中で押しても動かないので、登録のしかたを案内する
	bookmark.addEventListener('click', (event) => { event.preventDefault(); showMessage(label('WebConnectDrag')); });
	const copy = el('button', { type: 'button', className: 'btn', textContent: label('WebConnectCopy') });
	copy.addEventListener('click', async () => {
		try { await navigator.clipboard.writeText(bookmark.href); copy.textContent = label('WebDiagnosisCopied'); } catch (error) { showMessage(error.message); }
	});
	const paste = el('input', { type: 'text', id: 'connectPaste', className: 'is-secret', spellcheck: false, autocomplete: 'off', ariaLabel: label('WebConnectPasteText') });
	const apply = el('button', { type: 'button', className: 'btn', id: 'connectApply', textContent: label('WebConnectPaste') });
	apply.addEventListener('click', () => { fillConnectValues(parseConnectText(paste.value)); paste.value = ''; });
	return el('div', { className: 'connect' }, [
		el('p', { className: 'notice', id: 'connectNotice', role: 'status', hidden: true }),
		el('h3', { textContent: label('WebConnectTitle') }),
		el('p', { className: 'desc', textContent: label('WebConnectIntro') }),
		el('ol', {}, [
			el('li', {}, [el('p', { textContent: label('WebConnectStep1') }), bookmark]),
			el('li', {}, [el('p', { textContent: label('WebConnectStep2') }), el('a', { className: 'btn', href: 'https://tver.jp/mypage/fav', target: '_blank', rel: 'noopener noreferrer', textContent: label('WebConnectOpenTVer') })]),
			el('li', {}, el('p', { textContent: label('WebConnectStep3') })),
		]),
		el('details', {}, [
			el('summary', { textContent: label('WebConnectTrouble') }),
			el('p', { className: 'desc', textContent: label('WebConnectCopyText') }), copy,
			el('p', { className: 'desc', textContent: label('WebConnectPasteText') }), el('div', { className: 'field' }, [paste, apply]),
		]),
	]);
}

// 起動用のアイコンを作る項目。ほかの項目と違って、「保存」を押さなくても、ボタンを押したときに作る
function buildLauncher() {
	const os = { windows: 'WebLauncherTextWindows', macos: 'WebLauncherTextMac' }[state.launcherOs] || 'WebLauncherTextLinux';
	const help = el('div', { className: 'item-help', id: 'help-launcher', hidden: true }, [label(os), label('WebLauncherTextCommon')].map((text) => el('p', { className: 'desc', textContent: text })));
	const head = el('button', { type: 'button', className: 'item-label', id: 'label-launcher', textContent: label('WebLauncherTitle') });
	head.setAttribute('aria-expanded', 'false');
	head.setAttribute('aria-controls', help.id);
	head.addEventListener('click', () => setHelpOpen(head, help.hidden));
	const create = el('button', { type: 'button', className: 'btn', id: 'launcherCreate' });
	const status = el('p', { className: 'desc', id: 'launcherStatus', role: 'status' });
	const show = (data, key) => { setLabel(create, data.exists ? 'WebLauncherAgain' : 'WebLauncherCreate'); status.textContent = data.exists ? label(key, data.path) : ''; };
	setLabel(create, 'WebLauncherCreate');
	create.addEventListener('click', async () => {
		create.disabled = true;
		try { show(await api('POST', '/api/launcher', {}), 'WebLauncherDone'); } catch (error) { status.textContent = error.message; }
		create.disabled = false;
	});
	api('GET', '/api/launcher').then((data) => show(data, 'WebLauncherExists')).catch((error) => { status.textContent = error.message; });
	return el('div', { className: 'item' }, [head, el('div', { className: 'item-value' }, [el('div', { className: 'field' }, create), status, help])]);
}

// receivedは、TVerのページから受け取った認証情報(あれば、マイページの項目に入れて表示する)
// returnToは、番組を選ぶ画面から「TVerと連携」を開いたときの、閉じたあとに戻る画面
async function openSetting(received, returnTo = '') {
	let setting;
	try { setting = await api('GET', '/api/settings'); } catch (error) { showMessage(error.message); return; }
	state.setting = setting;
	state.settingReturn = returnTo;
	// 分類(タブ)に入っていない項目は、「基本的な設定」として最初に並べる
	const tabs = [{ name: '', label: label('lblBasicSetting') }, ...setting.tabs];
	$('settingTabs').replaceChildren(...tabs.map((tab) => {
		const button = el('button', { type: 'button', textContent: tab.label, onclick: () => showSettingTab(tab.name) });
		button.dataset.tab = tab.name;
		return button;
	}));
	const sections = tabs.map((tab) => {
		const section = el('section');
		section.dataset.tab = tab.name;
		if (tab.name === 'tabMypage') section.append(buildConnect());
		for (const item of setting.items.filter((entry) => entry.tab === tab.name)) {
			const { field, input } = buildField(item);
			// 左に項目名、そのすぐ右に入力欄を置く。項目名を押すと、入力欄の下に説明を開く(説明を入力欄と同じ列に置くと、どの画面の幅でも読みやすい長さで折り返せる)
			const help = el('div', { className: 'item-help', id: `help-${item.name}`, hidden: true }, buildDescription(item.desc));
			// 値を入力している間は、入力欄の薄い文言が見えないので、説明の下にも既定値を表示する(入力欄に収まらない長い値も、ここで全部読める)
			if (item.defaultText !== null && item.defaultText !== undefined) help.append(el('p', { className: 'desc', textContent: defaultLabel(item) }));
			if (item.wiki) help.append(el('p', { className: 'desc' }, el('a', { href: item.wiki.url, target: '_blank', rel: 'noopener noreferrer', textContent: label('WebSettingWiki', item.wiki.title) })));
			const head = el('button', { type: 'button', className: 'item-label', id: `label-${item.name}`, textContent: item.label });
			head.setAttribute('aria-expanded', 'false');
			head.setAttribute('aria-controls', help.id);
			head.addEventListener('click', () => setHelpOpen(head, help.hidden));
			input.setAttribute('aria-labelledby', head.id);
			input.setAttribute('aria-describedby', help.id);
			const value = el('div', { className: 'item-value' }, field);
			// Dockerで動いているときの説明
			if (item.note) value.append(el('p', { className: 'desc setting-note', textContent: item.note }));
			// ほかの端末で開いたときは、認証情報が印になっている。そのまま保存してよいことと、変えるときのやり方を、入力欄の下に出す
			if (item.secret && /\*hidden-[0-9a-f]{12}\*/.test(item.value)) value.append(el('p', { className: 'desc secret-note', textContent: label('WebSecretMasked') }));
			if (item.presets.length) {
				value.append(el('div', { className: 'presets' }, item.presets.map((preset) => el('button', { type: 'button', className: 'btn', textContent: preset.label, onclick: () => { input.value = preset.value; input.dispatchEvent(new Event('input')); } }))));
			}
			value.append(help);
			section.append(el('div', { className: 'item' }, [head, value]));
		}
		if (tab.name === 'tabSchedule') section.append(buildSchedule(setting));
		if (tab.name === '' && state.launcherOs) section.append(buildLauncher());
		return section;
	});
	$('settingItems').replaceChildren(...sections);
	$('settingFile').textContent = label('WebSettingFile', setting.file);
	// 設定ファイルの後ろの行にも書かれている項目は、ここで変えても使われないので知らせる
	$('settingOverride').hidden = !setting.overrides.length;
	$('settingOverride').replaceChildren(el('p', { textContent: label('WebSettingOverride') }), el('ul', {}, setting.overrides.map((item) => el('li', { textContent: label('WebSettingOverrideLine', item.label, item.line) }))));
	showView('viewSetting');
	showSettingTab(received || returnTo ? 'tabMypage' : '');
	if (received) fillConnectValues(received);
}

function closeSetting() {
	showView(state.settingReturn || state.tab || 'viewMain');
	if (!$('viewVideo').hidden) openVideo();
	updateConnected();
}

async function saveSetting() {
	const values = {};
	for (const input of document.querySelectorAll('[data-setting]')) values[input.dataset.setting] = input.value;
	const schedule = {};
	for (const day of state.setting.days) schedule[day] = [...document.querySelectorAll(`[data-day="${day}"]`)].filter((check) => check.checked).map((check) => Number(check.dataset.hour));
	try {
		await api('POST', '/api/settings', { values, schedule });
		closeSetting();
		// 言語の設定を変えたときに、すぐに表示へ反映する
		await loadInit();
		await refresh();
	} catch (error) { showMessage(error.message); }
}

// ---------------------------------------------------------------- 初期設定の案内(フォルダ、診断、試しに1本ダウンロード、番組を選ぶ)
const wizard = { step: 1, ready: false, picking: false, creating: false, diagnosing: false, trial: false, starting: false };

// 上のタブで、いつでも切り替えられる画面
const TABS = { btnMain: 'viewMain', btnVideo: 'viewVideo', btnStats: 'viewStats' };

function showView(id) {
	// 「番組を見る」から離れるときは、止めて、見た位置を残す。戻ると、続きから見られる
	if (id !== 'viewVideo' && !$('viewVideo').hidden) { $('videoScreen').pause(); saveWatch(); }
	if (Object.values(TABS).includes(id)) state.tab = id;
	for (const view of ['viewMain', 'viewSetting', 'viewWizard', 'viewKeyword', 'viewStats', 'viewVideo']) $(view).hidden = view !== id;
	updateNav();
}

// 上のタブとメニュー。設定や初期設定の画面を開いている間は、その画面を閉じるまで、ほかの画面へ移れないようにする(入力中の内容を、誤って捨てないため)
function updateNav() {
	const onTab = Object.values(TABS).some((id) => !$(id).hidden);
	for (const [button, view] of [...Object.entries(TABS), ['btnWizard', 'viewWizard'], ['btnSetting', 'viewSetting']]) {
		$(button).disabled = !onTab;
		if ($(view).hidden) $(button).removeAttribute('aria-current'); else $(button).setAttribute('aria-current', 'page');
	}
	// 処理の実行中と、番組の移動中は終了できない
	$('btnExit').disabled = !onTab || Boolean(state.running) || move.isMoving;
	$('btnExit').title = move.isMoving ? label('WebMoveExit') : '';
	// 「番組を見る」の画面では、右上の「視聴済みを移動する」が、移動中の表示に変わる
	$('btnMoving').hidden = !move.isMoving || !$('viewVideo').hidden;
}

function showWizardStep(step) {
	wizard.step = step;
	for (const page of document.querySelectorAll('[data-page]')) page.hidden = Number(page.dataset.page) !== step;
	updateWizardButtons();
	document.querySelector('#viewWizard .wizard-body').scrollTop = 0;
	if (step === 2) startDiagnosis();
	// 前の手順に戻ってから来たときは、選んだ内容を残す
	if (step === 4 && !wizard.picking) { wizard.picking = true; loadKeyword(document.querySelector('[data-page="4"]')); }
}

function updateWizardButtons() {
	for (const button of $('wizardSteps').children) {
		const step = Number(button.dataset.step);
		if (step === wizard.step) button.setAttribute('aria-current', 'step'); else button.removeAttribute('aria-current');
		// フォルダが決まるまでは、先の手順に進めない
		button.disabled = step > 1 && !wizard.ready;
	}
	$('wizLater').textContent = label(wizard.ready ? 'WebWizardClose' : 'WebWizardLater');
	$('wizBack').hidden = wizard.step === 1;
	if (wizard.step === 1) $('wizNext').textContent = label(wizard.creating ? 'WebWizardCreate' : 'WebWizardNext');
	else $('wizNext').textContent = label(wizard.step < 4 ? 'WebWizardNext' : 'WebWizardFinish');
}

const isSuggestedFolder = () => $('wizBaseDir').value === wizard.suggested[0] && $('wizWorkDir').value === wizard.suggested[1];

function resetFolderNotice() {
	wizard.creating = false;
	$('wizSuggested').hidden = !isSuggestedFolder();
	$('wizSuggest').hidden = isSuggestedFolder();
	$('wizCreate').hidden = true;
	$('wizFolderError').hidden = true;
	updateWizardButtons();
}

async function openWizard(ready) {
	let folder;
	try { folder = await api('GET', '/api/wizard/folder'); } catch (error) { showMessage(error.message); return; }
	wizard.ready = ready;
	wizard.picking = false;
	wizard.suggested = [folder.suggestedBaseDir, folder.suggestedWorkDir];
	// まだ何も決めていなければ、おすすめの場所を入れておく
	const isNew = !folder.downloadBaseDir && !folder.downloadWorkDir;
	$('wizBaseDir').value = isNew ? folder.suggestedBaseDir : folder.downloadBaseDir;
	$('wizWorkDir').value = isNew ? folder.suggestedWorkDir : folder.downloadWorkDir;
	$('wizSuggest').onclick = () => {
		$('wizBaseDir').value = folder.suggestedBaseDir;
		$('wizWorkDir').value = folder.suggestedWorkDir;
		resetFolderNotice();
	};
	resetFolderNotice();
	showWizardStep(1);
	showView('viewWizard');
}

async function saveWizardFolder() {
	// おすすめの場所のままなら、作ることを画面に書いてあるので、確かめずに作る
	const create = wizard.creating || isSuggestedFolder();
	resetFolderNotice();
	$('wizNext').disabled = true;
	try {
		const result = await api('POST', '/api/wizard/folder', { downloadBaseDir: $('wizBaseDir').value, downloadWorkDir: $('wizWorkDir').value, create });
		if (result.saved) { wizard.ready = true; showWizardStep(2); }
		else {
			// まだ無いフォルダは、作ってよいかを確かめてから作る
			$('wizMissing').replaceChildren(...result.missing.map((path) => el('li', { textContent: path })));
			$('wizCreate').hidden = false;
			wizard.creating = true;
			updateWizardButtons();
		}
	} catch (error) { $('wizFolderError').textContent = error.message; $('wizFolderError').hidden = false; }
	$('wizNext').disabled = false;
}

function buildDiagnosisItem(item) {
	const mark = {
		OK: { icon: 'ok', title: label('WebMarkOK') },
		Warning: { icon: 'warning', title: label('WebMarkWarning') },
		Error: { icon: 'error', title: label('WebMarkError') },
		Later: { icon: 'info', title: label('WebMarkLater') },
		Skipped: { icon: 'skipped', title: label('WebMarkSkipped') },
	}[item.status];
	const row = el('li', { className: `d-${item.status}` }, [buildIcon(mark.icon, mark.title), el('strong', { textContent: `${item.name}${item.detail ? `: ${item.detail}` : ''}` })]);
	if (item.status === 'Warning' || item.status === 'Error') {
		if (item.location) row.append(el('p', { className: 'path', textContent: `${label('GuideLocation')}: ${item.location}` }));
		if (item.fix) row.append(el('p', { textContent: `${label('GuideFix')}: ${item.fix}` }));
		if (item.wiki) row.append(el('a', { href: item.wiki, target: '_blank', rel: 'noopener noreferrer', textContent: label('GuideWiki') }));
	} else if (item.status === 'Later') row.append(el('p', { textContent: item.fix }));
	return row;
}

async function startDiagnosis() {
	if (wizard.diagnosing) return;
	wizard.diagnosing = true;
	$('diagRetry').disabled = true;
	$('diagItems').replaceChildren();
	$('diagReportBox').hidden = true;
	$('diagSummary').textContent = label('WebDiagnosisRunning');
	setBusy(true, 'diagSummary', 'diagItems');
	try {
		await api('POST', '/api/diagnosis', {});
		let data;
		do {
			await new Promise((resolve) => { setTimeout(resolve, 500); });
			data = await api('GET', '/api/diagnosis');
		} while (data.running);
		const worst = data.error || data.items.some((item) => item.status === 'Error') ? 'error' : data.items.some((item) => item.status === 'Warning') ? 'warning' : 'ok';
		$('diagSummary').replaceChildren(buildIcon(worst), ' ', stripEmoji(data.error || data.summary));
		$('diagItems').replaceChildren(...data.items.map(buildDiagnosisItem));
		$('diagReport').value = data.report;
		$('diagReportBox').hidden = !data.report;
	} catch (error) { $('diagSummary').textContent = error.message; }
	setBusy(false, 'diagSummary', 'diagItems');
	$('diagRetry').disabled = false;
	wizard.diagnosing = false;
}

// 困ったときに貼る内容を、ファイルとして保存する(ブラウザーのダウンロード)
function saveReport() {
	const link = el('a', { href: URL.createObjectURL(new Blob([$('diagReport').value], { type: 'text/plain' })), download: 'tverrec_support_report.txt' });
	document.body.append(link);
	link.click();
	link.remove();
	setTimeout(() => URL.revokeObjectURL(link.href), 1000);
}

// メイン画面の「困ったときは」。診断の画面を開き、貼る内容を見せる
async function openSupport() {
	try { await openWizard(!(await api('GET', '/api/init')).needSetting); } catch (error) { showMessage(error.message); return; }
	showWizardStep(2);
	$('diagReportBox').open = true;
}

async function copyReport() {
	$('diagReport').select();
	try { await navigator.clipboard.writeText($('diagReport').value); $('diagCopy').textContent = label('WebDiagnosisCopied'); }
	catch (error) { /* コピーできない環境では、選択した状態にしておく */ }
	setTimeout(() => { $('diagCopy').textContent = label('WebDiagnosisCopy'); }, 2000);
}

function showTrialResult(text, icon) { $('trialResult').replaceChildren(...(icon ? [buildIcon(icon), ' '] : []), stripEmoji(text)); $('trialResult').hidden = !text; }

async function startTrial() {
	showTrialResult('');
	$('trialOpen').hidden = true;
	// 試しのダウンロードより前の実行ログが混ざらないよう、ここまでの実行ログを受け取ってから始める
	wizard.starting = true;
	try {
		await refresh();
		$('trialLog').replaceChildren();
		wizard.trial = true;
		await api('POST', '/api/trial', { url: $('trialUrl').value });
		$('trialLog').hidden = false;
	} catch (error) { wizard.trial = false; showTrialResult(error.message); }
	wizard.starting = false;
	if (!wizard.trial) return;
	try { await refresh(); } catch (error) { /* 定期確認に任せる */ }
}

// 状態が届くたびに呼び出し、試しのダウンロードが終わっていれば、結果を表示する
async function updateTrial() {
	$('trialStart').disabled = Boolean(state.running);
	setBusy(Boolean(wizard.trial && state.running), 'trialResult');
	$('trialStop').hidden = !(wizard.trial && state.running);
	if (!wizard.trial || wizard.starting) return;
	if (state.running) { showTrialResult($('lblStatus').textContent); return; }
	wizard.trial = false;
	try {
		const result = await api('GET', '/api/trial');
		// 始める前の状態が遅れて届いたときは、次の定期確認で確かめ直す
		if (result.state === 'running') { wizard.trial = true; return; }
		const keys = { done: 'WebTrialDone', notfound: 'WebTrialNotFound', failed: 'WebTrialFailed', stopped: 'WebTrialStopped' };
		showTrialResult(label(keys[result.state], result.file), ICONS[keys[result.state]]);
		$('trialOpen').hidden = result.state !== 'done';
	} catch (error) { showTrialResult(error.message); }
}

function nextWizardStep() {
	if (wizard.step === 1) saveWizardFolder();
	else if (wizard.step < 4) showWizardStep(wizard.step + 1);
	else saveKeyword();
}

// ---------------------------------------------------------------- キーワードを選ぶ画面(初期設定の案内の最後と、メイン画面の両方から使う)
const picker = { data: null, items: [], dirs: [], counting: false };

// アドレスなら追加、それ以外は番組名として検索する(判定は、サーバーの側と同じ)
const isAddress = (text) => /^(?:https?:|(?:www\.)?tver\.jp\/)/i.test(text.trim());

function updateKeywordButton() { $('kwAdd').textContent = label(isAddress($('kwUrl').value) ? 'WebKeywordAdd' : 'WebKeywordSearch'); }

function showKeywordError(text) { $('kwError').textContent = text; $('kwError').hidden = !text; }

function buildKeywordItem(item) {
	const box = el('input', { type: 'checkbox', checked: item.on });
	box.addEventListener('change', () => { item.on = box.checked; updateKeywordCount(); updateDestination(item); });
	item.box = box;
	const text = el('span', { textContent: item.name || item.keyword });
	if (item.name) text.append(' ', el('small', { textContent: item.keyword }));
	item.num = el('span', { className: 'kw-num' });
	showEpisodeCount(item);
	item.dest = el('div', { className: 'kw-to' });
	updateDestination(item);
	return el('li', {}, [el('label', {}, [box, text, item.num]), item.dest]);
}

// ---- キーワードごとの保存先
// item.dir は、選んでいる保存先(picker.dirsの要素)。名前ではなく保存先そのものを持つので、名前を変えても選び直さなくてよい
// 登録されていない名前がキーワードファイルに書かれているときは、選び直すまで、そのまま残す
const destinationName = (item) => (item.dir ? item.dir.name.trim() : item.unknownDir);

function setDestination(item) {
	item.savedTo = item.to || '';
	item.dir = picker.dirs.find((dir) => dir.name.toLowerCase() === item.savedTo.toLowerCase()) || null;
	item.unknownDir = item.dir ? '' : item.savedTo;
}

// 選んでいるキーワードの下に、保存先を選ぶ欄を出す。保存先を登録するまでは出さない
function updateDestination(item) {
	const dirs = picker.dirs.filter((dir) => dir.name.trim());
	item.dest.hidden = !item.on || !(dirs.length || item.unknownDir);
	item.dest.replaceChildren();
	if (item.dest.hidden) return;
	const select = el('select', { title: item.dir ? item.dir.path : '' }, [
		el('option', { value: '', textContent: label('WebSaveDirUsual') }),
		...dirs.map((dir) => el('option', { value: String(picker.dirs.indexOf(dir)), textContent: dir.name, selected: dir === item.dir })),
	]);
	if (item.unknownDir) select.append(el('option', { value: 'unknown', textContent: label('WebSaveDirUnknown', item.unknownDir), selected: true }));
	select.addEventListener('change', () => {
		if (select.value === 'unknown') return;
		item.dir = select.value === '' ? null : picker.dirs[Number(select.value)];
		item.unknownDir = '';
		updateDestination(item);
		updateSaveDirCount();
		item.dest.querySelector('select').focus();
	});
	item.dest.classList.toggle('is-set', !!item.dir);
	item.dest.append(el('label', {}, [el('span', { textContent: label('WebSaveDirLabel') }), select]));
}

const updateDestinations = () => { for (const item of picker.items) updateDestination(item); };

function updateSaveDirCount() { $('kwSaveDirTitle').textContent = label('WebSaveDirTitle') + (picker.dirs.length ? ` (${picker.dirs.length})` : ''); }

function buildSaveDirRow(dir) {
	const locked = picker.data.saveDirsLocked;
	const name = el('input', { type: 'text', value: dir.name, placeholder: label('WebSaveDirName'), maxLength: 40, readOnly: locked, spellcheck: false, autocomplete: 'off', className: 'save-dir-name' });
	const path = el('input', { type: 'text', value: dir.path, placeholder: label('WebSaveDirPath'), readOnly: locked, spellcheck: false, autocomplete: 'off', className: 'save-dir-path' });
	name.setAttribute('aria-label', label('WebSaveDirName'));
	path.setAttribute('aria-label', label('WebSaveDirPath'));
	name.addEventListener('input', () => { dir.name = name.value; updateDestinations(); });
	path.addEventListener('input', () => {
		dir.path = path.value;
		if (!dir.name.trim() && dir.isChoosing) { name.value = dir.path.split(/[\\/]/).filter(Boolean).pop()?.replace(/[\s#;=＝:]/g, '') || ''; dir.name = name.value; }
		updateDestinations();
	});
	const row = el('div', { className: 'save-dir' }, [name, path]);
	if (locked) return row;
	const choose = el('button', { type: 'button', className: 'btn' });
	setLabel(choose, 'WebSaveDirChoose');
	// フォルダを選んだときに名前がまだなければ、フォルダの名前を入れておく
	choose.addEventListener('click', async () => { dir.isChoosing = true; await chooseFolder(path, label('WebSaveDirPath')); });
	const remove = el('button', { type: 'button', className: 'btn' });
	setLabel(remove, 'WebSaveDirRemove');
	// 使っているキーワードがあるときは、1回目は確かめるだけにして、もう1回押したら消す
	remove.addEventListener('click', () => {
		const used = picker.items.filter((item) => item.dir === dir);
		const shown = used.filter((item) => item.on).length;
		if (shown && !dir.confirmRemove) { dir.confirmRemove = true; row.append(el('p', { className: 'save-dir-confirm', role: 'status', textContent: label('WebSaveDirRemoveConfirm', shown) })); return; }
		for (const item of used) item.dir = null;
		picker.dirs.splice(picker.dirs.indexOf(dir), 1);
		row.remove();
		updateDestinations();
		updateSaveDirCount();
		$('kwSaveDirAdd').focus();
	});
	row.append(choose, remove);
	return row;
}

function addSaveDir() {
	const dir = { name: '', path: '' };
	picker.dirs.push(dir);
	const row = buildSaveDirRow(dir);
	$('kwSaveDirs').append(row);
	updateSaveDirCount();
	row.querySelector('input').focus();
}

function loadSaveDirs() {
	picker.dirs = picker.data.saveDirs.map(({ name, path }) => ({ name, path }));
	$('kwSaveDirs').replaceChildren(...picker.dirs.map(buildSaveDirRow));
	$('kwSaveDirAdd').hidden = picker.data.saveDirsLocked;
	$('kwSaveDirLocked').hidden = !picker.data.saveDirsLocked;
	$('kwSaveDirBox').open = picker.dirs.length > 0;
	$('kwSaveDirBox').hidden = false;
	updateSaveDirCount();
}

// 配信中の番組の数。分かったものから、順に出す
function showEpisodeCount(item) {
	const isKnown = item.count >= 0;
	item.num.textContent = isKnown ? label('WebKeywordEpisodes', item.count.toLocaleString()) : (item.count === undefined ? '' : '—');
	item.num.title = item.count < 0 ? label('WebKeywordEpisodesFailed') : '';
	item.num.classList.toggle('is-zero', item.count === 0);
}

// 数を調べるキーワード。選んでいるものと、開いている見出しの中のものだけを、いま画面に見えているもの、選んでいるもの、残りの順に調べる
// お気に入りは問い合わせが多いので最後にする。トップページとサイトマップは、番組が多すぎるので調べない
function listUncounted() {
	const rank = (item) => {
		if (item.keyword.startsWith('mypage/')) return 3;
		const { top, bottom, height } = item.box.getBoundingClientRect();
		if (height && bottom > 0 && top < window.innerHeight) return 0;
		return item.on ? 1 : 2;
	};
	const items = picker.items.filter((item) => {
		if (item.count !== undefined || /^(?:sitemap|toppage)$/.test(item.keyword)) return false;
		if (item.keyword.startsWith('mypage/')) return item.on && picker.data.connected;
		const group = item.box.closest('details');
		return item.on || !group || group.open;
	});
	return items.map((item) => [rank(item), item]).sort((a, b) => a[0] - b[0]).map((pair) => pair[1]);
}

// 画面を開いている間だけ、分かった数を受け取って表示する。問い合わせをやめると、TVerRecも調べるのをやめる
async function countEpisodes(start = false) {
	if (picker.counting || !picker.data) return;
	picker.counting = true;
	const data = picker.data;
	let isFirst = start;
	try {
		while (picker.data === data && $('keywordPicker').offsetParent) {
			const items = listUncounted();
			if (!items.length) break;
			const { counts, stopped } = await api('POST', '/api/keyword/count', { keywords: items.slice(0, 500).map((item) => item.keyword), start: isFirst });
			isFirst = false;
			for (const item of items) {
				if (counts[item.keyword] !== undefined) item.count = counts[item.keyword];
				else if (stopped) item.count = -1;
				showEpisodeCount(item);
			}
			await new Promise((resolve) => { setTimeout(resolve, 1000); });
		}
	} catch (error) { /* 数が出ないだけで、番組は選べるので、何も出さない */ }
	picker.counting = false;
	// 待っている間に画面を開き直したときは、新しい画面の分を調べる
	if (picker.data && picker.data !== data) countEpisodes(true);
}

function updateKeywordCount() {
	const count = picker.items.filter((item) => item.on).length;
	$('kwCount').textContent = count ? label('WebKeywordCount', count) : label('WebKeywordNone');
	for (const group of picker.data.groups) {
		const on = group.items.filter((item) => item.on).length;
		group.summary.textContent = on ? `${group.title} (${on})` : group.title;
	}
}

// 番組が見つからないキーワード。「外す」を押すと、下の一覧の選択を外す(保存するまでは、戻せる)
function buildMissingItem(missing) {
	const item = picker.items.find((other) => other.keyword === missing.keyword);
	if (!item) return null;
	const text = el('span', {}, [item.name || missing.name || item.keyword, ' ', el('small', { textContent: `${item.keyword} ${label('WebKeywordMissingSince', longDate(missing.since))}` })]);
	const button = el('button', { type: 'button', className: 'btn' });
	const show = () => { setLabel(button, item.on ? 'WebKeywordMissingRemove' : 'WebKeywordMissingUndo'); text.classList.toggle('is-off', !item.on); };
	button.addEventListener('click', () => { item.on = !item.on; item.box.checked = item.on; updateKeywordCount(); updateDestination(item); show(); });
	item.box.addEventListener('change', show);
	show();
	return el('li', {}, [text, button]);
}

// エピソードのアドレスなら、余分な部分を除いて返す。それ以外は空文字
function toEpisodeUrl(text) {
	const match = /^https?:\/\/(?:www\.)?tver\.jp\/(?:lp\/)?episodes\/([a-z0-9]{8,16})(?:[/?#]\S*)?$/.exec(text.trim());
	return match ? `https://tver.jp/episodes/${match[1]}` : '';
}

async function downloadEpisode() {
	$('kwEpisode').disabled = true;
	try {
		await api('POST', '/api/run', { name: 'btnSingle', urls: [picker.episode] });
		showView('viewMain');
		await refresh();
	} catch (error) { showKeywordError(error.status === 409 ? label('WebKeywordEpisodeBusy') : error.message); }
	$('kwEpisode').disabled = false;
}

// hostに画面を移して、いまのキーワードファイルの内容を表示する
async function loadKeyword(host) {
	host.append($('keywordPicker'));
	showKeywordError('');
	$('kwUrl').value = '';
	updateKeywordButton();
	picker.data = null;
	for (const id of ['kwSaveDirBox', 'kwFoundBox', 'kwConnect', 'kwMissingBox', 'kwEpisodeBox']) $(id).hidden = true;
	for (const id of ['kwCount', 'kwMissing', 'kwFound', 'kwFavorite', 'kwOthers', 'kwGroups']) $(id).replaceChildren();
	for (const id of ['kwSave', 'kwAdd']) $(id).disabled = true;
	let data;
	setBusy(true, 'kwGroups');
	try { data = await api('GET', '/api/keyword'); } catch (error) { showKeywordError(error.message); return; } finally { setBusy(false, 'kwGroups'); }
	picker.data = data;
	picker.items = [data.favorite].concat(data.others, ...data.groups.map((group) => group.items));
	loadSaveDirs();
	for (const item of picker.items) { item.saved = item.on; setDestination(item); }
	$('kwFavorite').append(buildKeywordItem(data.favorite));
	$('kwConnect').hidden = data.connected;
	$('kwOthers').append(...data.others.map(buildKeywordItem));
	data.groups.forEach((group, index) => {
		group.summary = el('summary');
		// 最初の見出しと、選んでいるものがある見出しだけ、開いておく
		const open = index === 0 || group.items.some((item) => item.on);
		const details = el('details', { className: 'kw-group', open }, [group.summary, el('ul', { className: 'kw-list' }, group.items.map(buildKeywordItem))]);
		details.addEventListener('toggle', () => countEpisodes());
		$('kwGroups').append(details);
	});
	const missing = data.missing.map(buildMissingItem).filter(Boolean);
	$('kwMissing').append(...missing);
	$('kwMissingCount').textContent = `(${missing.length})`;
	$('kwMissingBox').hidden = !missing.length;
	for (const id of ['kwSave', 'kwAdd']) $(id).disabled = false;
	updateKeywordCount();
	countEpisodes(true);
}

// 番組・タレントを、選んだ状態で一覧に足す。すでにあるものなら、選んだ状態にするだけ
function pickKeyword(found) {
	let item = picker.items.find((other) => other.keyword === found.keyword);
	if (!item) {
		item = { keyword: found.keyword, name: found.name, on: false, saved: false };
		setDestination(item);
		picker.items.push(item);
		$('kwOthers').append(buildKeywordItem(item));
	}
	item.on = true;
	item.box.checked = true;
	updateKeywordCount();
	updateDestination(item);
	countEpisodes();
}

function buildFoundItem(found) {
	const button = el('button', { type: 'button', className: 'btn' });
	const show = () => {
		const added = picker.items.some((item) => item.keyword === found.keyword && item.on);
		setLabel(button, added ? 'WebKeywordAdded' : 'WebKeywordAdd');
		button.disabled = added;
	};
	button.addEventListener('click', () => { pickKeyword(found); show(); });
	show();
	const text = el('span', { textContent: found.name });
	if (found.note) text.append(' ', el('small', { textContent: found.note }));
	return el('li', {}, [text, button]);
}

async function addKeyword() {
	const text = $('kwUrl').value.trim();
	const data = picker.data;
	showKeywordError('');
	$('kwAdd').disabled = true;
	$('kwFoundBox').hidden = true;
	picker.episode = toEpisodeUrl(text);
	$('kwEpisodeBox').hidden = !picker.episode;
	if (text && !isAddress(text)) $('kwAdd').textContent = label('WebKeywordSearching');
	try {
		const found = await api('POST', '/api/keyword/find', { text });
		// 待っている間に画面を開き直したときは、前の結果を出さない
		if (picker.data !== data) return;
		if (found.items) {
			const key = found.more ? 'WebKeywordSearchMore' : 'WebKeywordSearchFound';
			$('kwFoundText').textContent = found.items.length ? label(key, found.items.length) : label('WebKeywordSearchNone', text);
			$('kwFound').replaceChildren(...found.items.map(buildFoundItem));
			$('kwFound').hidden = !found.items.length;
			$('kwFoundBox').hidden = false;
		} else {
			pickKeyword(found);
			$('kwUrl').value = '';
		}
	} catch (error) { if (picker.data === data) showKeywordError(error.message); }
	$('kwAdd').disabled = false;
	updateKeywordButton();
}

// ---- TVerのページから追加するブックマーク
const ADD_KEY = 'tverrec.add';

// ブックマークとして登録してもらい、TVerのページの中で動かす関数。この関数の外の変数は使えない
function addFromTVer(address, text) {
	if (!/^https:\/\/(www\.)?tver\.jp\/(lp\/)?(series|talents|episodes)\/\w+/.test(location.href)) { alert(text); return; }
	const target = `${address}#add=${encodeURIComponent(location.origin + location.pathname)}`;
	// 見ている番組を止めないように、新しいタブで開く。開けないときは、同じタブで開く
	if (!window.open(target, '_blank')) location.assign(target);
}

function buildAddBookmarklet() { return `javascript:${encodeURIComponent(`void (${addFromTVer})(${JSON.stringify(`${location.origin}/connect`)}, ${JSON.stringify(label('WebAddNotTVer'))})`)}`; }

// 受け取りページ(connect.js)が置いた、追加する番組のアドレスを取り出す。無ければ空文字
// ほかのサイトからも送り込めるので、TVerの番組などのアドレスだけを受け付ける。「保存」が押されるまで、キーワードファイルには書かない
function takeAddUrl() {
	try {
		const text = sessionStorage.getItem(ADD_KEY) || '';
		sessionStorage.removeItem(ADD_KEY);
		return /^https:\/\/(?:www\.)?tver\.jp\/(?:lp\/)?(?:series|talents|episodes)\/\w+$/.test(text) ? text : '';
	} catch (error) { return ''; }
}

async function openKeyword(url = '') {
	showView('viewKeyword');
	await loadKeyword($('keywordHost'));
	if (!url || !picker.data) return;
	$('kwUrl').value = url;
	await addKeyword();
}

// 「TVerと連携」は別のタブで終わることがあるので、画面に戻ってきたときに、連携できたかを確かめ直す
async function updateConnected() {
	if (!picker.data || $('kwConnect').hidden || !$('keywordPicker').offsetParent) return;
	const data = picker.data;
	try {
		const { connected } = await api('GET', '/api/keyword');
		if (picker.data === data) $('kwConnect').hidden = connected;
	} catch (error) { /* 次に戻ってきたときに確かめる */ }
}

async function saveKeyword() {
	// 読み込めなかったときは、保存するものが無い
	if (!picker.data) { showView('viewMain'); return; }
	const isMoved = (item) => destinationName(item) !== item.savedTo;
	const changes = picker.items.filter((item) => item.on !== item.saved || isMoved(item)).map((item) => ({ keyword: item.keyword, name: item.name, on: item.on, ...(isMoved(item) && { to: destinationName(item) }) }));
	// 何も書いていない行は、なかったことにする
	const saveDirs = picker.dirs.map(({ name, path }) => ({ name: name.trim(), path: path.trim() })).filter(({ name, path }) => name || path);
	const isSaveDirChanged = JSON.stringify(saveDirs) !== JSON.stringify(picker.data.saveDirs.map(({ name, path }) => ({ name, path })));
	if (!changes.length && !isSaveDirChanged) { showView('viewMain'); return; }
	for (const id of ['kwSave', 'wizNext']) $(id).disabled = true;
	try { await api('POST', '/api/keyword', { changes, stamp: picker.data.stamp, ...(isSaveDirChanged && { saveDirs }) }); showView('viewMain'); }
	catch (error) { showKeywordError(error.message); $('kwError').scrollIntoView({ block: 'center' }); }
	for (const id of ['kwSave', 'wizNext']) $(id).disabled = false;
}

async function stopJob() {
	$('btnKillAll').disabled = true;
	try { await api('POST', '/api/stop', {}); await refresh(); } catch (error) { showMessage(error.message); }
}

// ---------------------------------------------------------------- 統計
const stats = { period: '12w', request: 0 };
const formatNumber = (value) => value.toLocaleString(document.documentElement.lang);
const shortDate = (text) => { const [, month, day] = text.split('-').map(Number); return `${month}/${day}`; };
const longDate = (text) => text.split('-').map(Number).join('/');

function formatBytes(bytes) {
	const units = ['MB', 'GB', 'TB'];
	let value = bytes / 1024 ** 2;
	let unit = 0;
	while (value >= 1000 && unit < units.length - 1) { value /= 1024; unit += 1; }
	return `${value.toLocaleString(document.documentElement.lang, { maximumFractionDigits: value < 100 && unit ? 1 : 0 })} ${units[unit]}`;
}

function buildStatsTile(title, value, note) {
	return el('section', { className: 'panel stats-tile' }, [el('h3', { textContent: title }), el('strong', { textContent: value }), el('p', { textContent: note })]);
}

function buildStatsPanel(className, title, note, children) {
	return el('section', { className: `panel stats-panel ${className}` }, [el('h3', { textContent: title }), el('p', { className: 'stats-note', textContent: note }), ...children]);
}

function buildStatsChart(data) {
	const max = Math.max(1, ...data.buckets.map((bucket) => bucket.count));
	// 棒が多いときは、いちばん多いものと最後だけに、本数を書く(ほかは、棒に合わせると表示する)
	const all = data.buckets.length <= 12;
	const last = data.buckets.length - 1;
	const columns = data.buckets.map((bucket, index) => {
		const [year, month] = bucket.start.split('-').map(Number);
		const name = { week: shortDate(bucket.start), month: `${year}/${month}`, year: String(year) }[data.unit];
		const bar = el('i', { className: index === last ? 'is-current' : '' });
		bar.style.height = `${bucket.count / max * 100}%`;
		const tick = all || index % 3 === last % 3 ? name : '';
		return el('li', { title: `${name}: ${formatNumber(bucket.count)}` }, [
			el('div', { className: 'stats-bar' }, [el('span', { textContent: all || index === last || bucket.count === max ? formatNumber(bucket.count) : '' }), bar]),
			el('em', { textContent: tick }),
		]);
	});
	return el('ul', { className: 'stats-chart' }, columns);
}

// 横棒つきの表。rowsは、name、count、note(右端に書く文言。無くてもよい)
function buildStatsTable(rows, noteTitle) {
	const max = Math.max(1, ...rows.map((row) => row.count));
	const table = el('table', { className: 'stats-table' });
	if (noteTitle) table.append(el('thead', {}, el('tr', {}, [el('th', { textContent: label('WebStatsKeyword') }), el('th', { textContent: label('WebStatsCount') }), el('th', { textContent: noteTitle })])));
	table.append(el('tbody', {}, rows.map((row) => {
		const bar = el('i');
		bar.style.width = `calc((100% - 4em) * ${row.count / max})`;
		const cells = [el('th', { scope: 'row', textContent: row.name, title: row.id || row.name }), el('td', { className: 'stats-count' }, [bar, el('span', { textContent: formatNumber(row.count) })])];
		if (noteTitle) cells.push(el('td', { className: row.count ? 'stats-last' : 'stats-last is-none' }, [...(row.count ? [] : [buildIcon(ICONS.WebStatsNoRecord)]), row.last ? longDate(row.last) : label('WebStatsNoRecord')]));
		return el('tr', {}, cells);
	})));
	return table;
}

function buildStatsKeyword(rows) {
	const box = el('div', { className: 'stats-scroll', tabIndex: 0 }, buildStatsTable(rows, label('WebStatsLast')));
	const none = rows.filter((row) => !row.count);
	const children = [box];
	// キーワードが多いと、0本のものは下に隠れるので、先に並べられるようにする
	if (none.length) {
		const button = el('button', { type: 'button', className: 'btn btn-small', textContent: label('WebStatsNoneFirst', none.length) });
		button.setAttribute('aria-pressed', 'false');
		button.addEventListener('click', () => {
			const first = button.getAttribute('aria-pressed') !== 'true';
			button.setAttribute('aria-pressed', String(first));
			box.replaceChildren(buildStatsTable(first ? [...none, ...rows.filter((row) => row.count)] : rows, label('WebStatsLast')));
			box.scrollTop = 0;
		});
		children.unshift(button);
	}
	return buildStatsPanel('is-half', label('WebStatsByKeyword'), label('WebStatsByKeywordNote'), children);
}

function buildStatsResult(data) {
	const row = (key, count, className) => el('tr', { className: count && className ? className : '' }, [setLabel(el('th', { scope: 'row' }), key), el('td', { textContent: formatNumber(count) })]);
	const children = [el('table', { className: 'stats-result' }, el('tbody', {}, [
		row('WebStatsOk', data.results.ok), row('WebStatsNg', data.results.ng, 'is-error'), row('WebStatsMissing', data.results.missing), row('WebStatsPending', data.results.pending),
	]))];
	if (data.failures.length) {
		children.push(el('h4', { textContent: label('WebStatsFailures') }));
		children.push(el('ul', { className: 'stats-failures' }, data.failures.map((item) => el('li', { textContent: `${shortDate(item.date)} ${item.series} ${item.title}` }))));
	}
	return buildStatsPanel('is-third', label('WebStatsResult'), label('WebStatsResultNote', formatNumber(data.total)), children);
}

function showStats(data) {
	if (!data.since) { $('statsNote').textContent = ''; $('statsBody').replaceChildren(el('p', { className: 'stats-empty', textContent: label('WebStatsEmpty') })); return; }
	$('statsNote').textContent = label('WebStatsSince', longDate(data.since));
	const count = (value) => label('WebStatsUnit', formatNumber(value));
	const measured = data.measured ? label('WebStatsMeasured', formatNumber(data.measured)) : label('WebStatsNotMeasured');
	$('statsBody').replaceChildren(
		buildStatsTile(label('WebStatsThisWeek'), count(data.thisWeek), label('WebStatsLastWeek', formatNumber(data.lastWeek))),
		buildStatsTile(label('WebStatsTotal'), count(data.total), label('WebStatsAverage', formatNumber(data.average))),
		buildStatsTile(label('WebStatsDuration'), data.measured ? label('WebStatsHours', formatNumber(Math.round(data.seconds / 3600))) : '－', measured),
		buildStatsTile(label('WebStatsSize'), data.measured ? formatBytes(data.bytes) : '－', measured),
		buildStatsPanel('is-wide', label({ week: 'WebStatsByWeek', month: 'WebStatsByMonth', year: 'WebStatsByYear' }[data.unit]), label(data.unit === 'week' ? 'WebStatsByWeekNote' : 'WebStatsByMonthNote'), [buildStatsChart(data)]),
		buildStatsResult(data),
		buildStatsKeyword(data.keywords),
		buildStatsPanel('is-quarter', label('WebStatsBySeries'), label('WebStatsBySeriesNote'), [buildStatsTable(data.series)]),
		buildStatsPanel('is-quarter', label('WebStatsByMedia'), '', [buildStatsTable(data.media.map((row) => ({ ...row, name: row.name || label('WebStatsOther') })))]),
	);
}

async function loadStats(period) {
	stats.period = period;
	for (const button of $('statsPeriod').children) button.setAttribute('aria-pressed', String(button.dataset.period === period));
	const request = ++stats.request;
	$('statsNote').textContent = label('WebStatsLoading');
	setBusy(true, 'statsNote', 'statsBody');
	try {
		const data = await api('GET', `/api/stats?period=${period}`);
		// 続けて期間を選び直したときは、最後に選んだものだけを表示する
		if (request === stats.request) showStats(data);
	} catch (error) { if (request === stats.request) { $('statsNote').textContent = ''; showMessage(error.message); } }
	if (request === stats.request) setBusy(false, 'statsNote', 'statsBody');
}

// ---------------------------------------------------------------- 番組を見る
const VIDEO_PAGE = 100;
const video = { items: [], places: [], filters: {}, details: {}, detailed: 0, found: new Set(), foundFor: '', timer: 0, version: '', loaded: false, loading: false, sort: 'new', current: null, start: 0, watch: {}, savedAt: 0, isMarked: false, retry: 0, chapters: [], highlights: [], isDigest: false, digestFrom: 0, caption: '', reportedAt: 0, watchList: { title: '', names: [] }, isQueued: false };

// 番組を見た記録(番組の名前ごとに、at=見た位置(秒)、of=長さ(秒)、done=最後まで見たか)。
// どの端末からも続きを見られるように、TVerRecの側に保存する。場所ではなく名前で記録するので、番組を移動しても引き継がれる
const watchName = (item) => item.name.normalize('NFC');
const watchOf = (item) => video.watch[watchName(item)];

async function loadWatch() {
	// 読み込めないときは、いまの記録のまま続ける
	try { video.watch = await api('GET', '/api/videos/watch'); } catch (error) { return; }
	if (video.loaded) showVideos(true);
	showWatchButton();
}

// status: watching=途中まで見た、watched=最後まで見た、none=記録を消す
async function sendWatch(status, at, of) {
	const item = video.current;
	if (status === 'none') delete video.watch[watchName(item)]; else video.watch[watchName(item)] = { at, of, done: status === 'watched' };
	video.savedAt = Date.now();
	showWatchButton();
	// 画面を閉じるときも、最後まで送る。保存できなくても、再生は続ける(次に送るときに保存される)
	try { await api('POST', '/api/videos/watch', { id: item.id, status, at, of }, true); } catch (error) { console.warn(error); }
}

// 前回の位置に移る前に、最初の位置で上書きしない。ボタンで変えた記録も、上書きしない
const canSaveWatch = (screen) => Boolean(video.current) && screen.duration > 0 && !video.start && !video.isMarked && !video.isDigest;

// 開いただけの番組や、変わっていない記録は送らない。最後まで見た番組は、しばらく見直すまでは、視聴済みのままにする
function isWatchToSend(seen, at, isDone) {
	if (isDone) return !seen || !seen.done;
	if (!seen) return at >= 5;
	return seen.done ? at >= 60 : at !== seen.at;
}

function saveWatch(isEnded = false) {
	const screen = $('videoScreen');
	if (!canSaveWatch(screen)) return;
	const at = Math.floor(screen.currentTime);
	const isDone = isEnded || screen.currentTime > screen.duration * 0.95;
	if (!isWatchToSend(watchOf(video.current), at, isDone)) return;
	sendWatch(isDone ? 'watched' : 'watching', isDone ? 0 : at, Math.floor(screen.duration));
}

function showWatchButton() {
	const button = $('videoWatched');
	const seen = video.current && watchOf(video.current);
	button.hidden = !video.current;
	setLabel(button, seen && seen.done ? 'WebVideoMarkUnwatched' : 'WebVideoMarkWatched');
}

function toggleWatched() {
	const seen = watchOf(video.current);
	video.isMarked = true;
	if (seen && seen.done) sendWatch('none', 0, 0); else sendWatch('watched', 0, Math.floor($('videoScreen').duration) || 0);
	showVideos(true);
}

const formatClock = (seconds) => {
	const parts = [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, Math.floor(seconds) % 60];
	return (parts[0] ? parts : parts.slice(1)).map((part, index) => (index ? String(part).padStart(2, '0') : String(part))).join(':');
};

const formatDay = (time) => new Date(time).toLocaleDateString(document.documentElement.lang, { year: 'numeric', month: 'numeric', day: 'numeric' });

// 絞り込みの条件。choicesは選べる値と名前、testは番組が条件に合うかどうか。選べる値が1つだけの条件は、出さない
const DAY = 86400000;
// 保存先のすぐ下で、番組のフォルダを分けているフォルダ(ジャンルなど)
const videoGenre = (item) => (item.parent || '').split('/')[0];
const VIDEO_FILTERS = [
	{
		id: 'watch', name: 'WebVideoFilterWatch',
		choices: () => [['new', label('WebVideoWatchNew')], ['watching', label('WebVideoWatchWatching')], ['done', label('WebVideoWatched')]],
		test: (item, value) => { const seen = watchOf(item); return value === (!seen ? 'new' : seen.done ? 'done' : 'watching'); }
	},
	{
		id: 'saved', name: 'WebVideoFilterSaved',
		choices: () => [1, 7, 30, 365].map((days) => [String(days), label(`WebVideoSaved${days}`)]),
		test: (item, value) => item.time >= new Date().setHours(0, 0, 0, 0) - (Number(value) - 1) * DAY
	},
	{
		id: 'place', name: 'WebVideoFilterPlace',
		choices: () => video.places.map((place, index) => [String(index), place]),
		test: (item, value) => item.place === Number(value)
	},
	{
		id: 'group', name: 'WebVideoFilterGroup',
		// 「/」はフォルダの名前に使えないので、フォルダで分けていない番組を表すのに使う
		choices: () => {
			const groups = videoValues(videoGenre).sort(compareName).map((group) => [group, group]);
			return groups.length ? [...groups, ['/', label('WebVideoNoGroup')]] : [];
		},
		test: (item, value) => (videoGenre(item) || '/') === value
	},
	{
		id: 'year', name: 'WebVideoFilterYear',
		choices: () => videoValues(videoYear).sort().reverse().map((year) => [year, year]),
		test: (item, value) => videoYear(item) === value
	},
	{
		id: 'length', name: 'WebVideoFilterLength',
		choices: () => VIDEO_LENGTHS.map((from) => [String(from), label(`WebVideoLength${from}`)]),
		test: (item, value) => {
			const minutes = videoLength(item) / 60;
			const to = VIDEO_LENGTHS[VIDEO_LENGTHS.indexOf(Number(value)) + 1] || Infinity;
			return minutes > 0 && minutes >= Number(value) && minutes < to;
		}
	}
];
const VIDEO_LENGTHS = [0, 10, 30, 60, 120];

// 番組に出てくる値を、重ならないように集める
const videoValues = (read) => [...new Set(video.items.map(read))].filter(Boolean);
const videoLength = (item) => (video.details[item.id] || [0])[0];

// 放送年。名前に入っている放送日、ファイルに書き込まれた放送日、名前に入っている年の順に使う
function videoYear(item) {
	if (item.date === undefined) {
		item.date = (/((?:19|20)\d\d)年\d{1,2}月\d{1,2}日/.exec(item.name.normalize('NFKC')) || [])[1] || '';
		item.year = (/((?:19|20)\d\d)年/.exec(item.name.normalize('NFKC')) || [])[1] || '';
	}
	return item.date || String((video.details[item.id] || [])[1] || '') || item.year;
}

// 番組の長さと放送日の年。ファイルを読んで調べるので、初めてのときは時間がかかり、少しずつ増える
async function loadVideoDetails(detailed) {
	try { video.details = await api('GET', '/api/videos/details'); } catch (error) { return; }
	video.detailed = detailed;
	video.foundFor = '';
	buildVideoFilters();
	showVideos(true);
	if ($('videoFilter').value.trim()) searchVideoText();
}

function showVideoStatus() {
	$('videoStatus').hidden = !video.rebuilding && (video.detailed < 0 || !video.items.length);
	$('videoStatus').textContent = video.rebuilding ? label('WebVideoRebuilding') : label('WebVideoChecking', formatNumber(Math.max(video.detailed, 0)), formatNumber(video.items.length));
}

// 画面を開いている間、調べ終わった数を確かめる
async function watchVideoDetails() {
	clearTimeout(video.timer);
	if ($('viewVideo').hidden || !video.loaded || video.loading) return;
	try {
		const data = await api('GET', '/api/videos');
		if (data.version && data.version !== video.version) { loadVideos(); return; }
		if (data.detailed !== video.detailed) await loadVideoDetails(data.detailed);
		if (data.detailed < 0) return;
	} catch (error) { /* つながらないときは、次にもう一度確かめる */ }
	video.timer = setTimeout(watchVideoDetails, video.detailed > 0 ? 30000 : 3000);
}

// 説明文は大きいので、TVerRecの側で探す
async function searchVideoText() {
	const text = $('videoFilter').value.trim();
	if (!text || video.foundFor === text) return;
	try {
		const { ids } = await api('GET', `/api/videos/search?text=${encodeURIComponent(text)}`);
		if ($('videoFilter').value.trim() !== text) return;
		Object.assign(video, { found: new Set(ids), foundFor: text });
		showVideos(true);
	} catch (error) { console.warn(error); }
}

function buildVideoFilters() {
	const box = $('videoFilters');
	showVideoStatus();
	const fields = VIDEO_FILTERS.map((filter) => ({ filter, choices: filter.choices() })).filter(({ choices }) => choices.length > 1).map(({ filter, choices }) => {
		if (!choices.some(([value]) => value === video.filters[filter.id])) delete video.filters[filter.id];
		const select = el('select', {}, [el('option', { value: '', textContent: label('WebVideoFilterAll') }), ...choices.map(([value, name]) => el('option', { value, textContent: name }))]);
		select.value = video.filters[filter.id] || '';
		select.addEventListener('change', () => { if (select.value) video.filters[filter.id] = select.value; else delete video.filters[filter.id]; showVideos(); });
		return el('label', {}, [el('span', { textContent: label(filter.name) }), select]);
	});
	const clear = setLabel(el('button', { type: 'button', className: 'btn', id: 'videoFilterClear' }), 'WebVideoFilterClear');
	clear.addEventListener('click', () => { video.filters = {}; buildVideoFilters(); showVideos(); });
	box.replaceChildren(...fields, clear);
}

function toggleVideoFilters() {
	const box = $('videoFilters');
	box.hidden = !box.hidden;
	$('videoFilterOpen').setAttribute('aria-expanded', String(!box.hidden));
}

// 検索の言葉を、全角・半角と大文字・小文字の違いをなくして、空白で分ける
const splitWords = (text) => text.normalize('NFKC').toLowerCase().split(/\s+/).filter(Boolean);
const hasWords = (item, words) => words.every((word) => videoText(item).includes(word));

// 番組の名前の下に並べる、シリーズ・日付・長さ・大きさ
function videoFacts(item) {
	const length = videoLength(item);
	return [VIDEO_GROUPS[video.sort] ? '' : item.series, formatDay(item.time), length ? formatClock(length) : '', item.size < 0 ? '' : formatBytes(item.size)].filter(Boolean).join(' · ');
}

const buildVideoMark = (key) => setLabel(el('span', { className: 'video-mark' }), key);

// 再生できない・視聴済みの印か、途中まで見た位置の棒を作る(どれでもなければnull)
function buildVideoState(item) {
	const seen = watchOf(item);
	if (!item.playable) return buildVideoMark(item.size < 0 ? 'WebVideoUnreadable' : 'WebVideoNotPlayable');
	if (!seen) return null;
	if (seen.done) return buildVideoMark('WebVideoWatched');
	if (!seen.at) return null;
	const bar = el('i');
	bar.style.width = `${seen.at / seen.of * 100}%`;
	return el('span', { className: 'video-progress', title: `${formatClock(seen.at)} / ${formatClock(seen.of)}` }, bar);
}

function buildVideoItem(item) {
	const button = el('button', { type: 'button', className: 'video-item' }, [el('span', { className: 'video-name', textContent: item.name }), el('span', { className: 'video-facts', textContent: videoFacts(item) })]);
	button.dataset.id = item.id;
	if (video.current && video.current.id === item.id) button.setAttribute('aria-current', 'true');
	if (video.foundFor && !hasWords(item, splitWords(video.foundFor))) button.append(buildVideoMark('WebVideoTextMatch'));
	const mark = buildVideoState(item);
	if (mark) button.append(mark);
	button.addEventListener('click', () => playVideo(item, video.sort === 'list'));
	return button;
}

// 番組が多いと、並べるだけで時間がかかるので、少しずつ並べる
function appendVideos(box, items, from = 0, count = VIDEO_PAGE) {
	const to = from + count;
	box.append(...items.slice(from, to).map((item) => buildVideoItem(item)));
	if (items.length <= to) return;
	const more = el('button', { type: 'button', className: 'btn video-more', textContent: label('WebVideoMore') });
	more.addEventListener('click', () => { more.remove(); appendVideos(box, items, to); });
	box.append(more);
}

// 検索に使う文字。macOSのファイル名は、濁点が別の文字に分かれていることがあるので、そろえておく。番組が多いと時間がかかるので、1度だけ作る
function videoText(item) {
	if (item.text === undefined) item.text = `${item.series} ${item.name}`.normalize('NFKC').toLowerCase();
	return item.text;
}

// 検索の言葉と、選んだ条件のすべてに合う番組を選ぶ(説明文で見つけた番組は、今の検索の言葉で探したものだけを使う)
function filterVideos(source, words, filters) {
	const text = $('videoFilter').value.trim();
	const isFound = (item) => hasWords(item, words) || (video.foundFor === text && video.found.has(item.id));
	return source.filter((item) => filters.every((filter) => filter.test(item, video.filters[filter.id])) && isFound(item));
}

function showVideoCount(count, isFiltered) {
	$('videoCount').textContent = isFiltered ? label('WebVideoCountFiltered', formatNumber(count), formatNumber(video.items.length)) : label('WebVideoCount', formatNumber(count));
	if (video.loading) $('videoCount').textContent += ` · ${label('WebVideoScanning')}`;
}

// 条件を閉じていても、絞り込んでいることが分かるようにする
function showFilterCount(count) {
	setLabel($('videoFilterOpen'), count ? 'WebVideoFilterOn' : 'WebVideoFilterOpen', count);
	if ($('videoFilterClear')) $('videoFilterClear').disabled = !count;
}

// 番組が1つも無いときの案内
function buildVideoEmpty() {
	const key = video.hasFolder ? 'WebVideoEmpty' : 'WebVideoNoFolder';
	if (video.sort === 'list' && !watchListItems().length) return el('p', { className: 'video-empty', textContent: label('WebWatchListEmpty') });
	return el('p', { className: 'video-empty', textContent: label(video.items.length ? 'WebVideoNoMatch' : key) });
}

// Macのフォルダの名前は、濁点が離れて表示されることがあるので、そろえて表示する
const showPath = (path = '') => path.normalize('NFC');

// 保存先の中での場所(names)を、保存先からの場所にする。保存先の場所を受け取っていない端末では、空文字列
function videoPath(place, names) {
	const root = (video.roots || [])[place];
	if (!root) return '';
	const separator = root.includes('\\') ? '\\' : '/';
	return showPath([root.replace(/[\\/]$/, ''), ...names].join(separator) || root);
}

// 番組のフォルダまでの、フォルダの名前
const videoFolders = (item) => [...(item.parent || '').split('/'), item.series].filter(Boolean).map(showPath);

const compareName = (a, b) => a.localeCompare(b, document.documentElement.lang, { numeric: true });

// たためるまとまり(シリーズか、フォルダ)を並べる。nodes: key、name、count、paths(場所を返す関数)、children(中のフォルダ)、items(番組)。openedは、開いておくまとまりのkey
function appendVideoGroups(box, nodes, opened, from = 0) {
	// 中身が多いと、並べるだけで時間がかかるので、少しずつ並べる。開いておくフォルダまでは、並べる
	const to = Math.max(from + VIDEO_PAGE, nodes.findLastIndex((node) => opened.has(node.key)) + 1);
	for (const node of nodes.slice(from, to)) {
		const details = el('details', { className: 'video-group' }, el('summary', {}, [el('span', { textContent: node.name }), el('small', { textContent: label('WebVideoCount', formatNumber(node.count)) })]));
		details.dataset.key = node.key;
		// 中身は、開いたときに並べる
		const fill = () => {
			if (details.childElementCount > 1) return;
			const body = el('div', { className: 'video-branch' }, node.paths().filter(Boolean).map((path) => el('p', { className: 'video-path', textContent: path })));
			details.append(body);
			appendVideoGroups(body, node.children, opened);
			appendVideos(body, node.items);
		};
		details.addEventListener('toggle', () => { if (details.open) fill(); });
		// 1つしかなければ、開いておく
		if (nodes.length === 1 || opened.has(node.key)) { details.open = true; fill(); }
		box.append(details);
	}
	if (nodes.length <= to) return;
	const more = el('button', { type: 'button', className: 'btn video-more', textContent: label('WebVideoMore') });
	more.addEventListener('click', () => { more.remove(); appendVideoGroups(box, nodes, new Set(), to); });
	box.append(more);
}

// シリーズごとのまとまり。同じ名前のフォルダがいくつかあれば、1つにまとめる
function videoSeriesNodes(items) {
	const groups = new Map();
	for (const item of items) { if (!groups.has(item.series)) groups.set(item.series, []); groups.get(item.series).push(item); }
	return [...groups.keys()].sort((a, b) => (!a - !b) || compareName(a, b)).map((name) => {
		const list = groups.get(name);
		return { key: name, name: name || label('WebVideoNoSeries'), count: list.length, paths: () => [...new Set(list.map((item) => videoPath(item.place, videoFolders(item))))], children: [], items: list };
	});
}

// 保存先のフォルダの構成のとおりのまとまり
function videoFolderNodes(items) {
	// 番組は何万本もあるので、先にフォルダごとにまとめてから、フォルダの数だけたどる
	const folders = new Map();
	for (const item of items) { const id = `${item.place}/${item.parent}/${item.series}`; if (!folders.has(id)) folders.set(id, []); folders.get(id).push(item); }
	const top = { nodes: new Map() };
	for (const list of folders.values()) {
		const [{ place }] = list;
		const names = videoFolders(list[0]);
		let parent = top;
		for (let depth = 0; depth <= names.length; depth++) {
			const name = depth ? names[depth - 1] : place;
			let node = parent.nodes.get(name);
			if (!node) {
				node = { key: JSON.stringify([place, ...names.slice(0, depth)]), name: depth ? name : (video.places[place] || ''), place, folders: names.slice(0, depth), count: 0, nodes: new Map(), items: [] };
				parent.nodes.set(name, node);
			}
			node.count += list.length;
			parent = node;
		}
		parent.items = parent.items.concat(list);
	}
	// 場所は、保存先と、番組が直接入っているフォルダに表示する(途中のフォルダは、ツリーの並びで分かる)
	const finish = (nodes) => [...nodes.values()].map((node) => Object.assign(node, { paths: () => (!node.folders.length || node.items.length ? [videoPath(node.place, node.folders)] : []), children: finish(node.nodes).sort((a, b) => compareName(a.name, b.name)) }));
	return finish(top.nodes).sort((a, b) => a.place - b.place);
}

// 並べ方ごとの、まとまりの作り方。ここにない並べ方では、まとめずに並べる
const VIDEO_GROUPS = { series: videoSeriesNodes, folder: videoFolderNodes };

// isUpdate: 選んでいる途中で一覧が新しくなったとき。並べた数、開いたフォルダ、見ている位置を変えない
function showVideos(isUpdate = false) {
	for (const button of $('videoSort').children) button.setAttribute('aria-pressed', String(button.dataset.sort === video.sort));
	const words = splitWords($('videoFilter').value);
	const filters = VIDEO_FILTERS.filter((filter) => video.filters[filter.id]);
	const isFiltered = words.length > 0 || filters.length > 0;
	const source = video.sort === 'list' ? watchListItems() : video.items;
	const items = isFiltered ? filterVideos(source, words, filters) : source;
	$('videoWatchList').hidden = video.sort !== 'list';
	showFilterCount(filters.length);
	$('videoCollapse').hidden = !VIDEO_GROUPS[video.sort];
	showVideoCount(items.length, isFiltered);
	const box = $('videoList');
	if (!items.length) { box.replaceChildren(buildVideoEmpty()); return; }
	// 並べ直す前に、今の並べた数、開いたフォルダ、見ている位置を控える
	const kept = isUpdate ? { top: box.scrollTop, shown: box.querySelectorAll(':scope > .video-item').length, opened: [...box.querySelectorAll('details[open]')].map((details) => details.dataset.key) } : { top: 0, shown: 0, opened: [] };
	box.replaceChildren();
	const toGroups = VIDEO_GROUPS[video.sort];
	if (toGroups) appendVideoGroups(box, toGroups(items), new Set(kept.opened));
	else appendVideos(box, items, 0, Math.max(VIDEO_PAGE, kept.shown));
	box.scrollTop = kept.top;
}

// mode: 空なら今の一覧、refreshなら変わったところだけ、rebuildなら最初からすべてを調べ直す
async function loadVideos(mode = '') {
	if (video.loading) return;
	video.loading = true;
	$('videoRefresh').disabled = $('videoRebuild').disabled = true;
	const waiting = video.loaded ? [mode === 'rebuild' ? 'videoRebuild' : 'videoRefresh'] : ['videoCount', 'videoList'];
	setBusy(true, ...waiting);
	if (video.loaded) showVideos(true); else $('videoCount').textContent = label('WebVideoScanning');
	try {
		// 起動した直後は、前に残した一覧が先に届き、探し終わると、新しい一覧に変わる
		let data = await api('GET', `/api/videos${mode ? `?${mode}=1` : ''}`);
		for (;;) {
			video.hasFolder = data.hasFolder;
			video.places = data.places;
			video.roots = data.roots;
			video.rebuilding = data.rebuilding;
			showVideoStatus();
			if (data.version && data.version !== video.version) {
				const items = await api('GET', '/api/videos/list');
				const isUpdate = video.loaded;
				Object.assign(video, { items, version: data.version, loaded: true });
				setBusy(false, 'videoList');
				buildVideoFilters();
				showVideos(isUpdate);
			}
			if (!data.scanning) break;
			await new Promise((resolve) => { setTimeout(resolve, video.loaded ? 2000 : 500); });
			data = await api('GET', '/api/videos');
		}
	} catch (error) { showMessage(error.message); }
	setBusy(false, ...waiting);
	video.loading = false;
	video.rebuilding = false;
	$('videoRefresh').disabled = $('videoRebuild').disabled = false;
	showVideoStatus();
	if (video.loaded) { showVideos(true); watchVideoDetails(); } else $('videoCount').textContent = '';
}

function openVideo() {
	showView('viewVideo');
	loadWatch();
	loadWatchList();
	if (video.loaded) { showVideos(true); watchVideoDetails(); } else loadVideos();
}

function stopVideo() {
	const screen = $('videoScreen');
	saveWatch();
	video.current = null;
	video.isMarked = false;
	video.isDigest = false;
	showWatchButton();
	screen.pause();
	// 読み込みも止める
	screen.removeAttribute('src');
	screen.load();
	screen.hidden = true;
}

function showVideoNotes(chapters, highlights, languages) {
	showChapters(chapters);
	showHighlights(highlights);
	showCaptions(languages);
}

function playVideo(item, isQueued = false) {
	stopVideo();
	video.current = item;
	video.isQueued = isQueued;
	video.retry = 0;
	for (const button of document.querySelectorAll('.video-item')) { if (button.dataset.id === item.id) button.setAttribute('aria-current', 'true'); else button.removeAttribute('aria-current'); }
	$('videoName').textContent = item.name;
	$('videoNote').textContent = item.playable ? [item.series, formatDay(item.time), formatBytes(item.size)].filter(Boolean).join(' · ') : label(item.size < 0 ? 'WebVideoUnreadableText' : 'WebVideoNotPlayableText');
	$('videoPath').textContent = videoPath(item.place, videoFolders(item));
	$('videoText').textContent = '';
	showVideoNotes([], [], []);
	api('GET', `/api/videos/detail?id=${item.id}`).then(({ text, chapters, highlights, languages }) => { if (video.current !== item) return; $('videoText').textContent = text; if (item.playable) showVideoNotes(chapters, highlights, languages); }).catch(() => { /* 説明文は空のままにする */ });
	$('videoBlank').hidden = true;
	$('videoPlayer').scrollIntoView({ block: 'nearest' });
	showWatchButton();
	if (!item.playable) return;
	const seen = watchOf(item);
	startVideo(seen && !seen.done ? seen.at : 0);
}

// AIに頼んで作った目次か見どころを並べる。押すと、その場面から再生する
function showScenes(box, list, scenes) {
	$(box).hidden = !scenes.length;
	$(list).replaceChildren(...scenes.map((scene) => {
		const time = scene.to ? `${formatClock(scene.at)} – ${formatClock(scene.to)}` : formatClock(scene.at);
		const button = el('button', { type: 'button', className: 'video-chapter' }, [el('time', { textContent: time }), el('span', { textContent: scene.title })]);
		button.addEventListener('click', () => {
			seekVideo(scene.at);
			$('videoScreen').play().catch(() => { /* 再生ボタンが押されるのを待つ */ });
		});
		return el('li', {}, button);
	}));
}

function seekVideo(at) {
	const screen = $('videoScreen');
	// 読み込む前なら、読み込んだあとに移る
	if (screen.readyState) screen.currentTime = at; else video.start = at;
}

function showChapters(chapters) {
	video.chapters = chapters;
	showScenes('videoChapters', 'videoChapterList', chapters);
	markScenes();
}

function showHighlights(highlights) {
	video.highlights = highlights;
	showScenes('videoHighlights', 'videoHighlightList', highlights);
	showDigestButton();
	markScenes();
}

// いまの場面の目次と見どころに、印を付ける
function markScenes() {
	const at = $('videoScreen').currentTime + 0.5;
	for (const [list, scenes] of [['videoChapterList', video.chapters], ['videoHighlightList', video.highlights]]) {
		const now = scenes.reduce((found, scene, index) => (scene.at <= at && (!scene.to || at < scene.to) ? index : found), -1);
		[...$(list).children].forEach((item, index) => { if (index === now) item.firstChild.setAttribute('aria-current', 'true'); else item.firstChild.removeAttribute('aria-current'); });
	}
}

async function clearScenes(name, show) {
	const item = video.current;
	try {
		await api('POST', `/api/videos/${name}/clear`, { id: item.id });
		if (video.current === item) show([]);
	} catch (error) { showMessage(error.message); }
}

// 見どころだけの再生。飛ばして見るので、その間は、見た記録を変えない
function showDigestButton() {
	const total = video.highlights.reduce((sum, scene) => sum + scene.to - scene.at, 0);
	setLabel($('videoHighlightPlay'), video.isDigest ? 'WebHighlightStop' : 'WebHighlightPlay', formatClock(total));
	$('videoHighlightPlay').setAttribute('aria-pressed', String(video.isDigest));
}

function startDigest() {
	const screen = $('videoScreen');
	saveWatch();
	Object.assign(video, { isDigest: true, digestFrom: video.start || screen.currentTime });
	showDigestButton();
	seekVideo(video.highlights[0].at);
	screen.play().catch(() => { /* 再生ボタンが押されるのを待つ */ });
}

// ふつうの再生に戻すときは、見どころを見る前の位置に戻る
function stopDigest() {
	video.isDigest = false;
	showDigestButton();
	seekVideo(video.digestFrom);
}

// 見どころの場面を外れたら、次の場面に移る
function stepDigest() {
	const screen = $('videoScreen');
	if (!video.isDigest || screen.seeking || video.start) return;
	const at = screen.currentTime;
	if (video.highlights.some((scene) => at >= scene.at - 0.5 && at < scene.to)) return;
	const next = video.highlights.find((scene) => scene.at > at);
	if (next) screen.currentTime = next.at; else { screen.pause(); stopDigest(); }
}

// AIが翻訳した字幕。選んだ言語は、次の番組でも使う
function showCaptions(languages) {
	const names = typeof Intl.DisplayNames === 'function' ? new Intl.DisplayNames([document.documentElement.lang], { type: 'language', fallback: 'code' }) : { of: (language) => language };
	const select = $('videoCaptionLang');
	$('videoCaption').hidden = !languages.length;
	select.replaceChildren(el('option', { value: '', textContent: label('WebVideoCaptionNone') }), ...languages.map((language) => el('option', { value: language, textContent: names.of(language) })));
	select.value = languages.includes(video.caption) ? video.caption : '';
	showCaption();
}

function showCaption() {
	const screen = $('videoScreen');
	const select = $('videoCaptionLang');
	for (const track of screen.querySelectorAll('track')) track.remove();
	if (!select.value) return;
	const track = el('track', { kind: 'subtitles', srclang: select.value, label: select.selectedOptions[0].textContent, src: `/api/videos/subtitles?id=${video.current.id}&lang=${select.value}` });
	screen.append(track);
	track.track.mode = 'showing';
}

// 見ている番組と位置をTVerRecに伝える。AIに「いま何の話?」と聞くときに使う
function reportNow(isForced = false) {
	const screen = $('videoScreen');
	if (!video.current || !screen.readyState || video.start || (!isForced && Date.now() - video.reportedAt < 15000)) return;
	video.reportedAt = Date.now();
	api('POST', '/api/videos/now', { id: video.current.id, at: Math.floor(screen.currentTime), paused: screen.paused }).catch(() => { /* 次に伝える */ });
}

// AIが選んだ番組のリスト。番組の名前で届くので、一覧の番組と突き合わせる
async function loadWatchList() {
	try { video.watchList = await api('GET', '/api/videos/playlist'); } catch (error) { return; }
	showWatchList();
	if (video.loaded && video.sort === 'list') showVideos(true);
}

function showWatchList() {
	const { title, names } = video.watchList;
	$('videoSortList').hidden = !names.length;
	if (!names.length && video.sort === 'list') { video.sort = 'new'; if (video.loaded) showVideos(); }
	$('videoWatchListName').textContent = title || label('WebWatchList');
	$('videoWatchList').hidden = video.sort !== 'list';
}

function watchListItems() {
	const found = new Map();
	for (const item of video.items) { const name = watchName(item); if (!found.has(name)) found.set(name, item); }
	return video.watchList.names.map((name) => found.get(name)).filter(Boolean);
}

async function clearWatchList() {
	try {
		await api('POST', '/api/videos/playlist/clear', {});
		video.watchList = { title: '', names: [] };
		showWatchList();
	} catch (error) { showMessage(error.message); }
}

// リストから再生した番組が終わったら、リストの次の番組を再生する
function playNext() {
	if (!video.isQueued) return;
	const items = watchListItems();
	const index = items.findIndex((item) => item.id === video.current.id);
	const next = index < 0 ? null : items.slice(index + 1).find((item) => item.playable);
	if (next) playVideo(next, true);
}

function startVideo(from) {
	const screen = $('videoScreen');
	video.start = from;
	screen.hidden = false;
	screen.src = `/api/video/${video.current.id}`;
	// 自動では始められないブラウザーでは、再生ボタンを押してもらう
	screen.play().catch(() => { /* 再生ボタンが押されるのを待つ */ });
}

function watchVideo(screen) {
	// 読み込んでいる間にほかのタブへ移ったときは、始めずに止めておく
	screen.addEventListener('play', () => { if ($('viewVideo').hidden) screen.pause(); });
	screen.addEventListener('loadedmetadata', () => { if (video.start) { screen.currentTime = Math.min(video.start, screen.duration - 1); video.start = 0; } });
	screen.addEventListener('timeupdate', () => { stepDigest(); markScenes(); reportNow(); if (Date.now() - video.savedAt > 30000) saveWatch(); });
	screen.addEventListener('pause', () => { saveWatch(); reportNow(true); });
	screen.addEventListener('seeked', () => reportNow(true));
	screen.addEventListener('ended', () => {
		// 見どころの再生から戻って、もう終わりの位置にいないとき
		if (!screen.ended) return;
		if (video.isDigest) { stopDigest(); return; }
		saveWatch(true);
		playNext();
	});
	screen.addEventListener('playing', () => { video.retry = 0; reportNow(true); });
	// 端末を休ませたときや、通信が切れたときは、続きから読み込み直す
	screen.addEventListener('error', () => {
		if (!video.current || !screen.error) return;
		const at = video.start || screen.currentTime;
		if (screen.error.code === MediaError.MEDIA_ERR_NETWORK && video.retry < 3) {
			video.retry += 1;
			const item = video.current;
			setTimeout(() => { if (video.current === item) startVideo(at); }, 1000 * video.retry);
		} else $('videoNote').textContent = label('WebVideoError');
	});
	// タブを閉じたり、ほかのアプリに切り替えたりする前に、位置を覚える
	// 戻ってきたときは、ほかの端末で見た記録を受け取る
	document.addEventListener('visibilitychange', () => { if (document.hidden) saveWatch(); else if (!$('viewVideo').hidden) { loadWatch(); loadWatchList(); watchVideoDetails(); } });
}

// ---------------------------------------------------------------- ほかの配信サービス(NetflixとPrime Video)の視聴履歴の取り込み
// 配信サービスとTVerに共通の番号はないので、番組名、シーズン、話数、副題で照合する。
// 視聴履歴は、このブラウザーの中だけで読む。TVerRecには、選んだ番組の番号だけを送る
const vod = { saved: [] };

// 比べるための文字。記号、空白、全角と半角、大文字と小文字の違いをなくす
const matchText = (text) => text.normalize('NFKC').toLowerCase().replace(/[^\p{L}\p{N}]/gu, '');

const KANJI_NUMBERS = '一二三四五六七八九';
// 「第十二話」のような漢数字(99まで)を、数字にする
const kanjiToNumber = (text) => text.replace(/第([一二三四五六七八九]?)(十?)([一二三四五六七八九]?)(?=[話回夜章期])/g, (all, tens, ten, ones) => {
	if (!tens && !ten && !ones) return all;
	const digit = (char) => KANJI_NUMBERS.indexOf(char) + 1;
	return `第${ten ? (tens ? digit(tens) : 1) * 10 + (ones ? digit(ones) : 0) : digit(tens || ones)}`;
});
const plainText = (text) => kanjiToNumber(text.normalize('NFKC')).trim();

// シーズンの書き方(第2期、第3シリーズ、2nd SEASON、シーズン2、パート2)
const SEASON_PATTERN = /(?:第\s*(\d+)\s*(?:期|シリーズ|シーズン|部)|(\d+)(?:st|nd|rd|th)\s*(?:season|シーズン)|(?:season|シーズン|シリーズ|パート|part)\s*(\d+)|リミテッドシリーズ)/i;
// 話数の書き方(第3話、#3、エピソード3、EPISODE.3、DIG 03、3話)
const NUMBER_PATTERNS = [/第\s*(\d+)(?!\d|\s*(?:期|シリーズ|シーズン|部))/, /(?:エピソード|episode|page|#)[\s.-]*(\d+)/i, /^[a-z]+[\s.-]+(\d+)(?![a-z\d])/i, /^(\d+)\s*(?:話|回|[.:、]|$)/];
// 番組名の前に付く、放送枠などの言葉
const SLOT_PATTERN = /^(?:(?:tv|テレビ)?アニメ|日曜劇場|(?:[月火水木金土日]曜|連続|金曜ナイト|土曜ナイト)?ドラマ\S{0,3}?|映画)\s*(?=[\s『「【])/i;
// これだけでは、どの回か分からない副題
const COMMON_TITLES = new Set(['前編', '中編', '後編', '前篇', '中篇', '後篇', '最終回', '最終話', '最終章', '特別編', '総集編', '本編', 'スペシャル', 'プロローグ', 'エピローグ', 'pilot']);

function readSeason(text) {
	const found = text.match(SEASON_PATTERN);
	return found ? Number(found[1] || found[2] || found[3] || 1) : 0;
}

// 話数(分からなければ0)と、話数を除いた副題
function readEpisode(text) {
	const source = plainText(text);
	for (const pattern of NUMBER_PATTERNS) {
		const found = source.match(pattern);
		if (found) return { number: Number(found[1]), title: matchText(source.replace(found[0], ' ').replace(/^\s*[話回夜章]/, '')) };
	}
	return { number: 0, title: matchText(source) };
}

// 番組名だけにする(シーズンと、放送枠などの言葉を除く)
const seriesKey = (text) => matchText(plainText(text).replace(SLOT_PATTERN, '').replace(SEASON_PATTERN, ' ').replace(/\s本編\s*$/, ''));

// Netflixの視聴履歴を読む。同じ回を何度か見ていれば、最初(いちばん新しい日付)の行を使う
function readNetflixHistory(rows) {
	const found = new Map();
	for (const [title = '', date = ''] of rows) if (title.trim() && !found.has(title)) found.set(title, { service: 'Netflix', title, date, ways: splitNetflixTitle(title) });
	return [...found.values()];
}

// Prime Videoの視聴履歴を読む。再生するたびに1行あるので、同じ題名の行をまとめ、見た時間を足す
// 場所や回線など、ほかの列は使わない
function readPrimeHistory(head, rows) {
	// 値が、引用符つきの文字("""…""")で書かれていることがある
	const clean = (value = '') => value.trim().replace(/^"(.*)"$/s, '$1').trim();
	const [titleAt, startAt, secondsAt, typeAt, deletedAt] = ['Title', PRIME_START, 'Seconds Viewed', 'Material Type Description', 'Is Deleted'].map((name) => head.indexOf(name));
	const found = new Map();
	for (const row of rows) {
		const title = clean(row[titleAt]);
		const type = clean(row[typeAt]);
		// 予告編や宣伝(Trailer、Promo)と、本人が履歴から消したものは除く
		if (!title || (type && type !== 'Full' && type !== 'Feature') || clean(row[deletedAt]) === 'Yes') continue;
		if (!found.has(title)) found.set(title, { service: 'Prime Video', title, at: 0, seconds: 0, ways: splitPrimeTitle(title) });
		const seen = found.get(title);
		// 日時はUTC。「2026-12-01T10:00:00Z」と「2026-12-01 10:00:00」の、どちらの形もある
		seen.at = Math.max(seen.at, Date.parse(`${clean(row[startAt]).replace(' ', 'T').replace(/Z$/, '')}Z`) || 0);
		seen.seconds += Number(clean(row[secondsAt])) || 0;
	}
	// ほとんど見ていないものは、見たことにしない。短いものは、途中でやめたかもしれないので、確かめてもらう
	return [...found.values()].filter((seen) => secondsAt < 0 || seen.seconds >= 60).map((seen) => {
		const day = new Date(seen.at);
		return { ...seen, date: seen.at ? `${day.getFullYear()}/${day.getMonth() + 1}/${day.getDate()}` : '', minutes: Math.round(seen.seconds / 60), isShort: seen.seconds < 600 };
	});
}

// 視聴履歴のファイルを、見出しの列でどのサービスか見分けて読む。どれでもなければnull
const PRIME_START = 'Playback Start Datetime (UTC)';
function readVodHistory(text) {
	const [first = [], ...rows] = parseCsv(text.replace(/^\uFEFF/, '')).map((record) => record.fields);
	const head = first.map((name) => name.trim());
	if (head.length === 2 && head[0] === 'Title' && head[1] === 'Date') return readNetflixHistory(rows);
	if (head.includes('Title') && head.includes(PRIME_START)) return readPrimeHistory(head, rows);
	return null;
}

// 「番組名: シーズン1: 第1話」を分ける。番組名や副題にも「: 」が入るので、考えられる分け方をすべて返す
function splitNetflixTitle(title) {
	const parts = plainText(title).split(/:\s+/);
	if (parts.length === 1) return [{ series: seriesKey(title), season: 0, isMovie: true }];
	const at = parts.findIndex((part, index) => index > 0 && SEASON_PATTERN.test(part));
	if (at > 0 && at < parts.length - 1) return [{ series: seriesKey(parts.slice(0, at).join(' ')), season: readSeason(parts[at]), ...readEpisode(parts.slice(at + 1).join(' ')) }];
	const ways = [];
	for (let i = 1; i < parts.length; i++) {
		const episode = readEpisode(parts.slice(i).join(' '));
		ways.push({ series: seriesKey(parts.slice(0, i).join(' ')), season: 0, ...episode });
		// シーズンの場所に、続編の題名が入ることがある(「結婚できない男: まだ結婚できない男: 第10話」)
		if (i > 1) ways.push({ series: seriesKey(parts[i - 1]), season: 0, ...episode });
	}
	return ways;
}

// Prime Videoの題名に付く、番組名ではない言葉(【TBSオンデマンド】、(字幕版)、[Ultra HD] など)
const PRIME_TAG_PATTERN = /【[^】]*(?:オンデマンド|FOD|Paravi)[^】]*】|[([](?:字幕版?|吹替版?|4K UHD|UHD|Ultra HD|HD|SD)[)\]]/gi;

// Prime Videoの「第1話-番組名 - シーズン1」を分ける。映画は題名だけ。番組名や副題にも「-」が入るので、考えられる分け方をすべて返す
function splitPrimeTitle(title) {
	const source = plainText(title).replace(PRIME_TAG_PATTERN, ' ').trim();
	const ways = [{ series: seriesKey(source), season: 0, isMovie: true }];
	for (const { index } of source.matchAll(/[-–]/g)) {
		const rest = source.slice(index + 1);
		ways.push({ series: seriesKey(rest), season: readSeason(rest), ...readEpisode(source.slice(0, index)) });
	}
	return ways;
}

// 保存した番組の名前「番組名 シーズン名 放送日 Ep番号 副題」を分ける。放送日も番号も付けない設定のときは、フォルダの名前を番組名とみなす
function splitVideoName(item) {
	const name = plainText(item.name);
	const mark = name.match(/\s(?:(?:\d{4}年)?\d{1,2}月\d{1,2}日(?:放送|配信)?|\d{4}-\d{1,2}-\d{1,2}\S*)(?:\s+Ep(\d+))?(?=\s|$)|\sEp(\d+)(?=\s|$)/);
	// フォルダの名前の最後に付けた番組ID(addSeriesIdToDir)は、番組名に含めない
	const folder = plainText(item.series).replace(/\s*\(sr[0-9a-z]+\)$/, '');
	let series = folder;
	let rest = folder && name.startsWith(folder) ? name.slice(folder.length) : name;
	if (mark) { series = name.slice(0, mark.index); rest = name.slice(mark.index + mark[0].length); }
	const episode = readEpisode(rest.trim());
	// 副題に話数がなければ、TVerの番号を使う
	return { keys: new Set([series, folder].map(seriesKey).filter(Boolean)), season: readSeason(series) || readSeason(folder), title: episode.title, number: episode.number || Number((mark && (mark[1] || mark[2])) || 0) };
}

const isSameTitle = (a, b) => a.length >= 3 && b.length >= 3 && !COMMON_TITLES.has(a) && !COMMON_TITLES.has(b) && (a === b || (Math.min(a.length, b.length) >= 5 && (a.includes(b) || b.includes(a))));

// 同じ番組名の2つを比べる。2=同じ回、1=同じ回かもしれない、0=違う回
function compareEpisode(seen, saved) {
	if (seen.season && saved.season && seen.season !== saved.season) return 0;
	const isSame = isSameTitle(seen.title, saved.title);
	const isSameNumber = seen.number > 0 && seen.number === saved.number;
	if (!isSame && !isSameNumber) return 0;
	// 片方にだけ2期以降と書いてあるときは、違うシーズンの同じ話数かもしれない
	const isSeasonClear = seen.season === saved.season || Math.max(seen.season, saved.season) <= 1;
	if (isSame) return isSeasonClear || isSameNumber ? 2 : 1;
	return isSeasonClear && !(seen.title && saved.title) ? 2 : 1;
}

// 視聴履歴と、保存した番組を照合する。まだ見た記録のない番組だけを、確からしい順に返す
function matchVod(history, items) {
	const bySeries = new Map();
	for (const item of items) {
		if (watchOf(item)) continue;
		const saved = { item, ...splitVideoName(item) };
		for (const key of saved.keys) { if (!bySeries.has(key)) bySeries.set(key, []); bySeries.get(key).push(saved); }
	}
	const found = new Map();
	const add = (item, seen, level) => { const before = found.get(item.id); if (level && (!before || before.level < level)) found.set(item.id, { item, seen, level }); };
	for (const seen of history) {
		for (const way of seen.ways) {
			const list = way.series ? bySeries.get(way.series) || [] : [];
			// 映画など。同じ名前の番組が何本もあるときは、どれを見たか分からない
			if (way.isMovie) { if (list.length === 1) add(list[0].item, seen, 1); } else for (const saved of list) add(saved.item, seen, Math.min(compareEpisode(way, saved), seen.isShort ? 1 : 2));
		}
	}
	return [...found.values()].sort((a, b) => b.level - a.level || a.item.name.localeCompare(b.item.name, 'ja', { numeric: true }));
}

const vodChosen = () => [...$('vodBody').querySelectorAll('input[data-id]:checked')].map((input) => input.dataset.id);

function countVod() {
	const count = vodChosen().length;
	$('vodSave').disabled = !count;
	setLabel($('vodSave'), 'WebVodSave', formatNumber(count));
}

function buildVodGroup(level, matches) {
	const inputs = matches.map(({ item }) => { const input = el('input', { type: 'checkbox', checked: level === 2, onchange: countVod }); input.dataset.id = item.id; return input; });
	const all = el('input', { type: 'checkbox', checked: level === 2, onchange: () => { for (const input of inputs) input.checked = all.checked; countVod(); } });
	return el('section', {}, [
		el('label', { className: 'pick-head' }, [all, label(level === 2 ? 'WebVodSure' : 'WebVodMaybe', formatNumber(matches.length))]),
		...matches.map(({ item, seen }, index) => el('label', { className: 'pick-item' }, [
			inputs[index],
			el('span', { className: 'proposal-name', textContent: item.name }),
			el('span', { className: 'pick-note', textContent: label(seen.minutes ? 'WebVodSeenTime' : 'WebVodSeen', seen.service, seen.title, seen.date, seen.minutes) }),
		])),
	]);
}

function showVodMatches(history, matches) {
	$('vodNote').textContent = label(matches.length ? 'WebVodFound' : 'WebVodNone', formatNumber(history.length), formatNumber(matches.length));
	$('vodBody').replaceChildren(...[2, 1].map((level) => [level, matches.filter((match) => match.level === level)]).filter(([, list]) => list.length).map(([level, list]) => buildVodGroup(level, list)));
	$('vodSave').hidden = !matches.length;
	countVod();
}

async function readVodFile() {
	const [file] = $('vodFile').files;
	if (!file) return;
	$('vodUndo').hidden = $('vodSave').hidden = true;
	$('vodBody').replaceChildren();
	const history = readVodHistory(await file.text());
	// 同じファイルを、もう一度選べるようにする
	$('vodFile').value = '';
	if (!history) { $('vodNote').textContent = label('WebVodInvalid'); return; }
	showVodMatches(history, matchVod(history, video.items));
}

function openVod() {
	if (!video.loaded) { showMessage(label('WebVideoScanning')); return; }
	$('vodNote').textContent = '';
	$('vodBody').replaceChildren();
	$('vodSave').hidden = $('vodUndo').hidden = true;
	$('dlgVod').showModal();
}

// 選んだ番組をまとめて視聴済みにする(watched)か、いま付けた印を消す(none)
async function saveVod(status) {
	const isUndo = status === 'none';
	const ids = isUndo ? vod.saved : vodChosen();
	const buttons = [$('vodSave'), $('vodUndo')];
	for (const button of buttons) button.disabled = true;
	try {
		const { count } = await api('POST', '/api/videos/watch/import', { ids, status });
		vod.saved = isUndo ? [] : ids;
		$('vodBody').replaceChildren();
		$('vodSave').hidden = true;
		$('vodUndo').hidden = isUndo;
		$('vodNote').textContent = label(isUndo ? 'WebVodUndone' : 'WebVodDone', formatNumber(count));
		await loadWatch();
	} catch (error) { $('vodNote').textContent = error.message; }
	for (const button of buttons) button.disabled = false;
}

// ---------------------------------------------------------------- 視聴済みの番組の移動
const move = { groups: [], timer: 0, isMoving: false };
const formatGb = (size) => (size / 1024 ** 3).toFixed(1);

const moveChosen = () => move.groups.flatMap(({ inputs, videos, folder }) => videos.filter((item, index) => inputs[index].checked).map((item) => ({ id: item.id, folder, size: item.size })));

function countMove() {
	const chosen = moveChosen();
	$('moveStart').disabled = !chosen.length;
	$('moveStart').textContent = label('WebMoveStart', formatNumber(chosen.length), formatGb(chosen.reduce((sum, item) => sum + item.size, 0)));
}

function buildMoveGroup({ name, source, matches, videos }, parents) {
	const choices = matches.length ? matches : parents;
	const group = { source, videos, folder: matches.length === 1 ? matches[0].path : '' };
	const all = el('input', { type: 'checkbox' });
	// 一部だけ選んでいるときは、見出しのチェックを「-」にする(たたんでいても分かるように)
	const countGroup = () => {
		const count = group.inputs.filter((input) => input.checked).length;
		all.checked = count === videos.length;
		all.indeterminate = count > 0 && count < videos.length;
		countMove();
	};
	group.inputs = videos.map(() => el('input', { type: 'checkbox', onchange: countGroup }));
	// 移動先が決まるまでは、選べないようにする
	const setFolder = (folder) => {
		group.folder = folder;
		for (const input of [all, ...group.inputs]) { input.disabled = !folder; input.checked = Boolean(folder); input.indeterminate = false; }
	};
	all.addEventListener('change', () => { for (const input of group.inputs) input.checked = all.checked; countMove(); });
	setFolder(group.folder);
	move.groups.push(group);
	const target = el('span');
	const to = el('div', { className: 'pick-to' }, el('span', { textContent: label('WebMoveFrom', showPath(source)) }));
	const head = [all, el('span', { textContent: label('WebMoveGroup', name, formatNumber(videos.length)) })];
	if (matches.length !== 1) {
		// たたんだままでも選べるように、見出しに置く。選ぶときに、たたまれないようにする
		const select = el('select', { onclick: (event) => event.preventDefault(), onchange: () => { setFolder(select.value); showTarget(); countMove(); } }, [el('option', { value: '', textContent: label('WebMoveChoose') }), ...choices.map(({ path, text }) => el('option', { value: path, textContent: matches.length ? text : `${text}/${name}` }))]);
		select.setAttribute('aria-label', label('WebMoveTo', name));
		to.append(label(matches.length ? 'WebMoveMany' : 'WebMoveNew'));
		head.push(select);
	}
	// 一覧を取り直す前の、移動先と、選ばなかった番組を戻す
	group.restore = (before) => {
		const select = head.find((node) => node.tagName === 'SELECT');
		if (select && choices.some(({ path }) => path === before.folder)) { select.value = before.folder; setFolder(before.folder); showTarget(); }
		if (!group.folder || !before.folder) return;
		videos.forEach((item, index) => { const old = before.videos.findIndex(({ id }) => id === item.id); if (old >= 0) group.inputs[index].checked = before.inputs[old].checked; });
		countGroup();
	};
	// 移動先の場所。新しいフォルダを作るときは、そのフォルダまで
	const showTarget = () => {
		const separator = source.includes('\\') ? '\\' : '/';
		const path = matches.length || !group.folder ? group.folder : `${group.folder.endsWith(separator) ? group.folder.slice(0, -1) : group.folder}${separator}${name}`;
		target.textContent = path ? label('WebMoveTo', showPath(path)) : '';
	};
	showTarget();
	to.append(target);
	all.setAttribute('aria-label', name);
	// 見出しを押すと、たたむ。チェックボックスは、たたんだままでも押せる
	return el('details', { className: 'pick-group', open: true }, [
		el('summary', { className: 'pick-head' }, head),
		to,
		...videos.map((item, index) => el('label', { className: 'pick-item' }, [group.inputs[index], el('span', { className: 'proposal-name', textContent: item.name }), el('span', { className: 'pick-note', textContent: `${formatGb(item.size)} GB` })])),
	]);
}

// 移動しない番組(name、source、target)。同じフォルダの番組は、場所を1回だけ表示する
function buildMoveRest(key, items) {
	const folders = new Map();
	for (const item of items) {
		const id = JSON.stringify([item.source, item.target]);
		if (!folders.has(id)) folders.set(id, []);
		folders.get(id).push(item);
	}
	const parts = [...folders.values()].flatMap((list) => [
		el('div', { className: 'pick-to' }, [['WebMoveFrom', list[0].source], ['WebMoveTo', list[0].target]].filter(([, path]) => path).map(([name, path]) => el('span', { textContent: label(name, showPath(path)) }))),
		el('ul', {}, list.map(({ name }) => el('li', { textContent: name }))),
	]);
	return el('details', { className: 'pick-rest' }, [el('summary', { textContent: label(key, formatNumber(items.length)) }), ...parts]);
}

const foldMoveGroups = (open) => { for (const group of $('moveBody').querySelectorAll('.pick-group')) group.open = open; };

function showMovePlan({ groups, parents, blocked }) {
	move.groups = [];
	const rest = [['WebMoveExists', blocked.exists], ['WebMoveUnchecked', blocked.unchecked], ['WebMoveNoFolder', blocked.noFolder]].filter(([, names]) => names.length);
	$('moveBody').replaceChildren(...groups.map((group) => buildMoveGroup(group, parents)), ...rest.map(([key, names]) => buildMoveRest(key, names)));
	$('moveNote').textContent = groups.length ? '' : label('WebMoveNone');
	$('moveStart').hidden = !groups.length;
	$('moveFold').hidden = groups.length < 2;
	countMove();
}

// 移動の進み具合。画面を閉じても、ほかの画面に移っても分かるように、画面を開くボタンと、上のメニューにも、何本目かを表示する
function showMoveProgress(state) {
	// 最後の番組が終わった直後に、本数が全体を超えないようにする
	const now = formatNumber(Math.min(state.done + 1, state.total));
	const total = formatNumber(state.total);
	let remain = label('WebProgressCalculating');
	if (state.stopping) remain = label('WebMoveStopping');
	else if (state.endAt) remain = state.endAt <= Date.now() ? label('WebProgressSoon') : label('WebProgressRemain', ...describeEnd(state.endAt));
	$('moveProgress').hidden = $('moveStop').hidden = false;
	$('moveStop').disabled = Boolean(state.stopping);
	$('moveProgressText').textContent = [label('WebMoveProgress', now, total), `${formatGb(state.doneBytes)}/${formatGb(state.bytes)} GB`, remain].join(' · ');
	$('moveProgressBar').value = state.bytes ? state.doneBytes / state.bytes : 0;
	const note = [state.current, label('WebMoveFrom', showPath(state.source)), label('WebMoveTo', showPath(state.target)), '', label('WebMoveHint')].join('\n');
	// 読み上げが毎秒繰り返されないように、変わったときだけ書き換える
	if ($('moveNote').textContent !== note) $('moveNote').textContent = note;
	$('videoMove').lastChild.textContent = label('WebMoveProgress', now, total);
	$('videoMove').classList.add('btn-primary');
	$('btnMoving').replaceChildren(el('span', { className: 'is-busy' }), el('span', { textContent: [label('WebMoveProgress', now, total), ...(state.endAt && !state.stopping ? [remain] : [])].join(' · ') }));
	if (!move.isMoving) { move.isMoving = true; updateNav(); }
}

function endMoveProgress() {
	$('moveProgress').hidden = $('moveStop').hidden = true;
	setLabel($('videoMove'), 'WebMoveOpen');
	$('videoMove').classList.remove('btn-primary');
	move.isMoving = false;
	updateNav();
}

// 移動の進み具合を、終わるまで繰り返し確かめる。画面を閉じても続け、終わったら、番組の一覧を新しくする
async function watchMove() {
	clearTimeout(move.timer);
	try {
		const { state } = await api('GET', '/api/videos/move');
		if (state.moving) {
			showMoveProgress(state);
			move.timer = setTimeout(watchMove, 1000);
			return;
		}
		endMoveProgress();
		const rest = state.total - state.done;
		$('moveNote').textContent = [label('WebMoveDone', formatNumber(state.moved)), ...(rest > 0 ? [label('WebMoveRest', formatNumber(rest))] : [])].join('\n');
		$('moveBody').replaceChildren(...[['WebMoveExists', state.exists], ['WebMoveFailed', state.failed]].filter(([, names]) => names.length).map(([key, names]) => buildMoveRest(key, names)));
		if (video.loaded) loadVideos('refresh');
	} catch (error) { endMoveProgress(); $('moveNote').textContent = error.message; }
}

async function openMove() {
	if (!video.loaded && !move.isMoving) { showMessage(label('WebVideoScanning')); return; }
	$('moveNote').textContent = label('WebMoveChecking');
	$('moveBody').replaceChildren();
	setBusy(true, 'moveNote', 'moveBody');
	$('moveError').textContent = '';
	$('moveStart').hidden = $('moveFold').hidden = true;
	$('dlgMove').showModal();
	try {
		const { state, plan } = await api('GET', '/api/videos/move?plan=1');
		if (state.moving) watchMove(); else showMovePlan(plan);
	} catch (error) { $('moveNote').textContent = error.message; }
	setBusy(false, 'moveNote', 'moveBody');
}

// 画面を開いたあとで、番組の一覧が変わっていた。選んだ内容を残して、候補を取り直す
async function refreshMovePlan() {
	const before = move.groups;
	const { plan } = await api('GET', '/api/videos/move?plan=1');
	showMovePlan(plan);
	for (const group of move.groups) { const old = before.find(({ source }) => source === group.source); if (old) group.restore(old); }
	countMove();
}

async function startMove() {
	$('moveStart').disabled = true;
	$('moveError').textContent = '';
	try {
		await api('POST', '/api/videos/move', { items: moveChosen().map(({ id, folder }) => ({ id, folder })) });
		$('moveBody').replaceChildren();
		$('moveStart').hidden = $('moveFold').hidden = true;
		watchMove();
	} catch (error) {
		$('moveStart').disabled = false;
		// 一覧が長いと上の文は見えないことがあるので、ボタンのすぐ上に表示する
		$('moveError').textContent = error.message;
		if (error.status === 400) await refreshMovePlan().catch((reason) => { $('moveError').textContent = reason.message; });
	}
}

// ---------------------------------------------------------------- ほかの端末で開く
const remote = { state: null, timer: 0, choices: new Map() };
// 端末ごとに許可できること
const DEVICE_RIGHTS = { video: 'WebRemoteRightVideo', ai: 'WebRemoteRightAi', all: 'WebRemoteRightAll' };

// コピーできる文字の欄。改行を含むものは、全部見えるように、複数行の欄にする
function copyRow(text, name, copyLabel) {
	const lines = text.split('\n').length;
	const input = lines > 1 ? el('textarea', { value: text, readOnly: true, rows: lines }) : el('input', { type: 'text', value: text, readOnly: true });
	input.setAttribute('aria-label', name);
	input.addEventListener('focus', () => input.select());
	const copy = setLabel(el('button', { type: 'button', className: 'btn' }), copyLabel);
	copy.addEventListener('click', async () => { try { await navigator.clipboard.writeText(text); setLabel(copy, 'WebLogCopied'); } catch (error) { input.focus(); } });
	return el('div', { className: 'remote-url' }, [input, copy]);
}

const remoteUrlRow = (url) => copyRow(url, 'URL', 'WebRemoteCopy');

// 「操作と設定」を許可する前に、できるようになることを確かめてもらう
function confirmRemoteAll(name) {
	return new Promise((resolve) => {
		const dialog = $('dlgRemoteAll');
		$('remoteAllTitle').textContent = label('WebRemoteAllTitle', name);
		dialog.returnValue = '';
		dialog.addEventListener('close', () => resolve(dialog.returnValue === 'ok'), { once: true });
		dialog.showModal();
	});
}

function remoteDeviceRow(device, isAllowed) {
	// 待っている端末は、つなぎ方に合う1つだけを選んでおく。選びかけの内容は、一覧を作り直しても残す
	const saved = isAllowed ? device : remote.choices.get(device.id) || { video: !device.ai, ai: device.ai, all: false };
	const rights = { video: saved.video, ai: saved.ai, all: saved.all };
	const checks = {};
	const allow = setLabel(el('button', { type: 'button', className: 'btn btn-primary', hidden: isAllowed }), 'WebRemoteAllow');
	const revoke = setLabel(el('button', { type: 'button', className: 'btn', hidden: !isAllowed }), 'WebRemoteRevoke');
	const update = () => {
		const count = Object.values(rights).filter(Boolean).length;
		for (const [key, check] of Object.entries(checks)) {
			check.checked = rights[key];
			// 「操作と設定」は、番組を見ることも含む。許可した端末で最後の1つを外すときは、「取り消す」を使ってもらう
			check.disabled = (key === 'video' && rights.all) || (isAllowed && rights[key] && count === 1);
		}
		allow.disabled = !count;
	};
	const send = async (body) => {
		for (const item of [allow, revoke, ...Object.values(checks)]) item.disabled = true;
		$('remoteNote').textContent = '';
		try {
			const data = await api('POST', '/api/remote/device', { id: device.id, ...body });
			remote.choices.delete(device.id);
			remote.key = '';
			showRemoteDevices(data);
		} catch (error) {
			$('remoteNote').textContent = error.message;
			allow.disabled = revoke.disabled = false;
			if (isAllowed) for (const key of Object.keys(rights)) rights[key] = device[key];
			update();
		}
	};
	const change = async (key, isOn) => {
		if (key === 'all' && isOn && !(await confirmRemoteAll(device.name))) { update(); return; }
		rights[key] = isOn;
		if (rights.all) rights.video = true;
		update();
		if (isAllowed) send(rights); else remote.choices.set(device.id, rights);
	};
	const labels = Object.entries(DEVICE_RIGHTS).map(([key, name]) => {
		checks[key] = el('input', { type: 'checkbox' });
		checks[key].addEventListener('change', () => change(key, checks[key].checked));
		return el('label', {}, [checks[key], el('span', { textContent: label(name) })]);
	});
	allow.addEventListener('click', () => send(rights));
	revoke.addEventListener('click', () => send({}));
	update();
	const detail = [device.os, device.added && label('WebRemoteAdded', device.added)].filter(Boolean).join(' · ');
	const group = el('div', { className: 'remote-rights' }, labels);
	group.setAttribute('role', 'group');
	group.setAttribute('aria-label', device.name);
	return el('li', {}, [el('strong', { textContent: device.name }), el('small', { textContent: detail }), allow, revoke, group]);
}

function showRemoteDevices({ pending, devices }) {
	const key = JSON.stringify([pending, devices]);
	if (remote.key === key) return;
	remote.key = key;
	const allowed = devices.map((device) => device.id);
	const group = (title, list, isAllowed) => (list.length ? [el('h4', { textContent: label(title) }), el('ul', { className: 'remote-devices' }, list.map((device) => remoteDeviceRow(device, isAllowed)))] : []);
	$('remoteDevices').replaceChildren(
		...group('WebRemotePending', pending.filter((device) => !allowed.includes(device.id)), false),
		...group('WebRemoteDevices', devices, true),
		...(devices.length ? [el('p', { className: 'remote-hint', textContent: label('WebRemoteRightHint') })] : []));
}

// コンテナの中のTailscaleが、ログインなどを待っているかどうか
const isRemoteWaiting = (data) => ['starting', 'login', 'consent', 'approval', 'failed'].includes(data.status);

function showRemote(data) {
	remote.state = data;
	remote.key = '';
	const isOn = data.status === 'on';
	$('remoteTitle').textContent = label('WebRemoteOpen');
	$('remoteText').textContent = label({
		on: 'WebRemoteText', off: state.isContainer ? 'WebTailnetOff' : 'WebRemoteOff', stopped: 'WebRemoteStopped', missing: 'WebRemoteMissing',
		renamed: 'WebRemoteRenamed', starting: 'WebTailnetStarting', login: 'WebTailnetLogin', consent: 'WebTailnetConsent', approval: 'WebTailnetApproval', failed: 'WebTailnetFailed',
	}[data.status], data.oldUrl);
	const isMissing = data.status === 'missing';
	$('remoteLink').hidden = !isMissing && !data.link;
	$('remoteLink').href = isMissing ? 'https://tailscale.com/download' : data.link || '';
	$('remoteLink').textContent = label(isMissing ? 'WebRemoteDownload' : data.status === 'login' ? 'WebTailnetLoginOpen' : 'WebRemoteConsentOpen');
	$('remoteNote').textContent = '';
	const rows = isOn ? [remoteUrlRow(data.url)] : [];
	if (data.urls.length) rows.push(el('p', { textContent: label('WebRemoteTokenText') }), ...data.urls.map(remoteUrlRow));
	$('remoteUrls').replaceChildren(...rows);
	if (isOn) showRemoteDevices(data); else $('remoteDevices').replaceChildren();
	const canTurnOn = ['off', 'renamed'].includes(data.status);
	$('remoteOn').hidden = !canTurnOn;
	// コンテナでは、ログインなどを待っている間も、やめられる
	$('remoteOff').hidden = (!isOn && !isRemoteWaiting(data)) || !data.canChange;
	// 目立たせるボタンは、1つだけにする
	$('remoteClose').classList.toggle('btn-primary', !canTurnOn);
}

// Tailscaleの設定を変える。設定が終わるまで、ボタンを押せないようにする
async function changeRemote(enable) {
	for (const id of ['remoteOn', 'remoteOff']) $(id).disabled = true;
	$('remoteNote').textContent = label('WebRemoteWorking');
	setBusy(true, 'remoteNote');
	try { showRemote(await api('POST', '/api/remote', { enable })); }
	catch (error) {
		$('remoteNote').textContent = error.message;
		const link = error.data && error.data.link;
		if (link) {
			$('remoteLink').href = link;
			$('remoteLink').textContent = label('WebRemoteConsentOpen');
			$('remoteLink').hidden = false;
		}
	}
	setBusy(false, 'remoteNote');
	for (const id of ['remoteOn', 'remoteOff']) $(id).disabled = false;
}

async function openRemote() {
	try {
		showRemote(await api('GET', '/api/remote'));
		$('dlgRemote').showModal();
		// 開いている間は、許可を待つ端末を調べ直す
		clearInterval(remote.timer);
		remote.timer = setInterval(async () => {
			if (!$('dlgRemote').open) { clearInterval(remote.timer); return; }
			try {
				if (isRemoteWaiting(remote.state)) {
					const data = await api('GET', '/api/remote');
					// 同じ内容なら、リンクを作り直さない
					if (isRemoteWaiting(remote.state) && (data.status !== remote.state.status || data.link !== remote.state.link)) showRemote(data);
				} else if (remote.state.status === 'on') showRemoteDevices(await api('GET', '/api/remote?devices=1'));
			} catch (error) { /* 次の回に調べ直す */ }
		}, 3000);
	} catch (error) { showMessage(error.message); }
}

// ---------------------------------------------------------------- つないでいる端末とAI
const connection = { timer: 0, key: '' };

// 上の帯のボタン。許可を待っている端末があるときは、色を付けて目立たせる。つないだ端末も、操作の記録もなければ、出さない
function showConnectionCount({ active, known, pending, logged }) {
	const key = JSON.stringify([active, known, pending, logged]);
	if (connection.key === key) return;
	connection.key = key;
	const button = $('btnConnection');
	button.hidden = !known && !pending && !logged;
	button.classList.toggle('btn-primary', pending > 0);
	button.classList.toggle('is-active', active > 0 && !pending);
	button.replaceChildren(buildIcon('devices'), ` ${pending ? label('WebConnPendingCount', pending) : label('WebConnCount', active)}`);
}

// 「3分前」「2時間前」など
function describeAgo(seconds) {
	if (seconds < 60) return label('WebConnAgoNow');
	return seconds < 3600 ? label('WebConnAgoMinutes', Math.floor(seconds / 60)) : label('WebConnAgoHours', Math.floor(seconds / 3600));
}

function describeConnection(item) {
	// 最近つないだものは、右に時刻を出すので、ここでは繰り返さない
	if (item.kind === 'ai') return item.tool ? label(item.active ? 'WebConnTool' : 'WebConnToolLast', item.tool, describeAgo(item.agoSec)) : label('WebConnToolNone');
	if (!item.title) return item.active ? label('WebConnScreen') : '';
	const title = item.position < 0 ? item.title : label('WebConnVideoAt', item.title, formatElapsed(item.position));
	return label(!item.active ? 'WebConnWatched' : item.paused ? 'WebConnPaused' : 'WebConnWatching', title);
}

function connectionRow(item) {
	const name = item.name || label(item.local ? 'WebConnThisPC' : 'WebConnToken');
	const detail = [item.kind === 'ai' ? item.app || 'AI' : item.os, item.self && label('WebConnSelf')].filter(Boolean).join(' · ');
	return el('li', { className: item.active ? 'is-active' : '' }, [
		buildIcon(item.kind === 'ai' ? 'ai' : item.title && item.active ? 'play' : 'devices', label(item.kind === 'ai' ? 'WebConnKindAi' : 'WebConnKindScreen')),
		el('strong', { textContent: name }),
		el('small', { textContent: detail }),
		el('span', { className: 'connection-time', textContent: item.active ? label('WebConnSince', new Date(Date.now() - item.forSec * 1000).toLocaleTimeString(document.documentElement.lang, { hour: 'numeric', minute: '2-digit' })) : describeAgo(item.agoSec) }),
		el('p', { textContent: describeConnection(item) }),
	]);
}

function showConnections({ connections, pending }) {
	const group = (title, rows) => (rows.length ? [el('h4', { textContent: label(title) }), el('ul', { className: 'connection-list' }, rows)] : []);
	const active = connections.filter((item) => item.active);
	$('connectionPending').hidden = !pending.length;
	$('connectionPendingText').textContent = pending.length ? label('WebConnPendingText', pending.map((item) => item.name).join(', ')) : '';
	$('connectionList').replaceChildren(
		...(active.length ? group('WebConnNow', active.map(connectionRow)) : [el('p', { textContent: label('WebConnNone') })]),
		...group('WebConnRecent', connections.filter((item) => !item.active).map(connectionRow)));
}

async function openConnections() {
	try {
		showConnections(await api('GET', '/api/connections'));
		showConnectionView('now');
		if (!$('dlgConnection').open) $('dlgConnection').showModal();
		clearInterval(connection.timer);
		connection.timer = setInterval(async () => {
			if (!$('dlgConnection').open) { clearInterval(connection.timer); return; }
			try { showConnections(await api('GET', '/api/connections')); } catch (error) { /* 次の回に調べ直す */ }
		}, 3000);
	} catch (error) { showMessage(error.message); }
}

// ---------------------------------------------------------------- ほかの端末とAIの操作の記録
const activity = { filter: 'all', next: '', day: '', turn: 0 };

function showConnectionView(view) {
	for (const button of $('connectionTabs').children) button.setAttribute('aria-pressed', String(button.dataset.view === view));
	$('connectionNow').hidden = view !== 'now';
	$('activity').hidden = view !== 'log';
	if (view === 'log') loadActivity();
}

function describeActivity(item) {
	const action = item.tool || label(`WebActivity_${item.action}`);
	return item.target ? label('WebActivityLine', action, item.target) : action;
}

function activityRow(item) {
	const time = (value) => new Date(value).toLocaleTimeString(document.documentElement.lang, { hour: 'numeric', minute: '2-digit' });
	const kind = item.kind === 'ai' ? item.app || 'AI' : item.os;
	const from = time(item.since);
	const to = time(item.at);
	return el('li', { className: item.change ? 'is-change' : '' }, [
		el('time', { textContent: from === to ? to : `${from}–${to}` }),
		buildIcon(item.kind === 'ai' ? 'ai' : item.action === 'watch' ? 'play' : 'devices', label(item.kind === 'ai' ? 'WebConnKindAi' : 'WebConnKindScreen')),
		el('div', {}, [
			el('p', {}, [
				describeActivity(item),
				item.count > 1 && el('small', { textContent: label('WebActivityTimes', item.count) }),
				item.result !== 'ok' && el('b', { className: `activity-${item.result}`, textContent: label(item.result === 'blocked' ? 'WebActivityBlocked' : 'WebActivityFailed') }),
			].filter(Boolean)),
			el('small', { textContent: [item.name || label(item.local ? 'WebConnThisPC' : 'WebConnToken'), kind].filter(Boolean).join(' · ') }),
		]),
	]);
}

// 日付ごとに見出しを付ける。続きを読んだときは、同じ日の一覧に足す
async function loadActivity(isMore = false) {
	const turn = ++activity.turn;
	try {
		const data = await api('GET', `/api/activity?filter=${activity.filter}${isMore ? `&before=${activity.next}` : ''}`);
		// 待っている間に、別の絞り込みを選んだら、あとの結果だけを出す
		if (turn !== activity.turn) return;
		const list = $('activityList');
		if (!isMore) { list.replaceChildren(); activity.day = ''; }
		for (const item of data.items) {
			const day = new Date(item.at).toLocaleDateString(document.documentElement.lang, { year: 'numeric', month: 'long', day: 'numeric', weekday: 'short' });
			if (day !== activity.day) { list.append(el('h4', { textContent: day }), el('ul', { className: 'activity-list' })); activity.day = day; }
			list.lastElementChild.append(activityRow(item));
		}
		if (!list.children.length) list.append(el('p', { textContent: label('WebActivityNone') }));
		activity.next = data.next;
		$('activityMore').hidden = !data.next;
		$('activityNote').textContent = label('WebActivityNote', data.days);
	} catch (error) { showMessage(error.message); }
}

// ---------------------------------------------------------------- AIとつなぐ
// Claudeのデスクトップアプリに渡す、開くだけで設定できるファイル
const mcpBundle = (query) => el('p', { className: 'mcp-bundle' }, [setLabel(el('a', { className: 'btn', href: `/api/mcp/bundle${query}`, download: 'TVerRec.mcpb' }), 'McpBundleGet')]);

// 押すとLM Studioが開き、設定を加えるボタン。設定ファイルに書くものと同じ内容を、リンクに入れて渡す
function lmStudioLink(text) {
	// 日本語を含むフォルダの場所が、受け取る側で文字化けしないように、英数字だけの書き方(\uXXXX)にする
	const json = JSON.stringify(JSON.parse(text).mcpServers.tverrec).replace(/[^ -~]/g, (char) => `\\u${char.charCodeAt(0).toString(16).padStart(4, '0')}`);
	const config = encodeURIComponent(btoa(json));
	return el('p', { className: 'mcp-bundle' }, [setLabel(el('a', { className: 'btn', href: `lmstudio://add_mcp?name=tverrec&config=${config}` }), 'McpLmStudioAdd')]);
}

// このPCのAIに設定する内容
function showMcpLocal(data, isBasic) {
	const set = isBasic ? data.basic : data;
	const config = () => copyRow(set.config, label('McpLocalTitle'), 'McpCopy');
	const text = (key) => el('p', { textContent: label(key) });
	$('mcpLocalSetup').replaceChildren(...{
		Claude: () => [text('McpBundleLocal'), mcpBundle(`?for=local${isBasic ? '&tools=basic' : ''}`)],
		LmStudio: () => [text('McpHintLmStudio'), lmStudioLink(set.config), config()],
		Other: () => [text('McpLocalText'), config(), text(data.container ? 'McpContainerCommand' : 'McpCommandText'), copyRow(set.command, label('McpLocalTitle'), 'McpCopy')],
	}[$('mcpLocalPick').value]());
}

// 選んだAIに設定する内容
function showMcpSetup(data, isBasic) {
	const item = (isBasic ? data.basic : data).remotes.find((remote) => remote.id === $('mcpPick').value);
	$('mcpHint').textContent = label(`McpHint${item.id}`);
	// Claudeのデスクトップアプリには、コピーする内容の代わりに、ファイルを渡す
	$('mcpSetup').replaceChildren(...(item.id === 'Claude' ? [mcpBundle(isBasic ? '?tools=basic' : '')]
		: [...(item.id === 'LmStudio' ? [lmStudioLink(item.text)] : []), copyRow(item.text, label(`McpAi${item.id}`), 'McpCopy')]));
}

// Wikiのページを開くリンク
function wikiLink(title) {
	return el('a', { href: `https://github.com/dongaba/TVerRec/wiki/${encodeURIComponent(title)}`, target: '_blank', rel: 'noopener noreferrer', textContent: label('WebSettingWiki', title) });
}

// つなぐAIと、そのAIにできる操作を選ぶところ
function setMcpPick(pick, tools, ids, data, show) {
	const chosen = pick.value;
	const update = () => {
		const isBasic = tools.value === 'basic';
		$(`${tools.id}Text`).replaceChildren(label(isBasic ? 'McpToolsBasicText' : 'McpToolsAllText'), ' ', wikiLink('AIに任せる操作の範囲'));
		show(data, isBasic);
	};
	pick.replaceChildren(...ids.map((id) => el('option', { value: id, textContent: label(`McpAi${id}`) })));
	tools.replaceChildren(el('option', { value: 'all', textContent: label('McpToolsAll', data.toolCount.all) }), el('option', { value: 'basic', textContent: label('McpToolsBasic', data.toolCount.basic) }));
	// 自分のPCで動くAIは、一度に読める量が少ないことが多いので、はじめは「基本だけ」にする
	const reset = () => { tools.value = pick.value === 'LmStudio' ? 'basic' : 'all'; update(); };
	if (chosen) pick.value = chosen;
	pick.onchange = reset;
	tools.onchange = update;
	reset();
}

async function openMcp() {
	try {
		const data = await api('GET', '/api/mcp');
		$('mcpLocal').hidden = !data.config;
		$('mcpContainerNote').hidden = !data.container;
		if (data.config) setMcpPick($('mcpLocalPick'), $('mcpLocalTools'), ['Claude', 'LmStudio', 'Other'], data, showMcpLocal);
		$('mcpRemoteText').textContent = label(data.url ? 'McpRemoteText' : 'McpRemoteOff');
		$('mcpRemoteSetup').hidden = !data.url;
		if (data.url) setMcpPick($('mcpPick'), $('mcpTools'), data.remotes.map(({ id }) => id), data, showMcpSetup);
		$('dlgMcp').showModal();
	} catch (error) { showMessage(error.message); }
}

// ---------------------------------------------------------------- AIからの提案
// 番組を消すことと、対象外リストに加えることは、AIは提案するだけで、ここで確かめて選んだときに行う
let proposalNow = null;

function showProposalCount(count) {
	const button = $('btnProposal');
	if (Number(button.dataset.count || 0) === count) return;
	button.dataset.count = count;
	button.hidden = count === 0;
	button.replaceChildren(buildIcon('ai'), ` ${label('WebProposalOpen')} (${count})`);
}

const proposalChosen = () => [...$('proposalBody').querySelectorAll('input:checked')].map((input) => input.value);

function sumProposal() {
	const ids = new Set(proposalChosen());
	if (proposalNow.type === 'setting') { $('proposalSum').textContent = ''; $('proposalYes').disabled = ids.size === 0; return; }
	const size = proposalNow.items.filter((item) => ids.has(item.id)).reduce((total, item) => total + item.size, 0);
	$('proposalSum').textContent = label('WebProposalSelected', ids.size, (size / 1024 ** 3).toFixed(1));
	$('proposalYes').disabled = ids.size === 0;
}

// 運営からのお知らせと、新しい版のお知らせ。文字とリンクだけを出す(リンクは、TVerRecがhttpsのものだけを通している)
let noticeShown = '';
function showNotices(notices) {
	// 同じ内容を書き直すと、読み上げソフトが何度も読むので、変わったときだけ書く
	const key = JSON.stringify(notices);
	if (key === noticeShown) return;
	noticeShown = key;
	$('notices').hidden = notices.length === 0;
	$('notices').replaceChildren(...notices.map((notice) => el('article', { className: `news news-${notice.level}`, role: ['info', 'update'].includes(notice.level) ? 'status' : 'alert' }, [
		el('div', { className: 'news-text' }, [
			el('strong', { className: 'news-title' }, [el('span', { className: 'news-level', textContent: label(`NoticeLevel_${notice.level}`) }), notice.title]),
			...(notice.body ? [el('p', { className: 'news-body', textContent: notice.body })] : []),
			...(/^https:\/\//.test(notice.url) ? [el('a', { className: 'news-link', href: notice.url, target: '_blank', rel: 'noopener noreferrer', textContent: label('WebNoticeDetail') })] : []),
			...(notice.actions && notice.actions.length ? [el('div', { className: 'news-actions' }, notice.actions.map((action) => el('button', { type: 'button', className: 'btn btn-small', textContent: action.label, onclick: () => runYtdlAction(action.name) })))] : []),
		]),
		el('button', { type: 'button', className: 'btn btn-small', textContent: label('WebNoticeClose'), onclick: () => closeNotice(notice.id) }),
	])));
}

// ダウンロードの失敗が続いたときの案内のボタン(yt-dlpの更新、開発版への切り替え)
async function runYtdlAction(name) {
	try { showMessage((await api('POST', '/api/ytdl', { name })).message); } catch (error) { showMessage(error.message); }
	try { await refresh(); } catch (error) { /* 定期確認に任せる */ }
}

async function closeNotice(id) {
	try {
		await api('POST', '/api/notice', { id });
		// 次の状態の取得を待たずに、画面から消す
		showNotices(JSON.parse(noticeShown).filter((notice) => notice.id !== id));
	} catch (error) { showMessage(error.message); }
}

// 提案の種類ごとの文言
const PROPOSAL_LABELS = {
	cleanup: { text: 'WebProposalCleanupText', yes: 'WebProposalCleanupYes' },
	ignore: { text: 'WebProposalIgnoreText', yes: 'WebProposalIgnoreYes' },
	setting: { text: 'WebProposalSettingText', yes: 'WebProposalSettingYes' }
};

// 設定の値。空なら、デフォルト値
const settingText = (value, item) => value || (item.defaultText ? label('WebProposalSettingDefault', item.defaultText) : label('SettingDefault'));

function buildProposalSetting(item) {
	return el('label', { className: 'proposal-item proposal-setting' }, [
		el('input', { type: 'checkbox', value: item.name, checked: true, onchange: sumProposal }),
		el('span', { className: 'proposal-name', textContent: item.label }),
		el('span', { className: 'proposal-change', textContent: label('WebProposalSettingChange', settingText(item.from, item), settingText(item.to, item)) }),
		el('span', { className: 'proposal-note', textContent: item.desc })
	]);
}

async function openProposal() {
	try {
		const { items, trashDays } = await api('GET', '/api/proposals');
		showProposalCount(items.length);
		if (items.length === 0) { $('dlgProposal').close(); showMessage(label('WebProposalNone')); return; }
		[proposalNow] = items;
		const isCleanup = proposalNow.type === 'cleanup';
		// 削除するファイルを残す設定のときは、消した番組を戻せる
		$('proposalText').textContent = (isCleanup && trashDays > 0) ? label('WebProposalCleanupTextTrash', trashDays) : label(PROPOSAL_LABELS[proposalNow.type].text);
		$('proposalReason').textContent = proposalNow.reason ? label('WebProposalReason', proposalNow.reason) : '';
		$('proposalYes').className = `btn ${isCleanup ? 'btn-danger' : 'btn-primary'}`;
		$('proposalYes').disabled = false;
		setLabel($('proposalYes'), PROPOSAL_LABELS[proposalNow.type].yes);
		if (isCleanup) {
			const watched = { yes: 'WebProposalSeen', partly: 'WebProposalSeenPartly', no: 'WebProposalNotSeen' };
			$('proposalBody').replaceChildren(...proposalNow.items.map((item) => el('label', { className: 'proposal-item' }, [
				el('input', { type: 'checkbox', value: item.id, checked: true, onchange: sumProposal }),
				el('span', { className: 'proposal-name', textContent: item.title }),
				el('span', { className: 'proposal-note', textContent: `${label(watched[item.watched])}　${item.saved}　${formatBytes(item.size)}` }),
			])));
			sumProposal();
		} else if (proposalNow.type === 'setting') {
			$('proposalBody').replaceChildren(...proposalNow.items.map(buildProposalSetting));
			sumProposal();
		} else {
			$('proposalBody').replaceChildren(
				el('code', { className: 'proposal-line', textContent: proposalNow.text }),
				el('p', { textContent: label('WebProposalIgnoreMatched', proposalNow.matched) }),
				el('ul', {}, proposalNow.programs.map((program) => el('li', { textContent: label('WebProposalSeriesCount', program.series, program.count, program.watched) }))),
			);
			$('proposalSum').textContent = '';
		}
		if (!$('dlgProposal').open) $('dlgProposal').showModal();
	} catch (error) { showMessage(error.message); }
}

async function answerProposal(accept) {
	const buttons = [$('proposalYes'), $('proposalNo')];
	for (const button of buttons) button.disabled = true;
	try {
		const result = await api('POST', '/api/proposals', { id: proposalNow.id, accept, items: accept && proposalNow.type !== 'ignore' ? proposalChosen() : [] });
		$('dlgProposal').close();
		const count = Number($('btnProposal').dataset.count) - 1;
		showProposalCount(Math.max(0, count));
		if (result.message) showMessage(result.message);
		else if (count > 0) openProposal();
	} catch (error) { $('dlgProposal').close(); showMessage(error.message); } finally { for (const button of buttons) button.disabled = false; }
}

// ---------------------------------------------------------------- Dockerでの違い
function openContainer() {
	const items = [
		['WebRemoteOpen', 'WebContainerRemote'], ['btnExit', 'WebContainerExit'], ['WebPowerOff', 'WebContainerPowerOff'], ['WebContainerToastTitle', 'WebContainerToast'],
		['WebContainerUpdateTitle', 'WebContainerUpdate'], ['WebContainerFolderTitle', 'WebContainerFolder'], ['WebContainerLogTitle', 'WebContainerLog']
	];
	$('containerItems').replaceChildren(...items.flatMap(([title, text]) => [el('dt', { textContent: label(title) }), el('dd', { textContent: label(text) })]));
	$('containerItems').querySelector('dd').append(' ', wikiLink('Dockerの画面を別のPCで開く'));
	$('dlgContainer').showModal();
}

// ---------------------------------------------------------------- 起動
async function loadInit() {
	const init = await api('GET', '/api/init');
	state.labels = init.labels;
	state.logLimit = init.logLimit;
	document.documentElement.lang = init.lang.split('-')[0];
	$('lblVersion').textContent = `Version ${init.version}`;
	$('hostName').textContent = init.hostName;
	$('btnExit').hidden = !init.canExit;
	state.canPowerOff = init.canPowerOff;
	state.launcherOs = init.canLauncher ? init.os : '';
	$('videoRemote').hidden = !init.canRemote;
	$('btnMcp').hidden = !init.canMcp;
	state.isContainer = init.container;
	$('btnContainer').hidden = $('wizContainer').hidden = $('saveDirContainer').hidden = !init.container;
	// 合言葉で開いた端末からは、端末の許可を変えられない
	$('connectionRemote').hidden = $('connectionAllow').hidden = !init.canRemote;
	// 「番組を見る」だけを許可した端末では、ほかの画面へのボタンを出さない
	document.querySelector('.top-nav').hidden = init.videoOnly;
	$('videoRebuild').hidden = $('videoChapterClear').hidden = $('videoHighlightClear').hidden = $('videoWatchListClear').hidden = $('videoVod').hidden = $('videoMove').hidden = init.videoOnly;
	applyLabels();
	return init;
}

// ---------------------------------------------------------------- 画面ごとの、ボタンや入力欄の動き
// 処理・フォルダ・配色のボタン
function bindMain() {
	for (const button of document.querySelectorAll('[data-job]')) button.addEventListener('click', () => runJob(button.dataset.job));
	for (const button of document.querySelectorAll('[data-open]')) button.addEventListener('click', () => openFolder(button.dataset.open));
	$('fileText').addEventListener('input', paintComments);
	$('fileText').addEventListener('scroll', scrollComments);
	for (const button of document.querySelectorAll('[data-file]')) button.addEventListener('click', () => openFile(button.dataset.file));
	for (const button of document.querySelectorAll('[data-theme-choice]')) button.addEventListener('click', () => chooseTheme(button.dataset.themeChoice));
	$('btnKillAll').addEventListener('click', stopJob);
	$('powerOffCheck').addEventListener('change', () => setPowerOff($('powerOffCheck').checked));
	$('powerOffCancel').addEventListener('click', () => setPowerOff(false));
	$('btnMcp').addEventListener('click', openMcp);
	$('btnContainer').addEventListener('click', openContainer);
	$('btnConnection').addEventListener('click', openConnections);
	for (const button of $('connectionTabs').children) button.addEventListener('click', () => showConnectionView(button.dataset.view));
	for (const button of $('activityFilter').children) {
		button.addEventListener('click', () => {
			activity.filter = button.dataset.filter;
			for (const other of $('activityFilter').children) other.setAttribute('aria-pressed', String(other === button));
			loadActivity();
		});
	}
	$('activityMore').addEventListener('click', () => loadActivity(true));
	for (const id of ['connectionRemote', 'connectionAllow']) $(id).addEventListener('click', () => { $('dlgConnection').close(); openRemote(); });
	$('btnProposal').addEventListener('click', openProposal);
	$('proposalYes').addEventListener('click', () => answerProposal(true));
	$('proposalNo').addEventListener('click', () => answerProposal(false));
	$('mcpRemote').addEventListener('click', () => { $('dlgMcp').close(); openRemote(); });
}

// 表形式(リスト・履歴)の画面
function bindTable() {
	for (const button of document.querySelectorAll('[data-table]')) button.addEventListener('click', () => openTable(button.dataset.table));
	for (const button of document.querySelectorAll('[data-bulk]')) button.addEventListener('click', () => bulkTable(button.dataset.bulk));
	$('tableFilter').addEventListener('input', applyTableView);
	// 検索欄でEnterを押しても、画面を閉じない
	$('tableFilter').addEventListener('keydown', (event) => { if (event.key === 'Enter') event.preventDefault(); });
	$('tableWrap').addEventListener('scroll', () => { const wrap = $('tableWrap'); if (table.shown < table.view.length && wrap.scrollTop + wrap.clientHeight > wrap.scrollHeight - 800) appendTableRows(); });
	$('tableGrid').tBodies[0].addEventListener('dblclick', (event) => {
		const td = event.target.closest('td');
		const row = td && tableRowOf.get(td.parentNode);
		if (row && !td.classList.contains('col-tools') && !td.classList.contains('is-editing')) startTableEdit(row, table.order[td.cellIndex - 1]);
	});
	$('tableSave').addEventListener('click', saveTable);
	$('tableCancel').addEventListener('click', closeTable);
	$('dlgTable').addEventListener('cancel', (event) => { event.preventDefault(); closeTable(); });
	// 閉じたら、読み込んだ内容を手放す(履歴は大きいことがある)
	$('dlgTable').addEventListener('close', () => { Object.assign(table, { records: [], rows: [], view: [], editing: null }); $('tableGrid').tBodies[0].replaceChildren(); });
}

// キーワードの画面
function bindKeyword() {
	$('btnKeywordOpen').addEventListener('click', () => openKeyword());
	$('kwEpisode').addEventListener('click', downloadEpisode);
	$('kwBookmark').href = buildAddBookmarklet();
	// この画面の中で押しても動かないので、登録のしかたを案内する
	$('kwBookmark').addEventListener('click', (event) => { event.preventDefault(); showMessage(label('WebConnectDrag')); });
	$('kwBookmarkCopy').addEventListener('click', async () => {
		try { await navigator.clipboard.writeText($('kwBookmark').href); $('kwBookmarkCopy').textContent = label('WebDiagnosisCopied'); } catch (error) { showMessage(error.message); }
	});
	$('kwAddForm').addEventListener('submit', (event) => { event.preventDefault(); if (!$('kwAdd').disabled) addKeyword(); });
	$('kwUrl').addEventListener('input', updateKeywordButton);
	$('kwSaveDirAdd').addEventListener('click', addSaveDir);
	$('kwConnectOpen').addEventListener('click', () => openSetting(null, $('viewWizard').hidden ? 'viewKeyword' : 'viewWizard'));
	window.addEventListener('focus', updateConnected);
	$('kwEdit').addEventListener('click', () => { showView('viewMain'); openFile('btnKeywordOpen'); });
	$('kwCancel').addEventListener('click', () => showView('viewMain'));
	$('kwSave').addEventListener('click', saveKeyword);
}

// 「番組を見る」の画面
function bindVideo() {
	$('btnMain').addEventListener('click', () => showView('viewMain'));
	$('btnVideo').addEventListener('click', () => { if ($('viewVideo').hidden) openVideo(); });
	$('videoChapterClear').addEventListener('click', () => clearScenes('chapters', showChapters));
	$('videoHighlightClear').addEventListener('click', () => { if (video.isDigest) stopDigest(); clearScenes('highlights', showHighlights); });
	$('videoHighlightPlay').addEventListener('click', () => { if (video.isDigest) stopDigest(); else startDigest(); });
	$('videoCaptionLang').addEventListener('change', () => { video.caption = $('videoCaptionLang').value; showCaption(); });
	$('videoWatchListClear').addEventListener('click', clearWatchList);
	$('videoRefresh').addEventListener('click', () => loadVideos('refresh'));
	$('videoRebuild').addEventListener('click', () => { $('rebuildText').textContent = label('WebVideoRebuildText'); $('dlgRebuild').showModal(); });
	$('rebuildOk').addEventListener('click', () => { $('dlgRebuild').close(); loadVideos('rebuild'); });
	$('videoFilterOpen').addEventListener('click', toggleVideoFilters);
	$('videoWatched').addEventListener('click', toggleWatched);
	$('videoRemote').addEventListener('click', openRemote);
	$('videoMove').addEventListener('click', openMove);
	$('btnMoving').addEventListener('click', openMove);
	$('moveStart').addEventListener('click', startMove);
	$('moveStop').addEventListener('click', async () => {
		$('moveStop').disabled = true;
		try { await api('POST', '/api/videos/move/stop', {}); } catch (error) { $('moveStop').disabled = false; $('moveError').textContent = error.message; }
	});
	$('moveExpand').addEventListener('click', () => foldMoveGroups(true));
	$('moveCollapse').addEventListener('click', () => foldMoveGroups(false));
	$('videoVod').addEventListener('click', openVod);
	$('vodChoose').addEventListener('click', () => $('vodFile').click());
	$('vodFile').addEventListener('change', readVodFile);
	$('vodSave').addEventListener('click', () => saveVod('watched'));
	$('vodUndo').addEventListener('click', () => saveVod('none'));
	$('remoteOn').addEventListener('click', () => changeRemote(true));
	$('remoteOff').addEventListener('click', () => changeRemote(false));
	$('videoFilter').addEventListener('input', () => {
		showVideos();
		clearTimeout(video.searchTimer);
		video.searchTimer = setTimeout(searchVideoText, 300);
	});
	$('videoCollapse').addEventListener('click', () => { for (const details of $('videoList').querySelectorAll('details[open]')) details.open = false; });
	for (const button of $('videoSort').children) button.addEventListener('click', () => { video.sort = button.dataset.sort; showVideos(); });
	watchVideo($('videoScreen'));
}

// ダウンロード統計の画面
function bindStats() {
	$('btnStats').addEventListener('click', () => { showView('viewStats'); loadStats(stats.period); });
	for (const button of $('statsPeriod').children) button.addEventListener('click', () => loadStats(button.dataset.period));
}

// 初期設定の画面
function bindWizard() {
	$('btnWizard').addEventListener('click', async () => {
		try { await openWizard(!(await api('GET', '/api/init')).needSetting); } catch (error) { showMessage(error.message); }
	});
	for (const button of $('wizardSteps').children) button.addEventListener('click', () => showWizardStep(Number(button.dataset.step)));
	for (const id of ['wizBaseDir', 'wizWorkDir']) $(id).addEventListener('input', resetFolderNotice);
	$('wizBaseChoose').addEventListener('click', () => chooseFolder($('wizBaseDir'), label('WebWizardDownloadDir')));
	$('wizWorkChoose').addEventListener('click', () => chooseFolder($('wizWorkDir'), label('WebWizardWorkDir')));
	$('wizLater').addEventListener('click', () => showView('viewMain'));
	$('wizBack').addEventListener('click', () => showWizardStep(wizard.step - 1));
	$('wizNext').addEventListener('click', nextWizardStep);
	$('diagRetry').addEventListener('click', startDiagnosis);
	$('diagCopy').addEventListener('click', copyReport);
	$('diagSave').addEventListener('click', saveReport);
	$('btnSupport').addEventListener('click', openSupport);
	$('trialForm').addEventListener('submit', (event) => { event.preventDefault(); startTrial(); });
	$('trialStop').addEventListener('click', stopJob);
}

// 実行ログ
function bindLog() {
	$('logPause').addEventListener('click', () => setLogPause('button'));
	$('logFollow').addEventListener('click', () => setLogPause(''));
	$('logCopy').addEventListener('click', copyLog);
	$('tbOutText').addEventListener('scroll', onLogScroll);
	// 画面の大きさが変わったり、ほかの画面から戻ったりしたときも、最新行を見せ続ける
	new ResizeObserver(() => { if (!logView.pause) setLogPause(''); }).observe($('tbOutText'));
	$('btnClearLog').addEventListener('click', async () => { try { await api('POST', '/api/log/clear', {}); await refresh(); } catch (error) { showMessage(error.message); } });
}

// 設定画面、ファイル・フォルダを選ぶ画面、終了
function bindSetting() {
	$('btnSetting').addEventListener('click', () => openSetting());
	$('btnCancel').addEventListener('click', closeSetting);
	$('btnSave').addEventListener('click', saveSetting);
	$('helpExpand').addEventListener('click', () => setAllHelpOpen(true));
	$('helpCollapse').addEventListener('click', () => setAllHelpOpen(false));
	$('btnExit').addEventListener('click', async () => {
		try {
			await api('POST', '/api/exit', {});
			state.stopped = true;
			// 閉じられるのは、TVerRecが開いたままのタブだけ(ブラウザーの決まり)。閉じられないときは、案内が残る
			showOverlay(label('WebExited'));
			window.close();
		}
		catch (error) { showMessage(error.message); }
	});
	$('fileCancel').addEventListener('click', () => $('dlgFile').close());
	$('folderCancel').addEventListener('click', () => $('dlgFolder').close());
}

// 個別ダウンロードのURL入力欄
function bindInput() {
	$('inputPanel').addEventListener('submit', (event) => { event.preventDefault(); submitInput($('inputUrls').value); });
	$('inputFinish').addEventListener('click', () => submitInput(''));
	// URLの入力欄では、Enterは改行(複数のURLを入力できる)。Ctrl+Enter(macOSはCommand+Enter)でダウンロードを始める
	$('inputUrls').addEventListener('keydown', (event) => { if (event.key === 'Enter' && (event.ctrlKey || event.metaKey)) { event.preventDefault(); submitInput($('inputUrls').value); } });
}

async function start() {
	let init;
	try { init = await loadInit(); } catch (error) { showOverlay(CONNECT_FAILED); return; }
	bindMain();
	bindTable();
	bindKeyword();
	bindVideo();
	bindStats();
	bindWizard();
	bindLog();
	bindProcess();
	bindLayout();
	bindNav();
	bindSetting();
	bindInput();
	if (init.videoOnly) { openVideo(); return; }
	if (init.needSetting) startBasic();
	poll();
	const received = takeConnectValues();
	const addUrl = takeAddUrl();
	if (received) await openSetting(received);
	else if (init.needSetting) await openWizard(false);
	else if (addUrl) await openKeyword(addUrl);
}

// 画面の部品を使う処理は、HTMLを読み終えてから始める(このスクリプトは、headで読み込むため)
document.addEventListener('DOMContentLoaded', () => { applyTheme(); start(); });
