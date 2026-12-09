# Toilet Robot ROS 2

## 起動

Jetsonのデスクトップ端末でワークスペースを開き、RPLIDARのポートを確認する。ドライバやRF2Oを別のワークスペースに入れている場合は、その `install/local_setup.bash` を先に読み込む。

```bash
ls -l /dev/serial/by-id/
./scripts/mapping.sh /dev/serial/by-id/RPLIDAR_DEVICE X Y Z ROLL PITCH YAW
```

ポートは実機のパス、`X Y Z`（m）と `ROLL PITCH YAW`（rad）は取り付けの実測値に置き換える。白い網側が後方、LiDAR側が前方。元の `YAW` が0で、LiDARを水平のまま180°回した場合は、最後の値を `3.14159265` にする。

画面のないSSH端末では `MAPPING_USE_RVIZ=false` を付ける。

```bash
MAPPING_USE_RVIZ=false ./scripts/mapping.sh /dev/serial/by-id/RPLIDAR_DEVICE X Y Z ROLL PITCH YAW
```

## 保存と終了

- **Enter** でその時点の地図を保存する。マッピングは続く。
- **`q` → Enter** で終了する。
- ログと地図は起動時に表示される `log/mapping_session_*/` に入る。共有するときはフォルダごとZIPにする。

## 更新

Jetson上の `develop` のクローンで、マッピングを終了してから実行する。外部パッケージの別ワークスペースを使う場合は、Jazzyを読み込んだ後、ビルド前にもその環境を読み込む。

```bash
git status --short --branch
git pull --ff-only
source /opt/ros/jazzy/setup.bash
colcon build --packages-select toilet_robot_mapping
```

[詳しい仕様・データの流れ](README_FOR_CHATGPT.md)
