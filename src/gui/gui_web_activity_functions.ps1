###################################################################################
#
#		ブラウザー版GUIの、ほかの端末とAIの操作の記録の関数
#
###################################################################################
<#
	.SYNOPSIS
		ほかの端末やAIが、TVerRecで何をしたかを記録し、画面に出すための関数を定義します。

	.DESCRIPTION
		logフォルダの「remote_PC名_日付.jsonl」に、1件を1行のJSONで書き足します。90日を過ぎたファイルは、自動で削除します。

		- AI: 行った操作を、調べただけのものも含めて、すべて記録する
		- ほかの端末: 画面を開いたこと、見た番組、内容を変える操作を記録する(一覧を見ただけのものは、記録しない)
		- 許可していない端末がつなごうとしたことも、記録する(同じ端末は、10分に1回まで)

		設定の値、ファイルの内容、認証情報、AIへの返事は、記録しません。設定は、変えた項目の名前だけを残します。
		このPCのブラウザーで開いた画面の操作は、記録しません。
		AIにできる操作には、この記録を見ることも、消すことも入れません。

	.NOTES
		このファイルは、gui_web_functions.ps1から読み込まれます。読み込んだだけでは、何も実行しません。
#>

Set-StrictMode -Version Latest

# 残す日数
$script:webActivityKeepDay = 90
# 1日のファイルの大きさの上限(バイト)。壊れたAIのアプリなどが操作を繰り返しても、ディスクを埋めないようにする
$script:webActivityMaxByte = 5MB
# 同じ端末を、続けて記録しない時間(分)。画面を開き直したときと、断ったとき
$script:webActivityOpenMin = 30
$script:webActivityBlockMin = 10

#----------------------------------------------------------------------
# ファイル
#----------------------------------------------------------------------
function Get-WebActivityFile {
	<#
		.SYNOPSIS
			このPCの操作の記録のファイルを、新しい日付から順に返します。複数のPCでフォルダを共有していても、ほかのPCの分は含みません。

		.OUTPUTS
			[System.IO.FileInfo[]]
	#>
	[OutputType([System.IO.FileInfo[]])]
	Param ()
	$logDir = [String](Get-Variable -Name logDir -Scope Script -ValueOnly -ErrorAction Ignore)
	if (!$logDir) { return @() }
	$prefix = 'remote_{0}_' -f ([Environment]::MachineName -replace '[^\p{L}\p{N}._-]', '_')
	$files = @(Get-ChildItem -LiteralPath $logDir -Filter 'remote_*.jsonl' -File -ErrorAction SilentlyContinue)
	return @($files.Where({ $_.Name.StartsWith($prefix, [StringComparison]::Ordinal) -and ($_.Name.Substring($prefix.Length) -cmatch '\A\d{8}\.jsonl\z') }) | Sort-Object -Property Name -Descending)
}

function Test-WebActivity {
	<#
		.SYNOPSIS
			操作の記録があるかどうかを返します。1秒ごとに呼ばれるので、調べるのは最初の1回だけにします。

		.OUTPUTS
			[Boolean]
	#>
	[OutputType([Boolean])]
	Param ()
	if ($null -eq $script:webActivityExists) { $script:webActivityExists = @(Get-WebActivityFile).Count -gt 0 }
	return $script:webActivityExists
}

