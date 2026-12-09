# Toilet Robot ROS 2

RPLIDAR A1の2Dスキャンから、ROS 2 JazzyとSLAM Toolboxで占有格子地図を作成し、YAMLとPGMで保存する。走行中はRF2OによるLiDARオドメトリを使用できる。ESP32への走行指令はこのパッケージから出さない。

## 1. UbuntuとROS 2を準備する

Ubuntu 24.04 LTSを使用する。Jetsonでは `uname -m` が `aarch64` であることを確認し、以下のビルドをJetson上で実行する。RViz2を使う場合はJetsonのグラフィカルセッションで起動する。

```bash
cat /etc/os-release
uname -m
dpkg-query -W nvidia-l4t-core nvidia-jetpack  # Jetsonのみ。未導入のメタパッケージはエラーになる
apt-cache policy ros-jazzy-ros-base
```

`ros-jazzy-ros-base` の候補が表示されない場合は、管理者が [ROS 2 Jazzy公式手順](https://docs.ros.org/en/jazzy/Installation/Ubuntu-Install-Debs.html) のロケールとAPTリポジトリ設定を確認し、ROS 2のAPT配布元を登録する。共有Jetsonでは共同開発者の了承を得て、APTの変更予定を先に確認する。OS全体やJetPackのアップグレードは行わない。

```bash
mapping_apt_packages=(
  git build-essential cmake libboost-dev libeigen3-dev
  python3-colcon-common-extensions
  ros-jazzy-ros-base ros-jazzy-rviz2 ros-jazzy-slam-toolbox
  ros-jazzy-nav2-map-server ros-jazzy-tf2-ros ros-jazzy-tf2-ros-py
  ros-jazzy-tf2-geometry-msgs ros-jazzy-eigen3-cmake-module
)
apt-get -s install "${mapping_apt_packages[@]}"
```

追加・更新・削除の一覧を確認した後、管理者が同じ端末で `sudo apt-get install "${mapping_apt_packages[@]}"` を実行する。RViz2の表示を別PCで行う場合、Jetson側では後述のCLI起動を使用できる。

## 2. ソースを取得してビルドする

新規セットアップの場合は、一般ユーザーでリポジトリを取得する。SCPでソース一式を受け取った場合は、`README.md`、`scripts/`、`src/` が入っているディレクトリをワークスペースとして使い、クローンを省略する。

```bash
git clone --branch develop https://github.com/emperorMiffy/toilet_robot_ros2.git
cd toilet_robot_ros2
```

以下はワークスペースのルートで実行する。依存のソースがすでにワークスペースにある場合は、クローンを省略して利用する版を確認する。RF2Oは走行中のマッピングに使用する。停止試験だけならRF2Oの取得・ビルドと実行ファイル確認は省略できる。

```bash
git clone https://github.com/Slamtec/sllidar_ros2.git src/sllidar_ros2
git clone --branch ros2 https://github.com/MAPIRlab/rf2o_laser_odometry.git src/rf2o_laser_odometry
git -C src/rf2o_laser_odometry checkout --detach b38c68e46387b98845ecbfeb6660292f967a00d3
git -C src/sllidar_ros2 rev-parse HEAD
git -C src/rf2o_laser_odometry rev-parse HEAD

source /opt/ros/jazzy/setup.bash
colcon build --packages-up-to sllidar_ros2 rf2o_laser_odometry toilet_robot_mapping \
  --parallel-workers 1 --cmake-args -DCMAKE_BUILD_TYPE=Release
source install/local_setup.bash

ros2 pkg executables sllidar_ros2
ros2 pkg executables rf2o_laser_odometry
ros2 launch toilet_robot_mapping mapping.launch.py --show-args
```

停止試験だけビルドする場合は、`colcon build` の対象を `--packages-up-to sllidar_ros2 toilet_robot_mapping` にする。正常時は `sllidar_node` と、RF2Oをビルドした場合は `rf2o_laser_odometry_node` が表示される。依存を別ワークスペースでビルド済みの場合、その `install/local_setup.bash` を先に読み込む。

## 3. RPLIDARとROSドメインを確認する

マッピングに使う**各端末**で、ワークスペースのルートから以下を実行する。`97` は例なので、Jetsonで他のROS 2システムが使っていない値にそろえる。

```bash
source /opt/ros/jazzy/setup.bash
source install/local_setup.bash
export ROS_DOMAIN_ID=97 ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST
ls -l /dev/serial/by-id/
```

共同開発者の了承後、接続状態と機器の対応を確認し、RPLIDARのシリアルパスを特定する。ESP32のポートと取り違えないようにする。A1の起動設定は115200 baud、フレーム名 `laser`、トピック `/scan`。下記の `RPLIDAR_DEVICE` は確認したデバイス名に置き換える。 [SlamtecのA1起動設定](https://github.com/Slamtec/sllidar_ros2/blob/main/launch/sllidar_a1_launch.py)

まずRPLIDARを水平に固定し、ドライバ単体でスキャンを確認する。

```bash
# 端末1
ros2 launch sllidar_ros2 sllidar_a1_launch.py \
  serial_port:=/dev/serial/by-id/RPLIDAR_DEVICE frame_id:=laser
```

```bash
# 端末2
ros2 topic echo --once /scan sensor_msgs/msg/LaserScan \
  --qos-reliability best_effort --field header
ros2 topic hz /scan
```

`frame_id: laser` と更新される時刻を確認する。RViz2を単体で開く場合は Fixed Frame を `laser` にし、LaserScan表示のトピックを `/scan` に設定する。受信を確認したら、端末1のドライバを `Ctrl+C` で終了する。

## 4. 1つの端末で起動・保存する

`mapping.sh session` に起動をまとめているため、TF、LiDARドライバ、SLAM Toolbox、RViz2のコマンドを毎回個別に入力する手間が省ける。地図保存も同じ端末からEnterキーで行える。

LiDARを水平に据え置き、センサ位置を基準座標とする停止試験は、Jetsonのデスクトップ端末で以下を実行する。ポートは手順3で確認したものに置き換える。

```bash
./scripts/mapping.sh session stationary /dev/serial/by-id/RPLIDAR_DEVICE 0 0 0 0 0 0
```

車体に取り付けて移動する場合は `stationary` を `rf2o` に変え、末尾6個の値に **X Y Z ROLL PITCH YAW** の実測値（m・rad）を指定する。スクリプト内で取り付けTFを起動するため、事前に同じTFの配信元があれば終了する。`stationary` で起動した場合はLiDARを動かさない。

- 地図が表示されたら **Enter** でYAML・PGMを保存する。保存先は実行時に表示される。
- **`q` を入力してEnter**、または **Ctrl+C** で終了する。
- 画面のないSSH端末ではコマンドの先頭に `MAPPING_USE_RVIZ=false` を付ける。起動ログは表示された `log/mapping_session_*` に残る。

以下の手順5・6は、TFを外部から配信したい場合や、ノードを個別に起動して確認する場合に使う。

## 5. 取り付けTFを個別に設定する

車体に取り付けたLiDARの位置と向きを測り、`base_link → laser` を配信する。ROS 2では前方 +x、左方 +y、上方 +z。並進はm、角度はrad。次の大文字の値を実測値に置き換え、専用端末で実行する。

```bash
ros2 run tf2_ros static_transform_publisher \
  --frame-id base_link --child-frame-id laser \
  --x X --y Y --z Z --roll ROLL --pitch PITCH --yaw YAW
```

水平に据え置いたLiDAR単体の試験では、`base_link` をセンサ座標に一致させて並進と回転をすべて0にできる。URDFなどが同じTFを配信している場合は、その配信元を使う。マッピング起動前に別端末で `ros2 run tf2_ros tf2_echo base_link laser` が変換を表示することを確認する。

## 6. マッピングを個別に起動する

### 停止状態で地図を作る

LiDARを固定したまま、別端末で `odom → base_link` の静的TFを配信する。既に同じTFを配信するノードがある場合は、二重に起動しない。

```bash
ros2 run tf2_ros static_transform_publisher --frame-id odom --child-frame-id base_link
```

マッピング用の端末で次を実行する。画面のないSSH端末では `use_rviz:=false` を指定する。

```bash
ros2 launch toilet_robot_mapping mapping.launch.py \
  serial_port:=/dev/serial/by-id/RPLIDAR_DEVICE use_rviz:=true
```

### RF2Oを使って移動しながら地図を作る

停止試験で起動したマッピングと静的な `odom → base_link` を終了し、取り付けTF `base_link → laser` の配信は継続する。Jetsonのデスクトップ端末から起動すると、RPLIDARドライバ、RF2O、SLAM Toolbox、RViz2が立ち上がる。

```bash
./scripts/mapping.sh start /dev/serial/by-id/RPLIDAR_DEVICE
```

GUIを起動せずSSHから使う場合は、以下のCLIを選ぶ。

```bash
ros2 launch toilet_robot_mapping mapping.launch.py \
  odometry_source:=rf2o serial_port:=/dev/serial/by-id/RPLIDAR_DEVICE use_rviz:=false
```

別端末で `ros2 topic echo --once /odom_rf2o nav_msgs/msg/Odometry` と `ros2 run tf2_ros tf2_echo odom base_link` を実行する。最初は停止状態と手押しで、前後・横方向・旋回に姿勢の推定が追従するかを個別に確認する。RF2Oはビーム角が前方0を中心とする前提で計算するため、角度範囲と実際の移動方向を照合する。上流実装では `twist.twist.linear.y` はゼロ固定なので、横方向は姿勢の変化で判定する。RC走行試験は、停止手段と走行許可を共同開発者と確認してから行う。

### 表示と保存

RViz2では Fixed Frame を `map` とし、Map（`/map`）とLaserScan（`/scan`）を表示する。付属の設定では地図を約2秒ごとに更新する。CLIだけでも地図の受信と保存を確認できる。マッピングを起動したまま、同じROSドメインの別端末で以下を実行する。

```bash
ros2 topic echo --once /map nav_msgs/msg/OccupancyGrid \
  --qos-durability transient_local --field info
./scripts/mapping.sh save
```

`Map saved successfully` が表示されると、スクリプトが表示した `rplidar_map_*` フォルダに `map.yaml` と `map.pgm` が作られる。保存後はマッピングを起動した端末で `Ctrl+C` を押す。

| 状態 | 確認箇所 |
| --- | --- |
| ポートを開けない | デバイスパス、接続、ユーザーの読み書き権限、他プロセスでの使用状況 |
| `/scan` が見えない | 同じROSドメイン、RPLIDARポート、ドライバログ |
| `/odom_rf2o` が見えない | `/scan`、取り付けTF、RF2Oの起動ログ |
| `/map` が見えない | `/scan`、`odom → base_link → laser` の接続とスキャン時刻、SLAM Toolboxの起動ログ |
| RViz2の表示がない | GUIセッション、Fixed FrameとTopic、MapのDurabilityがTransient Localか |

## 既存のGazeboデモで起動する

TurtleBot3デモを導入済みのPCで、各端末を同じ試験専用の `ROS_DOMAIN_ID` と `GZ_PARTITION` に設定する。下のコマンドを別端末で実行すると、仮想LiDARとGazeboのオドメトリでマッピングできる。保存CLIには `use_sim_time:=true` を指定する。

```bash
ros2 launch nav2_bringup tb3_simulation_launch.py headless:=True use_rviz:=False \
  autostart:=false use_composition:=False
ros2 launch toilet_robot_mapping mapping.launch.py start_lidar:=false use_sim_time:=true use_rviz:=true
ros2 run teleop_twist_keyboard teleop_twist_keyboard
```

```bash
map_dir=$(mktemp -d ./rplidar_map_XXXXXX)
ros2 run nav2_map_server map_saver_cli -t /map -f "$map_dir/map" --fmt pgm \
  --ros-args -p use_sim_time:=true -p map_subscribe_transient_local:=true -p save_map_timeout:=10.0
```
