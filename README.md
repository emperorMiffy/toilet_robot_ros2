# Toilet Robot ROS 2

## マッピング開始

Jetsonのデスクトップ端末でワークスペースを開き、RPLIDARのポートを確認する。ドライバやRF2Oを別のワークスペースに入れている場合は、その `install/local_setup.bash` を先に読み込む。

```bash
ls -l /dev/serial/by-id/
./scripts/mapping.sh /dev/serial/by-id/RPLIDAR_DEVICE X Y Z ROLL PITCH YAW
```

ポートは実機のパス、`X Y Z`（m）と `ROLL PITCH YAW`（rad）は取り付けの実測値に置き換える。白い網側が後方、LiDAR側が前方。元の `YAW` が0で、LiDARを水平のまま180°回した場合は、最後の値を `3.14159265` にする。
