# Toilet Robot ROS 2

## マッピング開始

Jetsonのワークスペースで実行する。

```bash
./scripts/mapping.sh /dev/ttyUSB0 X Y Z ROLL PITCH YAW
```

`X Y Z`（m）と `ROLL PITCH YAW`（rad）は取り付けの実測値に置き換える。
