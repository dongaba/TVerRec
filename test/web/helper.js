// ブラウザー版GUIの画面と、Chrome拡張機能のテストで使う道具
//   - TVerRecを、仮のフォルダに写して起動する(本物の設定や番組には触れない)
//   - TVerやGitHubとは通信しない(dev/dev_functions.ps1で、通信する処理を差し替える)
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const repoRoot = path.resolve(__dirname, '../..');

// リポジトリのうち、起動に要るフォルダを、仮のフォルダに写す
function copyApp() {
	// Windowsの短い名前(RUNNER~1など)を、TVerRecが表示する、長い名前にそろえる
	const root = fs.realpathSync.native(fs.mkdtempSync(path.join(os.tmpdir(), 'tverrec-web-')));
	for (const name of ['conf', 'db', 'list', 'resources', 'src', 'unix', 'win']) {
		const from = path.join(repoRoot, name);
		if (fs.existsSync(from)) fs.cpSync(from, path.join(root, name), { recursive: true, filter: (file) => !/[\\/]conf[\\/](user_setting\.ps1|keyword\.conf|ignore\.conf)$/.test(file) });
	}
	fs.copyFileSync(path.join(repoRoot, 'VERSION'), path.join(root, 'VERSION'));
	for (const name of ['bin', 'dev', 'log', 'download', 'work', 'save']) fs.mkdirSync(path.join(root, name), { recursive: true });
	return root;
}

// 仮のフォルダに、設定と、通信しないための差し替えを書く
function prepareApp(root, { notices = null, updateTag = '' } = {}) {
	const dir = (name) => path.join(root, name).replace(/'/g, "''");
	fs.writeFileSync(path.join(root, 'conf', 'user_setting.ps1'), [
		`$script:downloadBaseDir = '${dir('download')}'`,
		`$script:downloadWorkDir = '${dir('work')}'`,
		`$script:saveBaseDir = '${dir('save')}'`,
		'$script:disableUpdateYoutubedl = $true',
		'$script:disableUpdateFfmpeg = $true',
		'$script:disableCheckPowerShellUpdate = $true',
		'$script:disableToastNotification = $true',
		'$script:loopCycle = 3600',
		"$script:preferredLanguage = 'ja-JP'",
		''].join('\n'));
	fs.writeFileSync(path.join(root, 'conf', 'keyword.conf'), '# テスト用のキーワード\n');
	fs.writeFileSync(path.join(root, 'dev', 'dev_functions.ps1'), [
		'function Invoke-TVerRecUpdateCheck { }',
		'function Invoke-StatisticsCheck { }',
		"function Get-JpIP { return '133.0.0.1' }",
		// キーワードごとの番組の数は、TVerに問い合わせずに、決めた数を返す
		'function Get-Token { }',
		"function Measure-KeywordEpisode { Param ($Keyword) if ($Keyword -eq 'series/srfail') { return -1 } ; if ($Keyword -like 'series/*') { return 0 } ; return 1234 }",
		// お知らせは、控えだけを使う(GitHubに取りに行かない)
		'function Get-TVerRecNoticeJson { throw "offline" }',
		''].join('\n'));
	if (notices) {
		const nextCheckAt = new Date(Date.now() + 2 * 3600 * 1000).toISOString();
		fs.writeFileSync(path.join(root, 'db', 'notice.json'), JSON.stringify({ nextCheckAt, notices, dismissed: [], shown: {} }));
	}
	// 新しい版が公開されていることにする(確認した結果の控えだけを置く)
	if (updateTag) fs.writeFileSync(path.join(root, 'db', 'update_check.json'), JSON.stringify({ tag: updateTag, dismissed: '' }));
}

// TVerRecのブラウザー版GUIを起動して、開くURLを返す
async function startGui(root, port) {
	const child = spawn(process.env.PWSH || 'pwsh', ['-NoProfile', '-File', path.join(root, 'src', 'gui', 'gui_web.ps1'), '-NoBrowser', '-Port', String(port)], {
		env: { ...process.env, POWERSHELL_TELEMETRY_OPTOUT: '1', NO_PROXY: '127.0.0.1,localhost', no_proxy: '127.0.0.1,localhost' },
	});
	let output = '';
	child.stdout.on('data', (data) => { output += data; });
	child.stderr.on('data', (data) => { output += data; });
	const exited = new Promise((resolve) => child.on('exit', resolve));
	for (let i = 0; i < 600 && !/token=\S+/.test(output) && child.exitCode === null; i++) await new Promise((resolve) => setTimeout(resolve, 200));
	const match = output.match(/http:\/\/\S+token=\S+/);
	const stop = async () => {
		child.kill('SIGTERM');
		const timer = setTimeout(() => child.kill('SIGKILL'), 8000);
		await exited;
		clearTimeout(timer);
		fs.rmSync(root, { recursive: true, force: true, maxRetries: 3 });
	};
	if (!match) { await stop(); throw new Error(`TVerRecのGUIを起動できませんでした。\n${output.slice(-2000)}`); }
	return { url: match[0], stop, output: () => output };
}

module.exports = { repoRoot, copyApp, prepareApp, startGui };
