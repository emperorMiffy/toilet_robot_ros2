# Toilet Robot ROS 2 設計・実装仕様

この文書は、ChatGPTや開発者が現行コードを説明・調査するときの参照資料。起動と操作は [README.md](README.md) にある。作業権限はリポジトリの AGENTS.md に従う。Jetsonの導入状況、センサの実測値、試験結果は現物・ログ・最新の試験記録で確認する。

## システムの構成と運用仕様

JetsonでRPLIDARのスキャンから移動を推定し、RViz2で地図を表示・保存する。車体は手押しまたは既存のラジコン操作で動かす。マッピングからESP32への速度指令は送らない。

## 起動と保存

JetsonにROS 2 Jazzyと依存が入っている前提。ソースを更新した直後は、ワークスペースのルートで再ビルドする。

```bash
source /opt/ros/jazzy/setup.bash
colcon build --packages-select toilet_robot_mapping
```

Jetsonのデスクトップ端末で、次の1コマンドを実行する。ポートは `ls -l /dev/serial/by-id/` で確認したRPLIDARのパスに置き換える。末尾は車体に対するLiDARの取り付け位置 **X Y Z**（m）と角度 **ROLL PITCH YAW**（rad）の実測値。

```bash
./scripts/mapping.sh /dev/serial/by-id/RPLIDAR_DEVICE X Y Z ROLL PITCH YAW
```

取り付け位置・角度は車体の座標系 `base_link` を基準とする。この試作機では、4輪の中心を囲む四角形の中央を床に投影した点を原点とする。白い網が立つ側が後ろ、LiDARが付いている側が前。

| 入力 | 測り方 |
| --- | --- |
| `X`・`Y` | 原点からLiDARの回転中心までの水平距離。前が +X、左が +Y（m） |
| `Z` | 床からレーザーが出る高さ（m） |
| `ROLL`・`PITCH` | 車体のX軸・Y軸回りの傾き（rad）。LiDARが水平なら両方0 |
| `YAW` | 車体前方からLiDARのスキャン角度0°の方向までの角度。上から見て反時計回りがプラス（rad） |

入力例は `0.20 0 0.30 0 0 0`。回転中心が車体中央より前に20 cm、左右中央、レーザーの高さが30 cmで、水平かつスキャン角度0°が車体正面を向く場合の値。後方120°を車体基準で除外するため、正面に箱などを置いてRViz2の `/scan_raw`（Fixed Frame を `laser`）でスキャンの0°方向を確かめる。

### LiDARを水平のまま180°回した場合

取り付け位置と高さが変わらなければ、末尾の `YAW` だけに π rad を足す。元が0なら `3.14159265` を指定する。この例の `X Y Z` は再計測した値または従来の実測値に置き換える。

```bash
ROS_DOMAIN_ID=97 ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST \
  bash scripts/mapping.sh /dev/ttyUSB0 X Y Z 0 0 3.14159265
```

これは上から見てLiDARを回した場合の設定。確認するときは、車体正面に箱を置き、RViz2の Fixed Frame を `base_link` にして前方に点が出ることを確かめる。取り付け角を起動引数で変えるだけなら再ビルドは不要。別端末からトピックを確認するときは、起動端末と同じ `ROS_DOMAIN_ID` とディスカバリー設定を使う。

### 起動後の操作

TF、RPLIDARドライバ、RF2O、SLAM Toolbox、RViz2がまとめて起動する。同じTFを別の端末で配信している場合は先に終了する。画面のないSSH端末では、コマンドの先頭に `MAPPING_USE_RVIZ=false` を付ける。

- **Enter** でその時点の地図をYAMLとPGMに保存する。保存後もマッピングは続く。
- **`q` → Enter** で終了する。
- ログと地図は起動ごとに `mapping_sessions/日時_識別子/` に入る。日時は実行端末の時刻、識別子は同じ秒の起動を区別するためのもの。地図は `maps/map_01/`、`maps/map_02/` の順に保存され、各フォルダに `save.log` を残す。共有時は起動フォルダごとZIPにする。

