# Toilet Robot ROS 2

## 第1段階　既存パッケージの基本動作確認

確認環境は Ubuntu 24.04.4 LTS（x86-64）、ROS 2 Jazzy（`ros-jazzy-ros-base` 0.11.0）、Gazebo Harmonic（Gazebo Sim 8.15.0）、`ros_gz` 1.0.25、RViz2 14.1.24、SLAM Toolbox 2.8.5、Nav2 1.3.14。TurtleBot3 デモ（`nav2_minimal_tb3_sim` 1.0.1）と `teleop_twist_keyboard` も導入済み。

### 起動と確認

各端末に同じ環境変数を設定し、試験専用の ROS ドメインと Gazebo パーティションを使用する。

```bash
source /opt/ros/jazzy/setup.bash
export ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST ROS_DOMAIN_ID=93 GZ_PARTITION=toilet_stage1
ros2 launch nav2_bringup tb3_simulation_launch.py headless:=True use_rviz:=False
```

- `ros2 topic echo --once /scan sensor_msgs/msg/LaserScan` で仮想 LiDAR が配信されていることを確認する。`/clock` と `/odom` も確認する。
- 既定地図では `/initialpose` にデモの初期位置 `(-2.00, -0.50)` m、ヨー角 0 rad（`map` 座標系）を指定する。Nav2 有効化後、`/navigate_to_pose` に `(-1.55, -0.50)` m、ヨー角 0 rad を指定する。
- 地図生成では既定地図のデモを停止し、同じ起動コマンドに `slam:=True` を加える。`/map` が配信されたら `ros2 run nav2_map_server map_saver_cli -f ./tb3_map --ros-args -p use_sim_time:=true` で YAML と PGM を保存できる。再読込時は SLAM のデモを停止し、既定の起動コマンドに `map:=<YAMLの絶対パス>` を加える。初期姿勢は読み込んだ地図の座標系に合わせる。

### 試験結果

- ヘッドレスの TurtleBot3 デモで `/clock`、`/scan`、`/odom` を受信した。既定地図では AMCL に初期位置を入力し、Nav2 の短距離ゴールが `SUCCEEDED`（エラーコード 0）で終了した。
- SLAM Toolbox が停止中の仮想 LiDAR スキャンから生成した地図（112 × 102 セル、0.05 m/セル）を保存し、Nav2 の地図サーバーで再読込した。
- 保存地図では既定地図の初期位置が地図範囲外だった。初期位置を `(0.00, 0.00)` m に設定し直すと、`(0.45, 0.00)` m、ヨー角 0 rad へのゴールも `SUCCEEDED`（エラーコード 0）で終了した。
- GUI で起動した TurtleBot3 デモでは、ユーザーが RViz2 からゴールを指定し、Gazebo 上でロボットが障害物を避けながら移動する様子を目視で確認した。
- TurtleBot4 の倉庫デモを手動走行して SLAM 地図を作成し、`warehouse_map.yaml` と `warehouse_map.pgm` に保存した（1002 × 606 セル、0.05 m/セル）。保存地図を読み込んだ Nav2 で、マッピング済みの範囲内にある遠方のゴールへ、複雑な経路を通って到達したことをユーザーが確認した。走行距離やゴール座標は未記録。
- 条件を定めた障害物回避の個別試験は未実施。ヘッドレス試験では、一部の ROS 2 照会で Fast DDS の共有メモリエラーが発生した。

## 第2段階　RPLIDARによる環境地図の生成・保存

`src/toilet_robot_mapping` は、SlamtecのRPLIDAR A1用ROS 2ドライバとSLAM Toolboxのオンライン非同期マッピングを起動する。ドライバは実時間で `/scan`（`sensor_msgs/msg/LaserScan`、フレーム `laser`）を配信する。SLAM Toolboxはスキャン時刻のTFを使い、`/map`（`nav_msgs/msg/OccupancyGrid`、既定の解像度 0.05 m/セル）と `map → odom` を配信する。

### 依存関係とビルド

