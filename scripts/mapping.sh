#!/usr/bin/env bash
set -e

usage() {
  cat <<'HELP'
使い方
  ./scripts/mapping.sh /dev/serial/by-id/RPLIDAR_DEVICE X Y Z ROLL PITCH YAW
  ./scripts/mapping.sh session stationary PORT X Y Z ROLL PITCH YAW
  ./scripts/mapping.sh start RPLIDARのデバイスパス
  ./scripts/mapping.sh save

ポートから始めると、取り付けTF、RF2O、マッピング、RViz2を1端末で起動します。
stationary はLiDARを固定して行う切り分け用です。
Enterで地図を保存し、qを入力してEnterで終了します。
ログと地図は起動ごとに mapping_sessions/ の日時付きフォルダにまとまります。
座標はm、角度はradです。画面がない場合は MAPPING_USE_RVIZ=false を指定できます。

start はRF2OとRViz2を起動します。Jetsonのデスクトップ端末で実行し、
実測した base_link → laser のTFを先に配信してください。
save は別端末から実行します。地図はワークスペース直下に保存します。
HELP
}

check_port() {
  if [[ ! -c "$1" || ! -r "$1" || ! -w "$1" ]]; then
    printf 'RPLIDARのポートを読み書きできません。 %s\n' "$1" >&2
    exit 1
  fi
}

if [[ "${1:-}" == /dev/* ]]; then
  set -- session rf2o "$@"
fi

case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
  session)
    if [[ $# -ne 9 || ( "$2" != stationary && "$2" != rf2o ) || ! -t 0 ]]; then
      usage >&2
      exit 2
    fi
    for value in "${@:4}"; do
      if [[ ! "$value" =~ ^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?$ ]]; then
        printf '取り付け位置・角度は数値で指定してください。 %s\n' "$value" >&2
        exit 2
      fi
    done
    use_rviz=${MAPPING_USE_RVIZ:-true}
    if [[ "$use_rviz" != true && "$use_rviz" != false ]]; then
      printf 'MAPPING_USE_RVIZ は true または false を指定してください。\n' >&2
      exit 2
    fi
    check_port "$3"
    ;;
  start)
    if [[ $# -ne 2 ]]; then usage >&2; exit 2; fi
    check_port "$2"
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

require_packages() {
  for package in "$@"; do
    if ! ros2 pkg prefix "$package" >/dev/null 2>&1; then
      printf 'ROS 2パッケージが見つかりません。 %s\n' "$package" >&2
      return 1
    fi
  done
}

save_map() (
  set -o pipefail
  local map_dir
  if [[ $# -gt 0 ]]; then
    map_dir=$1
    mkdir -- "$map_dir" || return
  else
    map_dir=$(mktemp -d "$workspace/rplidar_map_XXXXXX") || return
  fi
  printf '地図の保存先 %s\n' "$map_dir"
  ros2 run nav2_map_server map_saver_cli -t /map -f "$map_dir/map" --fmt pgm \
    --ros-args -p map_subscribe_transient_local:=true -p save_map_timeout:=10.0 \
    2>&1 | tee "$map_dir/save.log"
)

if [[ "$1" == start ]]; then
  require_packages toilet_robot_mapping sllidar_ros2 rf2o_laser_odometry rviz2
  exec ros2 launch toilet_robot_mapping mapping.launch.py \
    odometry_source:=rf2o "serial_port:=$2" use_rviz:=true
fi
if [[ "$1" == save ]]; then
  save_map
  exit
fi

require_packages toilet_robot_mapping sllidar_ros2 slam_toolbox nav2_map_server tf2_ros tf2_ros_py
if [[ "$use_rviz" == true ]]; then require_packages rviz2; fi
if [[ "$2" == rf2o ]]; then require_packages rf2o_laser_odometry; fi

mkdir -p "$workspace/mapping_sessions"
session_timestamp=$(date '+%Y-%m-%d_%H-%M-%S')
session_dir=$(mktemp -d "$workspace/mapping_sessions/${session_timestamp}_XXXXXX")
export ROS_LOG_DIR="$session_dir/ros"
mkdir -p "$ROS_LOG_DIR" "$session_dir/maps"
printf '今回のログと地図の保存先 %s\n' "$session_dir"
pids=()
cleanup() {
  local pid
  for pid in "${pids[@]}"; do kill -TERM -- "-$pid" 2>/dev/null || true; done
  for pid in "${pids[@]}"; do wait "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

setsid ros2 run tf2_ros static_transform_publisher \
  --frame-id base_link --child-frame-id laser \
  --x "$4" --y "$5" --z "$6" --roll "$7" --pitch "$8" --yaw "$9" \
  >"$session_dir/laser_tf.log" 2>&1 &
pids+=("$!")

odometry_source=rf2o
if [[ "$2" == stationary ]]; then
  odometry_source=external
  setsid ros2 run tf2_ros static_transform_publisher --frame-id odom --child-frame-id base_link \
    >"$session_dir/odom_tf.log" 2>&1 &
  pids+=("$!")
fi

# RF2O reads the mounting transform on the first scan.
if ! python3 - "$2" >"$session_dir/tf_check.log" 2>&1 <<'PYTHON'
import sys
import time

import rclpy
from rclpy.time import Time
from tf2_ros import Buffer, TransformListener

rclpy.init()
node = rclpy.create_node('mapping_session_tf_check')
buffer = Buffer()
listener = TransformListener(buffer, node)
frames = [('base_link', 'laser')]
if sys.argv[1] == 'stationary':
    frames.append(('odom', 'base_link'))

try:
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        rclpy.spin_once(node, timeout_sec=0.2)
        if all(buffer.can_transform(parent, child, Time()) for parent, child in frames):
            break
    else:
        sys.exit('TFを受信できません。ログを確認してください。')
finally:
    listener.unregister()
    node.destroy_node()
    rclpy.shutdown()
PYTHON
then
  cat "$session_dir/tf_check.log" >&2
  exit 1
fi

setsid ros2 launch toilet_robot_mapping mapping.launch.py \
  "odometry_source:=$odometry_source" "serial_port:=$3" "use_rviz:=$use_rviz" \
  >"$session_dir/mapping.log" 2>&1 &
mapping_pid=$!
pids+=("$mapping_pid")

printf 'Enterで地図保存、qを入力してEnterで終了します。\n'
map_number=0
while true; do
  if ! kill -0 "$mapping_pid" 2>/dev/null; then
    printf 'マッピングが終了しました。 %s/mapping.log\n' "$session_dir" >&2
    wait "$mapping_pid"
    exit
  fi
  if IFS= read -r -t 1 action; then
    case "$action" in
      '')
        ((++map_number))
        printf -v map_dir '%s/maps/map_%02d' "$session_dir" "$map_number"
        save_map "$map_dir" ||
          printf '保存に失敗しました。地図の配信を確認して再試行してください。\n' >&2
        ;;
      q|Q) break ;;
      *) printf 'Enterで保存、qを入力してEnterで終了します。\n' ;;
    esac
  else
    read_status=$?
    if (( read_status <= 128 )); then break; fi
  fi
done