#----------------------------------------------------------------------
# 記録
#----------------------------------------------------------------------
function Add-WebActivity {
	<#
		.SYNOPSIS
			ほかの端末かAIが行った操作を、1件記録します。記録できなくても、操作は止めません。

		.PARAMETER Kind
			screen(画面)か、ai(AI専用の窓口)。

		.PARAMETER Address
			端末のアドレス(要求のPeer)。空なら、画面は合言葉で開いた端末、AIはこのPC。

		.PARAMETER Action
			操作の名前。AIは「tool:」に続けて、Get-WebMcpToolにある名前。

		.PARAMETER Target
			番組名、検索した言葉など。認証情報と、このPCのフォルダの場所は、取り除いて記録します。

		.PARAMETER Result
			ok(できた)、failed(できなかった)、blocked(許可していないので断った)。

		.PARAMETER Change
			内容を変える操作。

		.OUTPUTS
			[Void]
	#>
	[OutputType([Void])]
	Param (
		[Parameter(Mandatory = $true)][ValidateSet('screen', 'ai')][String]$Kind,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Address = '',
		[Parameter(Mandatory = $true)][String]$Action,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Target = '',
		[Parameter(Mandatory = $false)][ValidateSet('ok', 'failed', 'blocked')][String]$Result = 'ok',
		[Switch]$Change
	)
	$logDir = [String](Get-Variable -Name logDir -Scope Script -ValueOnly -ErrorAction Ignore)
	if (!$logDir) { return }
	$device = if ($Address) { Get-WebRemoteDevice -Address $Address }
	$id = Get-WebConnectionId -Kind $Kind -Address $Address
	$now = [DateTime]::Now
	if ($Result -ceq 'blocked') {
		$last = $script:webActivityBlocked[$id]
		if (($null -ne $last) -and (($now - $last).TotalMinutes -lt $script:webActivityBlockMin)) { return }
		if ($script:webActivityBlocked.Count -ge 200) { $script:webActivityBlocked.Clear() }
		$script:webActivityBlocked[$id] = $now
	}
	# AIが名乗った名前は、つないでいるAIの控え(Add-WebConnection)にある
	$app = if (($Kind -ceq 'ai') -and $script:webConnections.ContainsKey($id)) { $script:webConnections[$id].App } else { '' }
	$line = ConvertTo-Json -Compress -InputObject ([Ordered]@{
			# UTC。「T」の入る形にすると、読むときに、PowerShellの版によって日時に変わる
			at     = $now.ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss', [CultureInfo]::InvariantCulture)
			kind   = $Kind
			name   = if ($null -ne $device) { [String]$device.name } else { '' }
			os     = if ($null -ne $device) { [String]$device.os } else { '' }
			local  = ($Kind -ceq 'ai') -and !$Address
			app    = [String]$app
			action = $Action
			target = Protect-WebMcpText -Text (Get-WebMcpText -Value $Target)
			result = $Result
			change = [Boolean]$Change
		})
	try {
		$path = Join-Path $logDir ('remote_{0}_{1}.jsonl' -f ([Environment]::MachineName -replace '[^\p{L}\p{N}._-]', '_'), $now.ToString('yyyyMMdd', [CultureInfo]::InvariantCulture))
		$file = [System.IO.FileInfo]::new($path)
		if (!$file.Exists) { Remove-OldWebActivity }
		elseif ($file.Length -ge $script:webActivityMaxByte) { return }
		[System.IO.File]::AppendAllText($path, ("{0}`n" -f $line))
		$script:webActivityExists = $true
		$script:webActivityFailed = $false
	} catch {
		# 記録できないことに気づけるように、続けて失敗したときは、最初の1回だけ知らせる
		if (!$script:webActivityFailed) { Write-Warning ($script:msg.WebActivitySaveFailed -f $_.Exception.Message) }
		$script:webActivityFailed = $true
	}
}

function Remove-OldWebActivity {
	<#
		.SYNOPSIS
			残す日数を過ぎた操作の記録を削除します。1日の最初の操作を記録するときに呼び出します。

		.OUTPUTS
			[Void]
	#>
	[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = '残す日数を過ぎた記録だけを削除する内部関数のため')]
	[OutputType([Void])]
	Param ()
	$limit = [DateTime]::Now.AddDays(-$script:webActivityKeepDay).ToString('yyyyMMdd', [CultureInfo]::InvariantCulture)
	foreach ($file in @(Get-WebActivityFile)) {
		if ([String]::CompareOrdinal($file.BaseName.Substring($file.BaseName.Length - 8), $limit) -lt 0) { Remove-Item -LiteralPath $file.FullName -Force -ErrorAction SilentlyContinue }
	}
}

