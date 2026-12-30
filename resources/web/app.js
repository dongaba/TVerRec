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

// メッセージのキーから文言を得る。文言の{0}は、valueに置き換える
function label(key, value) {
	const text = state.labels[key] || key;
	return value === undefined ? text : text.replace('{0}', () => value);
}

async function api(method, path, body) {
	// X-TVerRecヘッダーは、この画面からの要求であることを示す(TVerRecは、このヘッダーの無い変更の要求を断る)
	const options = { method, cache: 'no-store', headers: { 'X-TVerRec': '1' } };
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
// ラベルの先頭の絵文字を、文字の部分と分ける(絵文字で始まらないラベルは、全体を文字の部分にする)
function splitLabel(text) {
	const match = /^([^\p{L}\p{N}\s]+)\s+(.+)$/su.exec(text);
	return match ? { icon: match[1], name: match[2] } : { icon: '', name: text };
}

function applyLabels() {
	for (const node of document.querySelectorAll('[data-label]')) {
		const text = label(node.dataset.label);
		// 色で塗ったボタンでは、絵文字が見えにくいので、文字の部分だけを表示する
		node.textContent = node.dataset.icon === 'none' ? splitLabel(text).name : text;
	}
	// 処理のボタンは、絵文字をアイコンの枠に、名前をその右に表示する(説明は、上のdata-labelで表示している)
	for (const node of document.querySelectorAll('[data-job]')) {
		const { icon, name } = splitLabel(label(node.dataset.job));
		node.querySelector('.chip').textContent = icon;
		node.querySelector('.job-name').textContent = name;
	}
	for (const node of document.querySelectorAll('[data-aria-label]')) node.setAttribute('aria-label', label(node.dataset.ariaLabel));
	$('tbOutText').dataset.empty = label('WebLogEmpty');
}

// ---------------------------------------------------------------- 実行ログと状態
function appendLogs(logs, box) {
	const atBottom = box.scrollHeight - box.scrollTop - box.clientHeight < 40;
	const fragment = document.createDocumentFragment();
	for (const log of logs) {
		const text = log.t === 'Output' ? log.m : `${log.t}: ${log.m}`;
		fragment.append(el('div', { className: `t-${log.t}`, textContent: text }));
	}
	box.append(fragment);
	if (state.logLimit > 0) { while (box.childElementCount > state.logLimit) box.firstElementChild.remove(); }
	// 最後の行を見ているときだけ、新しい行に合わせてスクロールする(さかのぼって読んでいるときは動かさない)
	if (atBottom) box.scrollTop = box.scrollHeight;
}

function applyState(data) {
	if (data.gen !== state.gen) { $('tbOutText').replaceChildren(); state.gen = data.gen; state.seq = 0; }
	// 定期確認と、操作の直後の確認が重なっても、同じ行を2回表示しないよう、受け取り済みの行は除く
	const logs = data.logs.filter((log) => log.s > state.seq);
	if (logs.length) appendLogs(logs, $('tbOutText'));
	if (logs.length && wizard.trial) appendLogs(logs, $('trialLog'));
	state.seq = Math.max(state.seq, data.seq);
	state.running = data.running;
	const busy = Boolean(data.running);
	for (const button of document.querySelectorAll('[data-job]')) {
		button.disabled = busy;
		button.classList.toggle('is-running', button.dataset.job === data.running);
	}
	$('btnKillAll').disabled = !busy;
	updateNav();
	// 何も実行していないときは、次にすることを案内する
	$('lblStatus').textContent = data.status || label('WebStatusIdle');
	$('lblStatus').classList.toggle('is-idle', !data.status);
	$('statusRow').dataset.kind = data.statusKind;
	document.title = busy ? '▶ TVerRec' : 'TVerRec';
	// 個別ダウンロードのURL入力欄。入力待ちの間だけ、実行ログの上に表示する(実行ログと強制停止ボタンは、そのまま使える)
	const panel = $('inputPanel');
	const waiting = data.input && !state.sendingInput;
	if (waiting && panel.hidden) { $('inputUrls').value = ''; panel.hidden = false; $('inputUrls').focus(); }
	if (!waiting && !panel.hidden) panel.hidden = true;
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
		if (!data.opened) showMessage(`${label(data.error ? 'WebFolderOpenFailed' : 'WebFolderLocation')}\n${data.paths.join('\n')}`);
	} catch (error) { showMessage(error.message); }
}

