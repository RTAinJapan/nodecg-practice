# rtainjapan-layouts 操作練習環境

[rtainjapan-layouts](https://github.com/RTAinJapan/rtainjapan-layouts) を、本番の機材なしで触れる NodeCG サーバーを AWS に立てる。

- OBS と WING は、レイアウトのリポジトリにある疑似サーバー (`src/extension/debug/fake-obs.ts` / `fake-wing.ts`) を使う。レイアウトと同じ版がイメージに入る
- tracker は既定では疑似サーバー (`stubs/fake-tracker.ts`) を使う。開催前でも寄付が自動で流れる。本物の tracker からラン・走者・入札だけを写し取ることもできる。本物を直接読むこともできる (読み取りのみ)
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
  コンテナ: nodecg (:9090 を公開) / fake-obs / fake-wing / fake-tracker
```

## ファイル

| ファイル | 内容 |
|---|---|
| `.github/workflows/build.yml` | レイアウトをビルドしてイメージを push する (手動実行) |
| `docker/Dockerfile` | 練習用イメージ。NodeCG 本体はレイアウトのリポジトリの `docker/nodecg/Dockerfile` で作る |
| `practice/compose.yml` | インスタンスで動かす compose。イメージに入れて配り、インスタンスが取り出して使う |
| `practice/fake-wing.txt` | 疑似 WING の起動時シナリオ (チャンネル名、マイクの発話、フェーダー) |
| `stubs/fake-tracker.ts` | 疑似 tracker (REST と寄付通知の WebSocket)。依存パッケージなし |
| `cloudformation/practice.yml` | EC2、SG、IAM ロール。UserData に cfg と運用スクリプトが入っている |

## 最初の準備 (1 回だけ)

### 1. GitHub

1. Actions の **build** を `ref = master` で実行する
2. できたパッケージ (`ghcr.io/rtainjapan/nodecg-practice`、Packages → Package settings) の公開範囲を **Public** にする。
   最初の push では非公開で作られるため。Public にしておけば、インスタンスは認証なしで pull できる

### 2. Cloudflare

1. My Profile → API Tokens → Create Token → テンプレート「Edit zone DNS」で、対象ゾーンだけに絞ったトークンを作る
2. 対象ゾーンの **Zone ID** を控える (ゾーンの Overview の右下)

A レコードは最初の起動で自動で作られる。手で作っておく必要はない。

### 3. AWS (トークンを Parameter Store に入れる)

```sh
aws ssm put-parameter --name /nodecg-practice/cloudflare-api-token \
  --type SecureString --value '<Cloudflare API トークン>'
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

## tracker

スタックのパラメーター `TrackerMode` で選ぶ。

| 使い方 | パラメーター | 中身 |
|---|---|---|
| 架空のデータ (既定) | なし | ラン 8 本、入札 2 つ、チャレンジ 2 つの架空のイベント。寄付が 10〜40 秒ごとに自動で流れる |
| 本物のイベントを写し取る | `TrackerDomain=<tracker のドメイン>`、`TrackerEvent=<イベントの pk>` | 疑似 tracker の起動時に、本物からラン・走者・入札を 1 回だけ読む。金額は 0 から始まり、寄付は自動で流れる。開催前の練習向け |
| 本物を直接読む | `TrackerMode=real`、`TrackerDomain`、`TrackerEvent`、必要なら `TrackerWebSocket` (寄付通知のパス) | 開催中の練習向け。寄付は本物の流れだけ |

写し取りのときは、疑似 tracker が起動するたびに読み直す。読めなかったときは架空のデータで動く。どちらの使い方でも、本物の tracker に書き込むことはない。

## 練習のしかた

- ダッシュボード: `http://<HostName>:9090`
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

1. Actions の **build** を実行する (`ref` にブランチ、タグ、コミットのどれかを指定)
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

`stubs/fake-tracker.ts` は依存パッケージがないので、このファイルだけで動く (Node.js 23.6 以降)。

```sh
node stubs/fake-tracker.ts --port 8080            # --help でオプション一覧
node stubs/fake-tracker.ts --from https://<tracker のドメイン> --event <pk>
```

rtainjapan-layouts の `cfg/rtainjapan-layouts.json` は次のようにする。

```json
"tracker": {"domain": "localhost:8080", "secure": false, "event": 1, "websocket": "/ws"}
```