#----------------------------------------------------------------------
# AIの操作の内容
#----------------------------------------------------------------------
function Get-WebActivityToolTarget {
	<#
		.SYNOPSIS
			AIが行った操作の、対象(番組名や検索した言葉など)を返します。理由や字幕などの長い文章と、設定の値は含みません。

		.PARAMETER Name
			操作の名前(Get-WebMcpToolにあるもの)。

		.PARAMETER Arguments
			AIが指定した値。

		.PARAMETER Answer
			AIへの返事(JSONの文字列)。TVerで確かめた番組名を取り出すために使います。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param (
		[Parameter(Mandatory = $true)][String]$Name,
		[Parameter(Mandatory = $true)][System.Collections.IDictionary]$Arguments,
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Answer = ''
	)
	switch -CaseSensitive ($Name) {
		{ $_ -cin 'save_video', 'enable_keyword', 'disable_keyword' } {
			$data = if ($Answer.StartsWith('{')) { ConvertFrom-Json -InputObject $Answer -AsHashtable }
			if ($null -ne $data) { foreach ($key in 'title', 'name') { if ($data[$key]) { return [String]$data[$key] } } }
			return (Get-WebMcpText -Value $Arguments[$(if ($Name -ceq 'save_video') { 'episode' } else { 'keyword' })])
		}
		'start_download' { return (Get-WebActivityLabel -Key $(if ($Arguments['mode'] -ceq 'once') { 'btnBulk' } else { 'btnLoop' })) }
		'propose_cleanup' { return ([String]$script:msg.WebActivityCount -f @($Arguments['ids']).Count) }
		'propose_ignore' { return (Get-WebMcpText -Value $Arguments['text']) }
		'propose_settings' { return (Get-WebActivitySetting -Name @(@($Arguments['changes']).Where({ $_ -is [System.Collections.IDictionary] }).ForEach({ [String]$_['name'] }))) }
	}
	# 番組の番号は、題名に直す
	if ($Arguments['id'] -is [String]) {
		$path = Get-WebVideoPath -Id $Arguments['id']
		if ($path) { return [System.IO.Path]::GetFileNameWithoutExtension($path) }
	}
	foreach ($key in 'query', 'series', 'program', 'title') { if ($Arguments[$key]) { return (Get-WebMcpText -Value $Arguments[$key]) } }
	return ''
}

function Get-WebActivityLabel {
	<#
		.SYNOPSIS
			ボタンなどの名前を、先頭の絵文字を除いて返します。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String]$Key)
	$property = $script:msg.PSObject.Properties[$Key]
	if ($null -eq $property) { return '' }
	return ([String]$property.Value -replace '\A[^\p{L}\p{N}]+')
}

function Get-WebActivitySetting {
	<#
		.SYNOPSIS
			設定の項目の、画面での名前を並べます。値は含みません。

		.OUTPUTS
			[String]
	#>
	[OutputType([String])]
	Param ([Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowEmptyString()][String[]]$Name)
	# 知らない名前は、値などが混ざっているかもしれないので、残さない
	$labels = @($Name.ForEach({ Get-WebActivityLabel -Key ('{0}Header' -f $_) }).Where({ $_ }))
	if ($labels.Count -gt 5) { $labels = @($labels[0..4]) + @([String]$script:msg.WebActivityMore -f ($labels.Count - 5)) }
	return ($labels -join ', ')
}