async function openFile(name) {
	try {
		const data = await api('GET', `/api/file?name=${encodeURIComponent(name)}`);
		$('fileTitle').textContent = label(name);
		$('filePath').textContent = `${data.path} ${data.editable ? (data.exists ? '' : label('WebFileNew')) : label('WebFileReadOnly')}`;
		$('fileText').value = data.text;
		$('fileText').readOnly = !data.editable;
		$('fileSave').hidden = !data.editable;
		$('fileSave').onclick = async () => {
			try { await api('POST', '/api/file', { name, text: $('fileText').value, stamp: data.stamp }); $('dlgFile').close(); }
			catch (error) { showMessage(error.message); }
		};
		$('dlgFile').showModal();
	} catch (error) { showMessage(error.message); }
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
		if (data.parent) rows.push(el('li', {}, el('button', { type: 'button', textContent: label('WebFolderParent'), onclick: () => load(data.parent) })));
		for (const name of data.dirs) {
			const next = data.path.endsWith(data.sep) ? data.path + name : data.path + data.sep + name;
			rows.push(el('li', {}, el('button', { type: 'button', textContent: `📁 ${name}`, onclick: () => load(next) })));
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
	if (item.kind === 'combo') {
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
		if (confirm(text.notTVer)) location.href = 'https://tver.jp/mypage/fav';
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
		location.href = `${address}#${new URLSearchParams(values)}`;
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
			const help = el('div', { className: 'item-help', id: `help-${item.name}`, hidden: true }, el('p', { className: 'desc', textContent: item.desc }));
			// 値を入力している間は、入力欄の薄い文言が見えないので、説明の下にも既定値を表示する(入力欄に収まらない長い値も、ここで全部読める)
			if (item.defaultText !== null && item.defaultText !== undefined) help.append(el('p', { className: 'desc', textContent: defaultLabel(item) }));
			const head = el('button', { type: 'button', className: 'item-label', id: `label-${item.name}`, textContent: item.label });
			head.setAttribute('aria-expanded', 'false');
			head.setAttribute('aria-controls', help.id);
			head.addEventListener('click', () => { help.hidden = !help.hidden; head.setAttribute('aria-expanded', String(!help.hidden)); });
			input.setAttribute('aria-labelledby', head.id);
			input.setAttribute('aria-describedby', help.id);
			const value = el('div', { className: 'item-value' }, field);
			if (item.presets.length) {
				value.append(el('div', { className: 'presets' }, item.presets.map((preset) => el('button', { type: 'button', className: 'btn', textContent: preset.label, onclick: () => { input.value = preset.value; input.dispatchEvent(new Event('input')); } }))));
			}
			value.append(help);
			section.append(el('div', { className: 'item' }, [head, value]));
		}
		if (tab.name === 'tabSchedule') section.append(buildSchedule(setting));
		return section;
	});
	$('settingItems').replaceChildren(...sections);
	$('settingFile').textContent = label('WebSettingFile', setting.file);
	showView('viewSetting');
	showSettingTab(received || returnTo ? 'tabMypage' : '');
	if (received) fillConnectValues(received);
}

function closeSetting() {
	showView(state.settingReturn || 'viewMain');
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

function showView(id) {
	for (const view of ['viewMain', 'viewSetting', 'viewWizard', 'viewKeyword']) $(view).hidden = view !== id;
	updateNav();
}

// 上のメニュー。設定や初期設定の画面を開いている間は、その画面を閉じるまで、ほかの画面へ移れないようにする(入力中の内容を、誤って捨てないため)
function updateNav() {
	const onMain = !$('viewMain').hidden;
	for (const [button, view] of [['btnWizard', 'viewWizard'], ['btnSetting', 'viewSetting']]) {
		$(button).disabled = !onMain;
		if ($(view).hidden) $(button).removeAttribute('aria-current'); else $(button).setAttribute('aria-current', 'page');
	}
	// 処理の実行中は終了できない
	$('btnExit').disabled = !onMain || Boolean(state.running);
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
	const mark = { OK: '✅', Warning: '⚠️', Error: '❌️', Later: 'ℹ️', Skipped: '➖' }[item.status];
	const row = el('li', { className: `d-${item.status}` }, el('strong', { textContent: `${mark} ${item.name}${item.detail ? `: ${item.detail}` : ''}` }));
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
	try {
		await api('POST', '/api/diagnosis', {});
		let data;
		do {
			await new Promise((resolve) => { setTimeout(resolve, 500); });
			data = await api('GET', '/api/diagnosis');
		} while (data.running);
		$('diagSummary').textContent = data.error || data.summary;
		$('diagItems').replaceChildren(...data.items.map(buildDiagnosisItem));
		$('diagReport').value = data.report;
		$('diagReportBox').hidden = !data.report;
	} catch (error) { $('diagSummary').textContent = error.message; }
	$('diagRetry').disabled = false;
	wizard.diagnosing = false;
}

async function copyReport() {
	$('diagReport').select();
	try { await navigator.clipboard.writeText($('diagReport').value); $('diagCopy').textContent = label('WebDiagnosisCopied'); }
	catch (error) { /* コピーできない環境では、選択した状態にしておく */ }
	setTimeout(() => { $('diagCopy').textContent = label('WebDiagnosisCopy'); }, 2000);
}

function showTrialResult(text) { $('trialResult').textContent = text; $('trialResult').hidden = !text; }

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
	$('trialStop').hidden = !(wizard.trial && state.running);
	if (!wizard.trial || wizard.starting) return;
	if (state.running) { showTrialResult($('lblStatus').textContent); return; }
	wizard.trial = false;
	try {
		const result = await api('GET', '/api/trial');
		// 始める前の状態が遅れて届いたときは、次の定期確認で確かめ直す
		if (result.state === 'running') { wizard.trial = true; return; }
		const keys = { done: 'WebTrialDone', notfound: 'WebTrialNotFound', failed: 'WebTrialFailed', stopped: 'WebTrialStopped' };
		showTrialResult(label(keys[result.state], result.file));
		$('trialOpen').hidden = result.state !== 'done';
	} catch (error) { showTrialResult(error.message); }
}

