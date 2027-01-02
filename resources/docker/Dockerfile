FROM ubuntu:24.04

ENV POWERSHELL_TELEMETRY_OPTOUT=1

LABEL org.opencontainers.image.title="TVerRec" \
	org.opencontainers.image.source=https://github.com/dongaba/TVerRec \
	org.opencontainers.image.authors="dongaba" \
	org.opencontainers.image.licenses=MIT

#必要ソフトのインストール
RUN	apt-get update \
	&& apt-get install --no-install-recommends -y \
	curl \
	git \
	bash \
	python3-minimal \
	xz-utils \
	wget \
	apt-transport-https \
	software-properties-common \
	jq \
	libssl-dev \
	libunwind8 \
	libicu74 \
	vim \
	htop \
	sudo \
	tzdata \
	net-tools \
	python3-pycryptodome \
	&& apt-get upgrade -y \
	&& apt-get autoremove -y \
	&& apt-get clean -y  \
	&& rm -rf /var/lib/apt/lists/*

#Powershellのダウンロードと配置
# * 最新版の番号は、releases/latestの転送先のURLから調べる(GitHubのAPIは、回数の制限で失敗することがあるため)
RUN /bin/bash -c ' \
	set -euo pipefail ; \
	arch=$(arch | sed s/aarch64/arm64/ | sed s/x86_64/x64/ | sed s/amd64/x64/) ; \
	repo=https://github.com/PowerShell/PowerShell/releases ; \
	latest=$(curl -fsSL --retry 5 --retry-all-errors -o /dev/null -w "%{url_effective}" "${repo}/latest") ; \
	version=${latest##*/v} ; \
	curl -fsSL --retry 5 --retry-all-errors -o /tmp/powershell.tar.gz "${repo}/download/v${version}/powershell-${version}-linux-${arch}.tar.gz" ; \
	mkdir -p /opt/microsoft/powershell ; \
	tar -xf /tmp/powershell.tar.gz -C /opt/microsoft/powershell ; \
	ln -s /opt/microsoft/powershell/pwsh /usr/bin/pwsh ; \
	chmod a+x /opt/microsoft/powershell/pwsh ; \
	rm -f /tmp/powershell.tar.gz \
	'

#Tailscaleの配置(画面の「ほかの端末で開く」で使う。使うことにするまでは動かさない)
COPY --from=tailscale/tailscale:stable /usr/local/bin/tailscale /usr/local/bin/tailscaled /usr/local/bin/

#ディレクトリ準備
RUN mkdir -m 777 \
	/app \
	/mnt/Temp \
	/mnt/Work \
	/mnt/Save

#ユーザ切り替え
RUN echo "ubuntu ALL=(ALL) NOPASSWD: ALL" >> /etc/sudoers.d/tverrec
# (ubuntuユーザのUIDは1000。番号で書くと、実行する側が、rootではないことを確かめられる)
USER 1000

#TVerRecのインストール
# * beta・devのイメージを作るときは、--build-arg TVERREC_BRANCH=beta のように、ブランチを指定する
# * TVERREC_COMMITを指定すると、ブランチの先頭ではなく、そのコミットを使う(テストしたものと同じ内容にするため)
ARG TVERREC_BRANCH=master
ARG TVERREC_COMMIT=
WORKDIR /app
RUN git clone -b "${TVERREC_BRANCH}" https://github.com/dongaba/TVerRec.git \
	&& git -C TVerRec reset --hard "${TVERREC_COMMIT:-HEAD}"

#コンテナ用修正
WORKDIR /app/TVerRec
# (「$」で始まる名前は、PowerShellの変数として書き込むので、ここでは展開しない)
# hadolint ignore=SC2016
RUN sed -i -e "s|'TVerRec'|'TVerRecContainer'|g" ./conf/system_setting.ps1 \
	&& sed -i -e "s|\$script:confDir 'keyword.conf'|\$script:containerDir 'keyword.conf'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:confDir 'ignore.conf'|\$script:containerDir 'ignore.conf'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'history.csv'|\$script:containerDir 'history.csv'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'download_stats.csv'|\$script:containerDir 'download_stats.csv'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'series_genre.csv'|\$script:containerDir 'series_genre.csv'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'saved_episode.csv'|\$script:containerDir 'saved_episode.csv'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'watch_history.csv'|\$script:containerDir 'watch_history.csv'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'video_index.json.gz'|\$script:containerDir 'video_index.json.gz'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'video_detail.tsv'|\$script:containerDir 'video_detail.tsv'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'keyword_missing.csv'|\$script:containerDir 'keyword_missing.csv'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'save_destination.csv'|\$script:containerDir 'save_destination.csv'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'subtitle_index.tsv'|\$script:containerDir 'subtitle_index.tsv'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'chapters.tsv'|\$script:containerDir 'chapters.tsv'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'highlights.tsv'|\$script:containerDir 'highlights.tsv'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'watch_list.json'|\$script:containerDir 'watch_list.json'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'translations'|\$script:containerDir 'translations'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'notice.json'|\$script:containerDir 'notice.json'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'update_check.json'|\$script:containerDir 'update_check.json'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:dbDir 'download_failure.json'|\$script:containerDir 'download_failure.json'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:listDir 'list.csv'|\$script:containerDir 'list.csv'|g" ./src/functions/*.ps1 \
	&& sed -i -e "s|\$script:confDir 'keyword.conf'|\$script:containerDir 'keyword.conf'|g" ./src/*.ps1 \
	&& sed -i -e "s|\$script:confDir 'user_setting.ps1'|\$script:containerDir 'user_setting.ps1'|g" ./src/*.ps1 \
	&& sed -i -e "s|\$script:confDir 'user_setting.ps1'|\$script:containerDir 'user_setting.ps1'|g" ./src/*/*.ps1 \
	&& mkdir container-data \
	&& cp ./resources/sample/keyword.sample.conf ./container-data/keyword.conf \
	&& cp ./resources/sample/ignore.sample.conf ./container-data/ignore.conf \
	&& cp ./resources/sample/history.sample.csv ./container-data/history.csv \
	&& cp ./resources/sample/list.sample.csv ./container-data/list.csv \
	&& echo '##Start Setting Generated from GUI' > ./container-data/user_setting.ps1 \
	&& echo '$script:downloadBaseDir = '\''/mnt/Work'\''' >> ./container-data/user_setting.ps1 \
	&& echo '$script:downloadWorkDir = '\''/mnt/Temp'\''' >> ./container-data/user_setting.ps1 \
	&& echo '$script:saveBaseDir = '\''/mnt/Save'\''' >> ./container-data/user_setting.ps1 \
	&& echo '##End Setting Generated from GUI' >> ./container-data/user_setting.ps1

RUN chmod a+x ./unix/*.sh ./unix/cui/*.sh

ENV APP_TMP_DATA=/tmp

WORKDIR /app/TVerRec/unix
ENTRYPOINT ["/bin/bash", "../resources/docker/start_container.sh"]
#CMD ["/bin/bash"]