#----------------------------------------------------------------------
# ほかの端末の画面からの操作の内容
#----------------------------------------------------------------------
function Get-WebActivityNote {
	<#
		.SYNOPSIS
			ほかの端末の画面からの要求のうち、記録する操作の名前と対象を返します。処理すると消える内容(AIからの提案など)もあるので、処理の前に呼び出します。

		.PARAMETER Route
			「POST /api/run」など。

		.PARAMETER Body
			要求の内容。

		.OUTPUTS
			[Hashtable]
			ActionとTarget。記録しない要求なら$null。
	#>
	[OutputType([Hashtable])]
	Param (
		[Parameter(Mandatory = $true)][String]$Route,
		[Parameter(Mandatory = $true)][System.Collections.IDictionary]$Body
	)
	$count = { Param ($Value) [String]$script:msg.WebActivityCount -f @($Value).Count }
	$title = { $path = Get-WebVideoPath -Id ([String]$Body['id']) ; if ($path) { [System.IO.Path]::GetFileNameWithoutExtension($path) } else { '' } }
	# 番組のページのURLだけを残す。「?」より後ろには、利用者の情報が入ることがある
	$urls = { Param ($Text) @([Regex]::Matches([String]$Text, 'https?://[^\s/?#@]+/[^\s?#]*').ForEach({ $_.Value })) -join ' ' }
	$note = { Param ($Action, $Target = '') @{ Action = $Action ; Target = [String]$Target } }
	switch -CaseSensitive ($Route) {
		'POST /api/run' {
			$job = if ((Get-WebJobDefinition).Contains([String]$Body['name'])) { Get-WebActivityLabel -Key ([String]$Body['name']) } else { '' }
			return (& $note 'run' ('{0} {1}' -f $job, (& $urls (@($Body['urls']) -join ' '))).Trim())
		}
		'POST /api/ytdl' { return (& $note $(if ([String]$Body['name'] -ceq 'nightly') { 'ytdlNightly' } else { 'ytdlUpdate' })) }
		'POST /api/stop' { return (& $note 'stop') }
		'POST /api/poweroff' { return (& $note $(if ($Body['on']) { 'powerOffOn' } else { 'powerOffOff' })) }
		'POST /api/input' {
			# 空の入力は、個別ダウンロードを終える操作
			if (![String]$Body['text']) { return (& $note 'inputEnd') }
			return (& $note 'input' (& $urls $Body['text']))
		}
		'POST /api/log/clear' { return (& $note 'logClear') }
		'POST /api/file' { return (& $note 'file' $(if ($null -ne (Get-WebFileDefinition -Name ([String]$Body['name']))) { Get-WebActivityLabel -Key ([String]$Body['name']) })) }
		'POST /api/keyword' {
			$changes = @(@($Body['changes']).Where({ $_ -is [System.Collections.IDictionary] }))
			$names = @($changes.ForEach({ '{0}{1}{2}' -f $(if ($_['on'] -eq $true) { '+' } else { '-' }), $(if ($_['name']) { $_['name'] } else { $_['keyword'] }), $(if ($_['to']) { ' to:{0}' -f $_['to'] }) }))
			if ($Body.Contains('saveDirs')) { $names = @(Get-WebActivitySetting -Name 'namedSaveDir') + $names }
			if ($names.Count -gt 5) { $names = @($names[0..4]) + @([String]$script:msg.WebActivityMore -f ($names.Count - 5)) }
			return (& $note 'keyword' ($names -join ', '))
		}
		'POST /api/videos/chapters/clear' { return (& $note 'chapterClear' (& $title)) }
		'POST /api/videos/highlights/clear' { return (& $note 'highlightClear' (& $title)) }
		'POST /api/videos/playlist/clear' { return (& $note 'watchListClear') }
		'POST /api/videos/watch/import' { return (& $note 'watchImport' (& $count $Body['ids'])) }
		'POST /api/videos/move' { return (& $note 'move' (& $count $Body['items'])) }
		'POST /api/videos/move/stop' { return (& $note 'moveStop') }
		'POST /api/proposals' {
			$proposal = @($script:webProposals.ToArray()).Where({ $_.id -ceq [String]$Body['id'] }, 'First')
			$target = if ($proposal.Count -eq 0) { '' } else {
				switch ($proposal[0].type) {
					'cleanup' { '{0} {1}' -f (Get-WebActivityLabel -Key 'McpProposeCleanupTitle'), $(if ($Body['accept'] -eq $true) { & $count $Body['items'] }) }
					'ignore' { '{0} {1}' -f (Get-WebActivityLabel -Key 'McpProposeIgnoreTitle'), $proposal[0].text }
					'setting' { Get-WebActivityLabel -Key 'McpProposeSettingTitle' }
				}
			}
			return (& $note $(if ($Body['accept'] -eq $true) { 'proposalYes' } else { 'proposalNo' }) ([String]$target).Trim())
		}
		'POST /api/remote/device' {
			$list = Get-WebRemoteDeviceList
			$device = @(@($list.pending) + @($list.devices)).Where({ $_.id -ceq [String]$Body['id'] }, 'First')
			$right = @(@('video', 'ai', 'all').Where({ $Body[$_] -eq $true }).ForEach({ Get-WebActivityLabel -Key ('WebActivityRight_{0}' -f $_) }))
			if ($right.Count -eq 0) { $right = @(Get-WebActivityLabel -Key 'WebActivityRight_none') }
			return (& $note 'device' ('{0}: {1}' -f $(if ($device.Count -gt 0) { $device[0].name } else { '' }), ($right -join ', ')))
		}
		'POST /api/settings' {
			# 画面は、変えていない項目も送ってくるので、いまの値と違うものだけを数える
			$names = @(if ($Body['values'] -is [System.Collections.IDictionary]) {
					foreach ($item in (Get-WebSettingSchema).items) {
						if (!$Body['values'].Contains($item.name)) { continue }
						$sent = [String]$Body['values'][$item.name]
						if (($sent -cne [String]$item.value) -and ($sent -cne (Hide-WebSecret -Text ([String]$item.value)))) { $item.name }
					}
				})
			return (& $note 'setting' (Get-WebActivitySetting -Name $names))
		}
		'POST /api/wizard/folder' { return (& $note 'folder') }
		'POST /api/diagnosis' { return (& $note 'diagnosis') }
		'POST /api/trial' { return (& $note 'trial' (& $urls $Body['url'])) }
	}
	return $null
}

