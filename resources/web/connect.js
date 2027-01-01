// TVerRec ブラウザー版GUI: TVerのページから移ってきたときに、認証情報や、追加する番組のアドレスを受け取るページ
'use strict';

// 画面の文言は合言葉が無いと受け取れないので、このページの文言は、ここに持つ
const ja = navigator.language.startsWith('ja');
const show = (japanese, english) => { document.getElementById('connectText').textContent = ja ? japanese : english; };

// 同じタブの設定画面に渡して、画面を開く。このブラウザーでTVerRecの画面を開いていなければ、falseを返す
async function handOver(addUrl, values) {
	let status = 0;
	try { status = (await fetch('/api/init', { cache: 'no-store', headers: { 'X-TVerRec': '1' } })).status; } catch (error) { /* つながらないときと同じ案内を表示する */ }
	if (status !== 200) return false;
	// 設定画面(app.js)は、受け取ったらすぐに消す
	try { sessionStorage.setItem(addUrl ? 'tverrec.add' : 'tverrec.connect', addUrl || JSON.stringify(values)); location.replace('/'); return true; } catch (error) { return false; }
}

// 認証情報をコピーするボタンを出す
function showCopyButton(values) {
	const button = document.getElementById('connectCopy');
	button.textContent = ja ? '認証情報をコピー' : 'Copy credentials';
	button.hidden = false;
	button.addEventListener('click', async () => {
		try {
			await navigator.clipboard.writeText(Object.entries(values).map(([name, value]) => `${name}=${value}`).join('&'));
			button.textContent = ja ? 'コピーしました' : 'Copied';
		} catch (error) { show('コピーできませんでした。', 'Could not copy.'); }
	});
}

(async () => {
	// 認証情報は、URLの「#」の後ろにある(サーバーには送られない)。読み取ったら、すぐにアドレスバーから消す
	const params = new URLSearchParams(location.hash.slice(1));
	history.replaceState(null, '', '/connect');

	const values = {};
	const addUrl = params.get('add');
	for (const name of ['member_sid', 'platform_uid', 'platform_token']) if (params.get(name)) values[name] = params.get(name);
	if (!addUrl && !Object.keys(values).length) {
		show('TVerの認証情報を受け取れませんでした。TVerのページを開いて、もう一度ブックマークを押してください。', 'No TVer credentials were received. Open a TVer page and press the bookmark again.');
		return;
	}

	if (await handOver(addUrl, values)) return;
	if (addUrl) {
		show('このブラウザーでは、TVerRecの画面を開いていません。TVerRecを起動して画面を開いてから、TVerのページでもう一度ブックマークを押してください。',
			'The TVerRec screen is not open in this browser. Start TVerRec, open its screen, then press the bookmark again on the TVer page.');
		return;
	}
	// このブラウザーで、TVerRecの画面を開いていないとき
	show('このブラウザーでは、TVerRecの画面を開いていません。下のボタンで認証情報をコピーし、TVerRecの設定画面の「マイページ」にある「うまくいかないとき」に貼り付けてください。',
		'The TVerRec screen is not open in this browser. Copy the credentials with the button below, then paste them under "If it does not work" on the MyPage tab of the TVerRec settings.');
	showCopyButton(values);
})();
