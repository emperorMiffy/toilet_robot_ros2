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