#----------------------------------------------------------------------
# 画面に出す一覧
#----------------------------------------------------------------------
function Get-WebActivityData {
	<#
		.SYNOPSIS
			操作の記録を、新しいものから順に返します。

		.DESCRIPTION
			同じ相手が同じ操作を30分以内に続けたものは、1件にまとめて、回数を付けます。

		.PARAMETER Filter
			all(すべて)、ai(AI)、screen(ほかの端末)、change(内容を変えた操作と、断ったもの)。

		.PARAMETER Before
			続きを読むときの場所(前の返事のnext)。

		.PARAMETER Limit
			返す件数。

		.OUTPUTS
			[System.Collections.Specialized.OrderedDictionary]
			items(at、since、kind、name、os、local、app、action、target、result、change、count、tool(AIの操作の、画面用の名前))と、next(続きがなければ空)。
	#>
	[OutputType([System.Collections.Specialized.OrderedDictionary])]
	Param (
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Filter = 'all',
		[Parameter(Mandatory = $false)][AllowEmptyString()][String]$Before = '',
		[Parameter(Mandatory = $false)][Int]$Limit = 100
	)
	$items = [System.Collections.Generic.List[Object]]::new()
	$fromDay = ''
	$fromLine = [Int]::MaxValue
	if ($Before -cmatch '\A(\d{8})-(\d{1,9})\z') { $fromDay = $Matches[1] ; $fromLine = [Int]$Matches[2] }
	$next = ''
	$last = $null
	$lastKey = ''
	$tools = @{}
	foreach ($tool in Get-WebMcpTool) { $tools[$tool.name] = $tool.title }
	:files foreach ($file in Get-WebActivityFile) {
		$day = $file.BaseName.Substring($file.BaseName.Length - 8)
		if ($fromDay -and ([String]::CompareOrdinal($day, $fromDay) -gt 0)) { continue }
		try { $lines = [System.IO.File]::ReadAllLines($file.FullName) } catch { Write-Debug $_.Exception.Message ; continue }
		$start = if ($day -ceq $fromDay) { [Math]::Min($fromLine, $lines.Count) - 1 } else { $lines.Count - 1 }
		for ($i = $start ; $i -ge 0 ; $i--) {
			# 絞り込みで外れる行は、JSONを読まずに飛ばす
			if (($Filter -cin 'ai', 'screen') -and !$lines[$i].Contains(('"kind":"{0}"' -f $Filter))) { continue }
			if (($Filter -ceq 'change') -and !$lines[$i].EndsWith('"change":true}') -and !$lines[$i].Contains('"result":"blocked"')) { continue }
			# 書いている途中で止まった行などは、飛ばす
			$entry = try { ConvertFrom-Json -InputObject $lines[$i] -AsHashtable -ErrorAction Stop } catch { $null }
			if (($entry -isnot [System.Collections.IDictionary]) -or !$entry['at'] -or !$entry['action']) { continue }
			$at = [DateTimeOffset]::MinValue
			if (![DateTimeOffset]::TryParse([String]$entry['at'], [CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeUniversal, [Ref]$at)) { continue }
			$ms = $at.ToUnixTimeMilliseconds()
			$key = @($entry['kind'], $entry['name'], $entry['app'], $entry['action'], $entry['target'], $entry['result']) -join "`n"
			if (($null -ne $last) -and ($key -ceq $lastKey) -and (($last.since - $ms) -lt 1800000)) { $last.count++ ; $last.since = $ms ; continue }
			if ($items.Count -ge $Limit) { $next = '{0}-{1}' -f $day, ($i + 1) ; break files }
			$action = [String]$entry['action']
			$last = [Ordered]@{ at = $ms ; since = $ms ; kind = [String]$entry['kind'] ; name = [String]$entry['name'] ; os = [String]$entry['os'] ; local = [Boolean]$entry['local'] ; app = [String]$entry['app'] }
			$last.action = $action
			$last.tool = if ($action.StartsWith('tool:')) { $name = $action.Substring(5) ; if ($tools.ContainsKey($name)) { [String]$tools[$name] } else { $name } } else { '' }
			$last.target = [String]$entry['target']
			$last.result = [String]$entry['result']
			$last.change = [Boolean]$entry['change']
			$last.count = 1
			$lastKey = $key
			$items.Add($last)
		}
	}
	return [Ordered]@{ items = $items.ToArray() ; next = $next ; days = $script:webActivityKeepDay }
}