## ROS 2のファイル構成

```text
scripts/mapping.sh                     # 起動・保存・終了
src/toilet_robot_mapping/
├── CMakeLists.txt / package.xml        # ビルドと依存
├── launch/mapping.launch.py           # ROS 2ノードの起動
├── config/slam.yaml                   # 地図生成の設定
├── config/mapping.rviz                # 地図とスキャンの表示設定
└── scripts/rear_scan_filter.py        # 車体後方120°の除外
```

## データの流れ

| データ | 配信元 → 利用先 |
| --- | --- |
| `/scan_raw`（`LaserScan`） | RPLIDARドライバ → 後方除外フィルタ。全周の生データ |
| `/scan`（`LaserScan`） | 後方除外フィルタ → RF2O・SLAM Toolbox・RViz2。車体の真後ろから左右60°ずつを除外 |
| `/odom_rf2o`（`Odometry`）とTF `odom → base_link` | RF2Oが移動を推定。SLAM Toolboxは動的TFを使う |
| TF `base_link → laser` | スクリプトが実測の取り付け位置・向きを配信 |
| `/map`（`OccupancyGrid`）とTF `map → odom` | SLAM Toolboxが配信。`/map` をRViz2で表示し、保存CLIでYAML・PGMに保存 |

網の映り込みを確認するときは、RViz2で `/scan_raw` と除外後の `/scan` を見比べる。

### 座標系と後方除外の関係

TFの接続は `map → odom → base_link → laser`。SLAM Toolboxの `map → odom` は地図上の補正、RF2Oの `odom → base_link` は連続スキャンから推定した車体の移動、`base_link → laser` は固定の取り付け位置・向き。どの変換も同じ組み合わせを複数のノードから配信しない。

後方除外フィルタは、各ビームの方向を取り付けTFで車体座標に変換し、車体前方を0°としたときの120°〜240°の測距値を無効値にする。スキャンのビーム数・角度刻み・時刻は維持する。LiDAR本体は全周を計測し、`/scan_raw` には除外前のデータが残る。取り付けTFがまだ受信できない間は、フィルタから `/scan` を配信しない。

## 起動設定と外部パッケージ

- **`mapping.sh`** はJazzyとこのワークスペースの `install/local_setup.bash` を読み込み、取り付けTFを起動して受信を待ってからマッピングを開始する。ポートを第1引数に指定する通常起動ではRF2Oを選ぶ。停止時の切り分けには `session stationary PORT X Y Z ROLL PITCH YAW` を使う。このモードでは `odom → base_link` を固定するため、試験中はLiDARを動かさない。
- **`mapping.launch.py`** を直接使う場合、`odometry_source` の既定値は `external`。RF2Oを使うには `odometry_source:=rf2o` を指定する。実機ドライバ起動時のA1設定は115200 baud、スキャンフレームは `laser`、後方除外は既定で有効。`mask_rear:=false` で地図入力を全周に切り替えられる。外部スキャンを使う `start_lidar:=false` では既定でフィルタが無効。録画のスキャンでフィルタを確認する場合は `/scan_raw` を入力にし、明示的に `mask_rear:=true` を指定する。
- **`slam.yaml`** はマッピングモード、地図解像度0.05 m/セル、地図更新間隔2秒を設定する。**`mapping.rviz`** は Fixed Frame `map` で地図と除外後のスキャンを表示する。
- **外部パッケージ**は `sllidar_ros2`（RPLIDARドライバ）、`rf2o_laser_odometry`（スキャンオドメトリ）、`slam_toolbox`（地図生成）、`nav2_map_server`（保存CLI）、`tf2_ros`・`tf2_ros_py`（TF）、`rviz2`（GUI）。`sllidar_ros2` やRF2Oが別ワークスペースにある場合は、その `install/local_setup.bash` を先に読み込む。現行のスクリプトは、その別ワークスペースの場所を自動では探さない。