function nextWizardStep() {
	if (wizard.step === 1) saveWizardFolder();
	else if (wizard.step < 4) showWizardStep(wizard.step + 1);
	else saveKeyword();
}

// ---------------------------------------------------------------- キーワードを選ぶ画面(初期設定の案内の最後と、メイン画面の両方から使う)
const picker = { data: null, items: [] };

// アドレスなら追加、それ以外は番組名として検索する(判定は、サーバーの側と同じ)
const isAddress = (text) => /^(?:https?:|(?:www\.)?tver\.jp\/)/i.test(text.trim());

function updateKeywordButton() { $('kwAdd').textContent = label(isAddress($('kwUrl').value) ? 'WebKeywordAdd' : 'WebKeywordSearch'); }

function showKeywordError(text) { $('kwError').textContent = text; $('kwError').hidden = !text; }

function buildKeywordItem(item) {
	const box = el('input', { type: 'checkbox', checked: item.on });
	box.addEventListener('change', () => { item.on = box.checked; updateKeywordCount(); });
	item.box = box;
	const text = el('span', { textContent: item.name || item.keyword });
	if (item.name) text.append(' ', el('small', { textContent: item.keyword }));
	return el('li', {}, el('label', {}, [box, text]));
}

function updateKeywordCount() {
	const count = picker.items.filter((item) => item.on).length;
	$('kwCount').textContent = count ? label('WebKeywordCount', count) : label('WebKeywordNone');
	for (const group of picker.data.groups) {
		const on = group.items.filter((item) => item.on).length;
		group.summary.textContent = on ? `${group.title} (${on})` : group.title;
	}
}

// hostに画面を移して、いまのキーワードファイルの内容を表示する
async function loadKeyword(host) {
	host.append($('keywordPicker'));
	showKeywordError('');
	$('kwUrl').value = '';
	updateKeywordButton();
	picker.data = null;
	for (const id of ['kwFoundBox', 'kwConnect']) $(id).hidden = true;
	for (const id of ['kwCount', 'kwFound', 'kwFavorite', 'kwOthers', 'kwGroups']) $(id).replaceChildren();
	for (const id of ['kwSave', 'kwAdd']) $(id).disabled = true;
	let data;
	try { data = await api('GET', '/api/keyword'); } catch (error) { showKeywordError(error.message); return; }
	picker.data = data;
	picker.items = [data.favorite].concat(data.others, ...data.groups.map((group) => group.items));
	for (const item of picker.items) item.saved = item.on;
	$('kwFavorite').append(buildKeywordItem(data.favorite));
	$('kwConnect').hidden = data.connected;
	$('kwOthers').append(...data.others.map(buildKeywordItem));
	data.groups.forEach((group, index) => {
		group.summary = el('summary');
		// 最初の見出しと、選んでいるものがある見出しだけ、開いておく
		const open = index === 0 || group.items.some((item) => item.on);
		$('kwGroups').append(el('details', { className: 'kw-group', open }, [group.summary, el('ul', { className: 'kw-list' }, group.items.map(buildKeywordItem))]));
	});
	for (const id of ['kwSave', 'kwAdd']) $(id).disabled = false;
	updateKeywordCount();
}

// 番組・タレントを、選んだ状態で一覧に足す。すでにあるものなら、選んだ状態にするだけ
function pickKeyword(found) {
	let item = picker.items.find((other) => other.keyword === found.keyword);
	if (!item) {
		item = { keyword: found.keyword, name: found.name, on: false, saved: false };
		picker.items.push(item);
		$('kwOthers').append(buildKeywordItem(item));
	}
	item.on = true;
	item.box.checked = true;
	updateKeywordCount();
}