Ubuntu 24.04 LTS、ROS 2 Jazzy、colcon、`slam_toolbox`、`tf2_ros`、`nav2_map_server`、Slamtecの `sllidar_ros2` が必要。表示する場合はRViz2も使用する。導入済みの依存は `ros2 pkg prefix <パッケージ名>` で確認する。未導入の `sllidar_ros2` は [Slamtec公式README](https://github.com/Slamtec/sllidar_ros2/blob/main/README.md) に従って別途導入し、ソースからビルドする場合は採用したコミットIDを記録する。別ワークスペースに導入した場合は、その環境を先に読み込む。

ワークスペースのルートで実行する。正常時は `colcon` が対象パッケージの完了を表示する。

```bash
source /opt/ros/jazzy/setup.bash
colcon build --packages-select toilet_robot_mapping
source install/local_setup.bash
ros2 launch toilet_robot_mapping mapping.launch.py --show-args
```

### 起動とTFの確認

1. 接続したRPLIDARのデバイスを `ls -l /dev/serial/by-id/` などで確認する。A1の既定通信速度は115200 baud。別の機器を開かないよう、確認できたRPLIDARのデバイスパスを指定する。ポートを開けない場合はデバイス名と現在のユーザーのアクセス権を確認する。 [SlamtecのA1起動設定](https://github.com/Slamtec/sllidar_ros2/blob/main/launch/sllidar_a1_launch.py)
2. 同じROSドメインで、`base_link → laser` を実測した取り付け位置・姿勢から配信する。前方 +x、左方 +y、上方 +z、並進は m、角度は rad。URDFの固定関節がこのTFを配信していればそのまま使う。未配信なら別端末で `ros2 run tf2_ros static_transform_publisher --frame-id base_link --child-frame-id laser --x X --y Y --z Z --roll ROLL --pitch PITCH --yaw YAW` を実行する。大文字の値は実測値に置き換える。
3. 移動しながら地図を作る場合は、外部のオドメトリノードから各スキャン時刻に有効な動的TF `odom → base_link` を配信する。`/odom` トピックだけではTFは提供されない。オドメトリが未準備の場合は装置を固定し、初回の受信・保存確認に限り `ros2 run tf2_ros static_transform_publisher --frame-id odom --child-frame-id base_link` を別端末で起動する。動的TFへ切り替える前にこの静的TFの配信元を終了し、マッピングも再起動する。
4. 各端末で同じROS環境を読み込み、マッピングを起動する。下のパスは確認したデバイス名に置き換える。

```bash
ros2 launch toilet_robot_mapping mapping.launch.py serial_port:=/dev/serial/by-id/RPLIDAR_DEVICE
```

`ros2 topic echo --once /scan sensor_msgs/msg/LaserScan --qos-reliability best_effort --field header` で `frame_id: laser` と更新される時刻を確認する。TFは `ros2 run tf2_ros tf2_echo odom laser` で確認する。SLAM ToolboxがActiveになった後、`ros2 topic echo --once /map nav_msgs/msg/OccupancyGrid --qos-durability transient_local --field info` で幅・高さ・解像度を確認する。地図が出ない場合は `/scan`、TFの接続と時刻、SLAM Toolboxのログを確認する。RViz2では Fixed Frame を `map` に設定し、Map（`/map`）と LaserScan（`/scan`）を表示する。外部スキャンで試験する場合は `start_lidar:=false` を指定する。実時間のスキャンとTFを使う場合は既定の `use_sim_time:=false`、Gazeboでは `use_sim_time:=true` を指定する。

### 地図の保存

SLAM Toolboxを起動したまま、試験ごとに新しい保存先を作る。成功時は `Map saved successfully` と表示され、YAMLの `image` が同じディレクトリ内のPGMを参照する。

```bash
map_dir=$(mktemp -d ./rplidar_map_XXXXXX)
ros2 run nav2_map_server map_saver_cli -t /map -f "$map_dir/map" --fmt pgm \
  --ros-args -p map_subscribe_transient_local:=true -p save_map_timeout:=10.0
```

### Gazeboでの事前試験

ビルド後、各端末でJazzyとワークスペースの環境を読み込み、仮想試験専用のドメインを設定する。TurtleBot3デモから `/clock`、`/scan`、`/odom`、TFを受け取り、Nav2は非アクティブのまま試験する。

```bash
export ROS_DOMAIN_ID=95 ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST GZ_PARTITION=toilet_mapping_sim
```

各コマンドは別端末で実行する。GUIで走行を監視する場合はデモ起動時に `headless:=False` を指定する。

```bash
ros2 launch nav2_bringup tb3_simulation_launch.py headless:=True use_rviz:=False autostart:=false use_composition:=False
ros2 launch toilet_robot_mapping mapping.launch.py start_lidar:=false use_sim_time:=true
ros2 run teleop_twist_keyboard teleop_twist_keyboard
```

走行の前後で地図の更新を確認する。保存時は「地図の保存」のCLIに `-p use_sim_time:=true` を追加する。2026-12-09のヘッドレス試験では `base_scan` のスキャンを受信し、仮想オドメトリ上で0.466 m前進した後、地図の占有データが変化した。地図は112 × 102セルから112 × 103セル（0.05 m/セル）に更新され、YAMLとPGMの保存に成功した。

### 実機試験の確認順序

1. 仮想試験用の起動と速度指令を終了し、実機試験用の端末では実時間の既定設定で起動する。
2. RPLIDARを固定した状態で、対象のシリアルポート、`/scan` のフレームと時刻、実測した `base_link → laser` の向きを確認する。
3. 停止状態で `/map` の生成とYAML・PGMの保存を確認する。移動試験は、動的な `odom → base_link` が移動とスキャン時刻に追従することを確認してから行う。

### PC試験結果とJetsonへの移植

- Ubuntu 24.04.4 LTS（x86-64）、ROS 2 Jazzy（ROS Base 0.11.0、SLAM Toolbox 2.8.5、Nav2 Map Server 1.3.14）でパッケージのビルドと起動引数の表示を確認した。
- 専用ROSドメインでドライバを無効化し、静的TFと合成した5.0 m × 3.6 mの矩形のLaserScanを入力した。100 × 72セル、0.05 m/セルの地図を生成し、YAMLとPGMを保存した。YAMLの解像度と画像参照、PGMヘッダを確認した。保存CLIの初回試行は既定の2秒でタイムアウトし、上記のQoS・待機時間を明示した試行は成功した。
- PCでのRPLIDAR実測、移動時のオドメトリを使った地図生成、Jetsonでのビルドは未実施。今回のPCでは `sllidar_ros2` の導入とRPLIDARの接続が確認できなかった。
- PCでの実機確認後、JetsonのJetPack、Jetson Linux、Ubuntuバージョン、CPUアーキテクチャ、ROS 2 Jazzyおよび依存の提供状況を確認する。対応環境がそろったJetsonのワークスペースへ `src/toilet_robot_mapping` を移し、上記の `colcon build` をJetson本体で実行する。USBデバイス名、TF、実測スキャン、地図生成・保存をJetson上で再確認する。