RF2Oの `/odom_rf2o` はLiDARからの推定値。上流実装では `twist.twist.linear.y` がゼロ固定なので、横移動の検証では速度欄から判断せず、`odom → base_link` またはオドメトリの姿勢の変化を確認する。

## JetsonでGitHubから更新する

Gitで追跡するのはソース、設定、スクリプト、README。 `build/`、`install/`、`log/`、`mapping_sessions/`、ローカル進捗記録は除外する。x86-64 PCとARM64 Jetsonでソースは共通で、実行環境は各機器でビルドする。すでにJetsonで動作する依存は、アプリ側の更新ごとに再ビルドする必要はない。

Jetsonに `develop` のGitクローンがある場合は、マッピングを停止し、そのワークスペースで以下を実行する。外部依存の別ワークスペースを使う場合は、Jazzyのセットアップ後、ビルド前にその環境を読み込む。SCPで展開しただけのフォルダを使っている場合は、最初に `develop` を別フォルダへクローンし、既存のJetson用依存を読み込んでビルドする。

```bash
git status --short --branch
git pull --ff-only
source /opt/ros/jazzy/setup.bash
colcon build --packages-select toilet_robot_mapping
```

## 表示・保存に問題があるとき

| 状態 | 確認するデータ・ログ |
| --- | --- |
| ポートが開かない | デバイスパスと読み書き権限、他プロセスの使用状況、`mapping.log` |
| `/scan_raw` は出るが `/scan` が出ない | 実機既定のフィルタ有効時は `base_link → laser` と `tf_check.log` を確認する |
| 地図が出ない、または壁が二重に見える | `/scan`、`/odom_rf2o`、TFの向きと時刻、`mapping.log`。停止したままスキャンと地図を見比べる |
| 保存できない | `/map` が生成されているかと、該当する `maps/map_*/save.log` |
| Jetsonの画面がない | `MAPPING_USE_RVIZ=false` で起動し、地図の保存は同じ端末で行う |

相談時は該当する `mapping_sessions/` 内の日時付きフォルダ をフォルダごと共有すると、起動・TF・ROS 2のログと地図を照合できる。YAMLとPGMからは地図の寸法や解像度を確認できる。後方除外の実動作を確認するには、同じ時点の `/scan_raw` と `/scan` の表示またはデータも添える。

## 解説・調査で確認するコード

| 確認したいこと | 参照先 |
| --- | --- |
| どの環境を読んで、何を一緒に起動するか | [scripts/mapping.sh](scripts/mapping.sh) |
| 実機と外部スキャンの切り替え、ドライバの設定、ノード間の接続 | [mapping.launch.py](src/toilet_robot_mapping/launch/mapping.launch.py) |
| 後方120°の判定と無効化の処理 | [rear_scan_filter.py](src/toilet_robot_mapping/scripts/rear_scan_filter.py) |
| 地図の解像度、更新周期、SLAMが使うフレームとトピック | [slam.yaml](src/toilet_robot_mapping/config/slam.yaml) |
| RViz2で表示するフレームとトピック | [mapping.rviz](src/toilet_robot_mapping/config/mapping.rviz) |
| ビルド時に配置するファイルと依存関係 | [CMakeLists.txt](src/toilet_robot_mapping/CMakeLists.txt)、[package.xml](src/toilet_robot_mapping/package.xml) |

実機での起動時は、ドライバが全周スキャンを `/scan_raw` に出し、フィルタが除外範囲の測距値を `NaN` にして `/scan` を配信する。角度やビーム数の変更はない。 `Enter` が呼ぶのは `/map` の保存で、マッピング開始の操作は起動コマンド。保存先を新しく作ってからYAMLとPGMを書き出すため、同じ起動中の複数回の保存を区別できる。

`stationary` は固定したセンサで入出力を確認する切り分け用。移動を伴う説明では、RF2Oが推定する動的なTFと、固定の取り付けTFを区別する。取り付け位置・角度は起動時に変えられる値であり、例にある座標やポートを実機の確定値として扱わない。表示・保存された地図だけでは、移動方向や後方除外の正しさまでは判断できない。