function buildFoundItem(found) {
	const button = el('button', { type: 'button', className: 'btn' });
	const show = () => {
		const added = picker.items.some((item) => item.keyword === found.keyword && item.on);
		button.textContent = label(added ? 'WebKeywordAdded' : 'WebKeywordAdd');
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
	const changes = picker.items.filter((item) => item.on !== item.saved).map(({ keyword, name, on }) => ({ keyword, name, on }));
	if (!changes.length) { showView('viewMain'); return; }
	for (const id of ['kwSave', 'wizNext']) $(id).disabled = true;
	try { await api('POST', '/api/keyword', { changes, stamp: picker.data.stamp }); showView('viewMain'); }
	catch (error) { showKeywordError(error.message); $('kwError').scrollIntoView({ block: 'center' }); }
	for (const id of ['kwSave', 'wizNext']) $(id).disabled = false;
}

async function stopJob() {
	$('btnKillAll').disabled = true;
	try { await api('POST', '/api/stop', {}); await refresh(); } catch (error) { showMessage(error.message); }
}

// ---------------------------------------------------------------- 起動
async function loadInit() {
	const init = await api('GET', '/api/init');
	state.labels = init.labels;
	state.logLimit = init.logLimit;
	document.documentElement.lang = init.lang.split('-')[0];
	$('lblVersion').textContent = `Version ${init.version}`;
	$('hostName').textContent = init.hostName;
	applyLabels();
	return init;
}

async function start() {
	let init;
	try { init = await loadInit(); } catch (error) { showOverlay(CONNECT_FAILED); return; }
	for (const button of document.querySelectorAll('[data-job]')) button.addEventListener('click', () => runJob(button.dataset.job));
	for (const button of document.querySelectorAll('[data-open]')) button.addEventListener('click', () => openFolder(button.dataset.open));
	for (const button of document.querySelectorAll('[data-file]')) button.addEventListener('click', () => openFile(button.dataset.file));
	for (const button of document.querySelectorAll('[data-theme-choice]')) button.addEventListener('click', () => chooseTheme(button.dataset.themeChoice));
	$('btnKillAll').addEventListener('click', stopJob);
	$('trialStop').addEventListener('click', stopJob);
	$('btnKeywordOpen').addEventListener('click', () => { showView('viewKeyword'); loadKeyword($('keywordHost')); });
	$('kwAddForm').addEventListener('submit', (event) => { event.preventDefault(); if (!$('kwAdd').disabled) addKeyword(); });
	$('kwUrl').addEventListener('input', updateKeywordButton);
	$('kwConnectOpen').addEventListener('click', () => openSetting(null, $('viewWizard').hidden ? 'viewKeyword' : 'viewWizard'));
	window.addEventListener('focus', updateConnected);
	$('kwEdit').addEventListener('click', () => { showView('viewMain'); openFile('btnKeywordOpen'); });
	$('kwCancel').addEventListener('click', () => showView('viewMain'));
	$('kwSave').addEventListener('click', saveKeyword);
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
	$('trialForm').addEventListener('submit', (event) => { event.preventDefault(); startTrial(); });
	$('btnClearLog').addEventListener('click', async () => { try { await api('POST', '/api/log/clear', {}); await refresh(); } catch (error) { showMessage(error.message); } });
	$('btnSetting').addEventListener('click', () => openSetting());
	$('btnCancel').addEventListener('click', closeSetting);
	$('btnSave').addEventListener('click', saveSetting);
	$('btnExit').addEventListener('click', async () => {
		try { await api('POST', '/api/exit', {}); state.stopped = true; showOverlay(label('WebExited')); }
		catch (error) { showMessage(error.status === 409 ? label('WebBusyExit') : error.message); }
	});
	$('inputPanel').addEventListener('submit', (event) => { event.preventDefault(); submitInput($('inputUrls').value); });
	$('inputFinish').addEventListener('click', () => submitInput(''));
	// URLの入力欄では、Enterは改行(複数のURLを入力できる)。Ctrl+Enter(macOSはCommand+Enter)でダウンロードを始める
	$('inputUrls').addEventListener('keydown', (event) => { if (event.key === 'Enter' && (event.ctrlKey || event.metaKey)) { event.preventDefault(); submitInput($('inputUrls').value); } });
	$('fileCancel').addEventListener('click', () => $('dlgFile').close());
	$('folderCancel').addEventListener('click', () => $('dlgFolder').close());
	poll();
	const received = takeConnectValues();
	if (received) await openSetting(received);
	else if (init.needSetting) await openWizard(false);
}

// 画面の部品を使う処理は、HTMLを読み終えてから始める(このスクリプトは、headで読み込むため)
document.addEventListener('DOMContentLoaded', () => { applyTheme(); start(); });
