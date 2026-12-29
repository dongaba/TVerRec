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

function showMessage(text) { $('messageText').textContent = text; $('dlgMessage').showModal(); }
function showOverlay(text) { $('overlayText').textContent = text; $('overlay').hidden = false; }

// ---------------------------------------------------------------- ラベル
function applyLabels() {
	for (const node of document.querySelectorAll('[data-label]')) node.textContent = label(node.dataset.label);
	for (const node of document.querySelectorAll('[data-job]')) node.textContent = label(node.dataset.job);
	for (const node of document.querySelectorAll('[data-aria-label]')) node.setAttribute('aria-label', label(node.dataset.ariaLabel));
	$('tbOutText').dataset.empty = label('WebLogEmpty');
}

// ---------------------------------------------------------------- 実行ログと状態
function appendLogs(logs) {
	const box = $('tbOutText');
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
	if (logs.length) appendLogs(logs);
	state.seq = Math.max(state.seq, data.seq);
	state.running = data.running;
	const busy = Boolean(data.running);
	for (const button of document.querySelectorAll('[data-job]')) {
		button.disabled = busy;
		button.classList.toggle('is-running', button.dataset.job === data.running);
	}
	$('btnKillAll').disabled = !busy;
	$('btnExit').disabled = busy;
	$('lblStatus').textContent = data.status;
	$('lblStatus').dataset.kind = data.statusKind;
	document.title = busy ? '▶ TVerRec' : 'TVerRec';
	// 個別ダウンロードのURL入力欄。入力待ちの間だけ、実行ログの上に表示する(実行ログと強制停止ボタンは、そのまま使える)
	const panel = $('inputPanel');
	const waiting = data.input && !state.sendingInput;
	if (waiting && panel.hidden) { $('inputUrls').value = ''; panel.hidden = false; $('inputUrls').focus(); }
	if (!waiting && !panel.hidden) panel.hidden = true;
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
function buildField(item) {
	const field = el('div', { className: 'field' });
	let input;
	if (item.kind === 'combo') {
		input = el('select', { id: `set-${item.name}` });
		input.append(el('option', { value: '', textContent: item.placeholder }));
		for (const option of item.options) input.append(el('option', { value: option, textContent: option }));
		// 手で書かれた式など、選択肢に無い値は、そのまま残せるように選択肢に加える
		if (item.value && !item.options.includes(item.value)) {
			input.append(el('option', { value: item.value, textContent: label('WebSettingExpression', item.value) }));
			input.classList.add('is-expr');
		}
		input.value = item.value;
	} else {
		input = el('input', { type: 'text', id: `set-${item.name}`, value: item.value, placeholder: item.placeholder, spellcheck: false, autocomplete: 'off' });
		// 変数や式を含む値は、読み違えないように等幅の文字で表示する
		const markExpression = () => input.classList.toggle('is-expr', /[${}]/.test(input.value));
		input.addEventListener('input', markExpression);
		markExpression();
	}
	input.dataset.setting = item.name;
	field.append(input);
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

async function openSetting() {
	let setting;
	try { setting = await api('GET', '/api/settings'); } catch (error) { showMessage(error.message); return; }
	state.setting = setting;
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
		for (const item of setting.items.filter((entry) => entry.tab === tab.name)) {
			const { field, input } = buildField(item);
			const details = el('details', {}, [el('summary', { textContent: item.label }), el('p', { className: 'desc', textContent: item.desc })]);
			const row = el('div', { className: 'item' }, [details, field]);
			if (item.presets.length) {
				row.append(el('div', { className: 'presets' }, item.presets.map((preset) => el('button', { type: 'button', className: 'btn', textContent: preset.label, onclick: () => { input.value = preset.value; input.dispatchEvent(new Event('input')); } }))));
			}
			section.append(row);
		}
		if (tab.name === 'tabSchedule') section.append(buildSchedule(setting));
		return section;
	});
	$('settingItems').replaceChildren(...sections);
	$('settingFile').textContent = label('WebSettingFile', setting.file);
	$('viewMain').hidden = true;
	$('viewSetting').hidden = false;
	showSettingTab('');
}

function closeSetting() { $('viewSetting').hidden = true; $('viewMain').hidden = false; }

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

// 最初の設定が済んでいないときの案内(設定画面を開いて、設定が必要なことを知らせる)
async function showFirstRun() {
	await openSetting();
	showMessage(label('WebSettingNeeded'));
}

async function start() {
	let init;
	try { init = await loadInit(); } catch (error) { showOverlay(CONNECT_FAILED); return; }
	for (const button of document.querySelectorAll('[data-job]')) button.addEventListener('click', () => runJob(button.dataset.job));
	for (const button of document.querySelectorAll('[data-open]')) button.addEventListener('click', () => openFolder(button.dataset.open));
	for (const button of document.querySelectorAll('[data-file]')) button.addEventListener('click', () => openFile(button.dataset.file));
	$('btnKillAll').addEventListener('click', async () => {
		$('btnKillAll').disabled = true;
		try { await api('POST', '/api/stop', {}); await refresh(); } catch (error) { showMessage(error.message); }
	});
	$('btnClearLog').addEventListener('click', async () => { try { await api('POST', '/api/log/clear', {}); await refresh(); } catch (error) { showMessage(error.message); } });
	$('btnSetting').addEventListener('click', openSetting);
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
	if (init.needSetting) await showFirstRun();
}

start();
