#!/usr/bin/env bash
set -e

usage() {
  cat <<'HELP'
使い方
  ./scripts/mapping.sh start RPLIDARのデバイスパス
  ./scripts/mapping.sh save

start はRF2OとRViz2を起動します。Jetsonのデスクトップ端末で実行し、
実測した base_link → laser のTFを先に配信してください。
save は別端末から実行します。地図はワークスペース直下に保存します。
HELP
}

case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
  start)
    if [[ $# -ne 2 ]]; then usage >&2; exit 2; fi
    if [[ ! -c "$2" || ! -r "$2" || ! -w "$2" ]]; then
      printf 'RPLIDARのポートを読み書きできません。 %s\n' "$2" >&2
      exit 1
    fi
    ;;
  save)
    if [[ $# -ne 1 ]]; then usage >&2; exit 2; fi
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac

workspace=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
if [[ ! -r /opt/ros/jazzy/setup.bash || ! -r "$workspace/install/local_setup.bash" ]]; then
  printf 'ROS 2 Jazzyを読み込み、ワークスペースを先にビルドしてください。\n' >&2
  exit 1
fi
source /opt/ros/jazzy/setup.bash
source "$workspace/install/local_setup.bash"

if [[ "$1" == start ]]; then
  for package in toilet_robot_mapping sllidar_ros2 rf2o_laser_odometry rviz2; do
    if ! ros2 pkg prefix "$package" >/dev/null 2>&1; then
      printf 'ROS 2パッケージが見つかりません。 %s\n' "$package" >&2
      exit 1
    fi
  done
  exec ros2 launch toilet_robot_mapping mapping.launch.py \
    odometry_source:=rf2o "serial_port:=$2" use_rviz:=true
fi

map_dir=$(mktemp -d "$workspace/rplidar_map_XXXXXX")
printf '地図の保存先 %s\n' "$map_dir"
exec ros2 run nav2_map_server map_saver_cli -t /map -f "$map_dir/map" --fmt pgm \
  --ros-args -p map_subscribe_transient_local:=true -p save_map_timeout:=10.0
