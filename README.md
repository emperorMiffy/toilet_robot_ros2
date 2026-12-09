# Toilet Robot ROS 2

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

TF、RPLIDARドライバ、RF2O、SLAM Toolbox、RViz2がまとめて起動する。同じTFを別の端末で配信している場合は先に終了する。画面のないSSH端末では、コマンドの先頭に `MAPPING_USE_RVIZ=false` を付ける。

- **Enter** でその時点の地図をYAMLとPGMに保存する。保存後もマッピングは続く。
- **`q` → Enter** で終了する。
- ログと地図は起動ごとに表示される `log/mapping_session_*/` に入る。地図は `maps/` に保存操作ごとに分かれる。共有時は起動フォルダごとZIPにする。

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
