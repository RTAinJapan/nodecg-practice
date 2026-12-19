# rtainjapan-layouts 操作練習環境

[rtainjapan-layouts](https://github.com/RTAinJapan/rtainjapan-layouts) を、本番の機材なしで触れる NodeCG サーバーを AWS に立てる。

- OBS・WING・tracker は、レイアウトのリポジトリにある疑似サーバー (`src/extension/debug/fake-obs.ts` / `fake-wing.ts` / `fake-tracker.ts`) を使う。レイアウトと同じ版がイメージに入る
- tracker は既定では疑似サーバー (`src/extension/debug/fake-tracker.ts`) を使う。開催前でも寄付が自動で流れる。本物の tracker からラン・走者・入札だけを写し取ることもできる。本物を直接読むこともできる (読み取りのみ)
- スプレッドシート (解説者)、Twitch、Spotify は使わない
- 練習中に変えた状態は、インスタンスの中の NodeCG の db にしか残らない

## 構成

```
GitHub Actions (手動実行)
  rtainjapan-layouts@<ref> をビルド → ghcr.io/rtainjapan/nodecg-practice:latest と :<sha> に push

EC2 (デフォルト VPC、t3a.small、Ubuntu 24.04)
  起動のたびに:
    1. Cloudflare の A レコード (DNS のみ、TTL 60) を自分のパブリック IP に向ける
    2. イメージを pull して docker compose で起動する
    3. 6 時間後の自動停止を予約する
  コンテナ: caddy (:80 / :443 を公開) / nodecg / fake-obs / fake-wing / fake-tracker
```

ダッシュボードは `https://<HostName>` で開く。caddy が Let's Encrypt の証明書を自動で取得・更新し、nodecg (9090 番、外には出さない) に渡す。HTTP で公開しないのは、`.app` のように TLD ごと HSTS プリロードされたドメインでは、ブラウザが必ず HTTPS で開こうとするため。証明書は volume `practice_caddy_data` に保存するので、停止と起動、`practice-reset` では取り直さない。

## ファイル

| ファイル | 内容 |
|---|---|
| `.github/workflows/build.yml` | レイアウトをビルドしてイメージを push する (手動実行) |
| `docker/Dockerfile` | 練習用イメージ。NodeCG 本体はレイアウトのリポジトリの `docker/nodecg/Dockerfile` で作る |
| `practice/compose.yml` | インスタンスで動かす compose。イメージに入れて配り、インスタンスが取り出して使う |
| `practice/fake-wing.txt` | 疑似 WING の起動時シナリオ (チャンネル名、マイクの発話、フェーダー) |
| `practice/samples/interval-video/` | 練習用の幕間動画のサンプル。起動時とリセット時に素材に置く |
| `tools/make-interval-videos.sh` | 幕間動画のサンプルを作り直すスクリプト (ffmpeg) |
| `cloudformation/practice.yml` | EC2、SG、IAM ロール。UserData に cfg と運用スクリプトが入っている |

## 最初の準備 (1 回だけ)

### 1. GitHub

1. Actions の **build** を `ref = master` で実行する
2. できたパッケージ (`ghcr.io/rtainjapan/nodecg-practice`、Packages → Package settings) の公開範囲を **Public** にする。
   最初の push では非公開で作られるため。Public にしておけば、インスタンスは認証なしで pull できる

### 2. Cloudflare

1. My Profile → API Tokens → Create Token → テンプレート「Edit zone DNS」で、対象ゾーンだけに絞ったトークンを作る
2. 対象ゾーンの **Zone ID** を控える (ゾーンの Overview の右下)

A レコードは最初の起動で自動で作られる。手で作っておく必要はない。**同じ名前の CNAME などが既にあると、書き換えずに止まる** (ログに `practice-dns: <ホスト名> に CNAME レコードがある…` と出る)。その場合は Cloudflare で消してから、インスタンスで `sudo practice-dns` を実行する。

### 3. AWS (トークンを Parameter Store に入れる)

以下の AWS CLI のコマンドは、プロファイルとリージョンが決まっている前提で書いている。SSO などで名前付きのプロファイルにログインしている場合は、先に環境変数で指定しておく (指定しないと既定のプロファイルが使われ、`Your session has expired` などで失敗する)。Windows の場合は「[Windows (PowerShell) の場合](#windows-powershell-の場合)」を参照。

```sh
export AWS_PROFILE=<プロファイル名>
export AWS_REGION=ap-northeast-1   # スタックを作るリージョン。パラメーターも同じリージョンに入れる

read -rs CF_TOKEN   # トークンを貼り付けて Enter (画面にも履歴にも残らない)
aws ssm put-parameter --name /nodecg-practice/cloudflare-api-token \
  --type SecureString --value "$CF_TOKEN"
unset CF_TOKEN
```

スタックを消しても残るので、作り直すたびに入れる必要はない。

## 作る / 止める / 消す

```sh
# 作る (初回の起動は apt、snap、イメージの pull で 5 分ほど)
aws cloudformation deploy --stack-name nodecg-practice \
  --template-file cloudformation/practice.yml --capabilities CAPABILITY_IAM \
  --parameter-overrides \
    HostName=<練習環境のホスト名> \
    CloudflareZoneId=<Zone ID>

# URL などはスタックの出力に出る
aws cloudformation describe-stacks --stack-name nodecg-practice --query 'Stacks[0].Outputs'

# 普段はこちら。起動は 1〜2 分、状態や素材は残る
aws ec2 stop-instances  --instance-ids <InstanceId>
aws ec2 start-instances --instance-ids <InstanceId>

# 当分使わないとき。課金は 0 になる (Cloudflare の A レコードは古い IP を向いたまま残る)
aws cloudformation delete-stack --stack-name nodecg-practice
```

起動から `AutoStopMinutes` 分 (既定 360) たつと自動で停止する。延ばしたいときはインスタンスで `sudo shutdown -c` を実行すると予約を取り消せる。

tracker の設定は次の「tracker」を参照。

スタックのパラメーター (tracker の設定など) は、最初の起動で `/etc/practice.env` と `/opt/practice/cfg/` に書き込まれる。あとから変えたいときは、スタックを作り直すか、インスタンス上のファイルを直接直して `sudo practice-update` を実行する。

## 開けないとき

1. DNS が EC2 のパブリック IP を向いているか: `dig +short <HostName>` (Windows は `Resolve-DnsName <HostName> -Type A`)。向いていなければ、インスタンスで `sudo practice-dns` を実行してメッセージを見る。Cloudflare が返したエラー (トークンが無効、ゾーン ID が違う、など) がそのまま出る
2. インスタンスの中の様子 (EC2 コンソールの「接続」→「Session Manager」で入る):

   ```sh
   sudo tail -50 /var/log/cloud-init-output.log            # 起動時の DNS 更新とイメージの pull
   sudo docker ps --format '{{.Names}} {{.Status}}'        # 5 つのコンテナが動いているか
   cd /opt/practice && sudo docker compose logs caddy | tail -30   # 証明書の取得
   ```

   証明書が取れないときは、80/tcp がどこからでも届くか (SG)、DNS が向いているかを確かめる。Let's Encrypt は 80/tcp か 443/tcp でこのインスタンスに繋いで確かめるため

## Windows (PowerShell) の場合

Windows の AWS CLI は、テンプレートを Windows の既定の文字コード (cp932) で読もうとする。テンプレートは日本語を含む UTF-8 なので、そのままだと次のエラーになる。

```text
aws: [ERROR]: 'cp932' codec can't decode byte 0x83 in position 112: illegal multibyte sequence
```

AWS CLI のコマンドを打つ前に、PowerShell で次を設定する。`$env:` で設定した値は、そのウィンドウを閉じるまで有効。毎回設定するのが面倒なら、Windows の「環境変数を編集」でユーザー環境変数に同じ値を足す。

```powershell
$env:AWS_PROFILE = "<プロファイル名>"
$env:AWS_REGION  = "ap-northeast-1"
$env:AWS_CLI_FILE_ENCODING = "UTF-8"   # AWS CLI v2 が読み込むファイルの文字コード
$env:PYTHONUTF8 = "1"                  # 念のため (CLI の中の Python も UTF-8 にする)
```

トークンを Parameter Store に入れる (入力したトークンは画面にも履歴にも残らない):

```powershell
$sec = Read-Host -AsSecureString "Cloudflare API トークン"
$token = [System.Net.NetworkCredential]::new("", $sec).Password
aws ssm put-parameter --name /nodecg-practice/cloudflare-api-token --type SecureString --value $token
Remove-Variable token, sec
```

作る / 止める / 消す。行の継続は行末のバッククォート (`` ` ``) で、後ろに空白があると継続されない:

```powershell
aws cloudformation deploy --stack-name nodecg-practice `
  --template-file cloudformation/practice.yml --capabilities CAPABILITY_IAM `
  --parameter-overrides `
    HostName=<練習環境のホスト名> `
    CloudflareZoneId=<Zone ID>

aws cloudformation describe-stacks --stack-name nodecg-practice --query "Stacks[0].Outputs"

aws ec2 stop-instances  --instance-ids <InstanceId>
aws ec2 start-instances --instance-ids <InstanceId>

aws cloudformation delete-stack --stack-name nodecg-practice
```

DNS が向いているかを確かめる (結果が EC2 のパブリック IP と同じか):

```powershell
Resolve-DnsName <練習環境のホスト名> -Type A
```

インスタンスの中に入るときは、EC2 コンソールでインスタンスを選び「接続」→「Session Manager」を使うのが手軽 (手元から `aws ssm start-session` で入るには session-manager-plugin が要る)。中は Linux なので、この README の `sudo ...` のコマンドはそのまま打てる。

## tracker

スタックのパラメーター `TrackerMode` で選ぶ。

| 使い方 | パラメーター | 中身 |
|---|---|---|
| 架空のデータ (既定) | なし | ラン 8 本、入札 2 つ、チャレンジ 2 つの架空のイベント。寄付が 10〜40 秒ごとに自動で流れる |
| 本物のイベントを写し取る | `TrackerDomain=<tracker のドメイン>`、`TrackerEvent=<イベントの pk>` | 疑似 tracker の起動時に、本物からラン・走者・入札を 1 回だけ読む。金額は 0 から始まり、寄付は自動で流れる。開催前の練習向け |
| 本物を直接読む | `TrackerMode=real`、`TrackerDomain`、`TrackerEvent`、必要なら `TrackerWebSocket` (寄付通知のパス) | 開催中の練習向け。寄付は本物の流れだけ |

写し取りのときは、疑似 tracker が起動するたびに読み直す。読めなかったときは架空のデータで動く。どちらの使い方でも、本物の tracker に書き込むことはない。

## 練習のしかた

- ダッシュボード: `https://<HostName>`
- **WING の接続先**: 最初に「WING 連携」パネルで接続先を `fake-wing` にする (ポートは既定のまま)。リセットするとまた空に戻る
- **幕間動画**: 再生と再生後の自動切替には、誰か 1 人がブラウザで `interval-video.html` (Graphics タブ) を開いておく必要がある。OBS のブラウザソースの代わり。1 か所でしか開けない
- **疑似サーバーを手で操作する**: インスタンスに入って attach する。抜けるときは **Ctrl-P Ctrl-Q** (Ctrl-C や Ctrl-D だと疑似サーバーが止まる。自動で起動し直すが、状態は初めに戻る)

  ```sh
  aws ssm start-session --target <InstanceId>   # または EC2 コンソール → 接続 → Session Manager
  sudo docker attach practice-fake-wing-1        # help でコマンド一覧 (talk / mute / fdr / status ...)
  sudo docker attach practice-fake-obs-1         # help でコマンド一覧 (シーンやトランジションの変更)
  sudo docker attach practice-fake-tracker-1     # help でコマンド一覧 (下記)
  ```

- **疑似 tracker のコマンド**

  | コマンド | 内容 |
  |---|---|
  | `donate <金額> [コメント]` / `anon <金額> [コメント]` | 寄付する / 匿名で寄付する |
  | `bids` / `bid <pk> <金額> [コメント]` | 入札の一覧 / 入札の選択肢やチャレンジに寄付する |
  | `open <pk\|all>` / `close <pk\|all>` | 入札を受付中 / 締切にする |
  | `auto <on\|off>` / `interval <最小-最大>` | 自動の寄付を止める・再開する / 間隔 (秒) を変える |
  | `total <金額>` | 総額を書き換える |
  | `status` / `reset` | 状態を表示する / 起動したときの状態に戻す |

  疑似 tracker の状態はコンテナの中にしかないので、`practice-reset` では戻らない。戻すときは `reset` コマンドか `sudo docker restart practice-fake-tracker-1` を使う

## レイアウトの更新を反映する

1. Actions の **build** を実行する (`ref` にブランチ、タグ、コミットのどれかを指定)。疑似 tracker が入ったのは rtainjapan-layouts #876 からなので、それより前の版はビルドできない
2. インスタンスで `sudo practice-update` を実行する。止まっているインスタンスなら、起動するだけで latest に入れ替わる

```sh
# 手元から実行する場合
aws ssm send-command --instance-ids <InstanceId> --document-name AWS-RunShellScript \
  --parameters commands=/usr/local/bin/practice-update

# 特定の版に固定する / 戻す (Actions の Summary に出るコミット SHA を指定)
sudo practice-update <sha>
sudo practice-update latest   # 固定をやめる
```

## リセット

```sh
sudo practice-reset       # 練習で変えた状態 (replicant) を消す
sudo practice-reset all   # アップロードした素材 (スポンサーロゴ、幕間動画など) も消す
```

## 幕間動画のサンプル

起動したときとリセットしたときに、練習用の幕間動画を 2 本、素材 (Assets の「幕間動画」) に置く。「シーン切替」パネルの動画の選択肢に出る。

| ファイル | 長さ | 形式 |
|---|---|---|
| `sample-a-15s.mp4` | 15 秒 | MP4 (H.264 / AAC) |
| `sample-b-30s.webm` | 30 秒 | WebM (VP9 / Opus) |

画面に残り秒数と進み具合のバーが出て、毎秒短いビープが鳴る (最後の 3 秒は高い音)。再生できているか、音が出ているか、いつ終わるかが分かる。

- 同じ名前のファイルが既にあれば置かない。消しても、次の起動かリセットで戻る
- 再生と、再生後にセットアップへ戻る動きには、`interval-video.html` を誰か 1 人が開いておく必要がある (「練習のしかた」を参照)
- 作り直すときは `tools/make-interval-videos.sh <太字の日本語フォント>` を実行する。今のものは Noto Sans JP Bold (OFL) で作った

## BGM の曲名

起動したときとリセットしたときに、スタックのパラメーター `InitialMusic` (既定 `すごいアーティスト\nかっこいい曲`) の曲名が自動で入る。休憩画面などの右下に出る。

- 形は `アーティスト\n曲名`。`\n` は改行ではなく、バックスラッシュと n の 2 文字 (cfg の `music.splitText` の既定値)
- 空にすると入れない
- パラメーターは最初の起動で `/opt/practice/initial-music.txt` に書かれる。あとから変えるときは、このファイルを直す
- 別の曲名をその場で入れるときは `sudo practice-music 'アーティスト\n曲名'`。外から `PUT https://<HostName>/playing-music` に `{"id": "…", "data": "アーティスト\\n曲名"}` を送っても入る (本番で曲名を送る仕組みと同じ口)

## コストの目安 (東京リージョン)

| 項目 | 費用 |
|---|---|
| t3a.small | 動いている間だけ、約 0.025 ドル/時間 |
| パブリック IPv4 | 動いている間だけ、約 0.005 ドル/時間 |
| EBS 10GB | 止めている間もかかる。約 1 ドル/月。スタックを消すと 0 |
| GitHub Actions / GHCR | 公開リポジトリなので無料 |

月に 24 時間動かす場合で、合計 約 1.7 ドル/月。

## 練習環境での制限

- 解説者の名前は表示されない。スプレッドシートを読まないため。NodeCG のログに 10 秒ごとにエラーが出るが、他の機能は普通に動く
- スケジュールと入札は、10 秒ごとに tracker の内容で上書きされる (本番と同じ動き)
- Twitch の連携とチェックリストは設定していない。チェックリストを使う場合は、cfg に `checklist` を足す
- 認証はない。URL を知っている人なら誰でも触れる。また、cfg の中身はページのソースから読める (秘密の値は入れていない)

## 開発で疑似 tracker を使う

疑似 tracker は rtainjapan-layouts の `src/extension/debug/fake-tracker.ts`。開発で使うときの手順は、rtainjapan-layouts の `docs/tracker.md` を参照。
