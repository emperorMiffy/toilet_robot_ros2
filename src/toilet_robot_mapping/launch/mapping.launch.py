from launch import LaunchDescription
from launch.actions import DeclareLaunchArgument, IncludeLaunchDescription
from launch.conditions import IfCondition
from launch.launch_description_sources import PythonLaunchDescriptionSource
from launch.substitutions import (
    AndSubstitution, EqualsSubstitution, IfElseSubstitution, LaunchConfiguration, NotSubstitution,
    PathJoinSubstitution,
)
from launch_ros.actions import Node
from launch_ros.parameter_descriptions import ParameterValue
from launch_ros.substitutions import FindPackageShare


def generate_launch_description():
    use_sim_time = LaunchConfiguration('use_sim_time')
    odometry_source = LaunchConfiguration('odometry_source')
    start_driver = AndSubstitution(LaunchConfiguration('start_lidar'), NotSubstitution(use_sim_time))
    mask_rear = LaunchConfiguration('mask_rear')
    return LaunchDescription([
        DeclareLaunchArgument(
            'start_lidar', default_value='true', choices=['true', 'false'],
            description='Start the RPLIDAR A1 driver or use an external scan publisher.',
        ),
        DeclareLaunchArgument(
            'use_sim_time', default_value='false', choices=['true', 'false'],
            description='Use /clock for SLAM and suppress the physical LiDAR driver.',
        ),
        DeclareLaunchArgument(
            'odometry_source', default_value='external', choices=['external', 'rf2o'],
            description='Use existing odom TF or estimate odometry from /scan using RF2O.',
        ),
        DeclareLaunchArgument(
            'use_rviz', default_value='false', choices=['true', 'false'],
            description='Show the live occupancy grid and laser scan in RViz2.',
        ),
        DeclareLaunchArgument(
            'mask_rear', default_value=start_driver, choices=['true', 'false'],
            description='Mask the rear 120 degrees in /scan_raw and publish /scan.',
        ),
        DeclareLaunchArgument('serial_port', default_value='/dev/ttyUSB0'),
        DeclareLaunchArgument(
            'slam_params_file',
            default_value=PathJoinSubstitution([
                FindPackageShare('toilet_robot_mapping'), 'config', 'slam.yaml',
            ]),
        ),
        Node(
            condition=IfCondition(start_driver),
            package='sllidar_ros2',
            executable='sllidar_node',
            name='sllidar_node',
            output='screen',
            remappings=[('scan', IfElseSubstitution(mask_rear, '/scan_raw', '/scan'))],
            parameters=[{
                'channel_type': 'serial',
                'serial_port': ParameterValue(
                    LaunchConfiguration('serial_port'), value_type=str,
                ),
                'serial_baudrate': 115200,
                'frame_id': 'laser',
                'inverted': False,
                'angle_compensate': True,
            }],
        ),
        Node(
            condition=IfCondition(mask_rear),
            package='toilet_robot_mapping',
            executable='rear_scan_filter.py',
            output='screen',
            parameters=[{'use_sim_time': ParameterValue(use_sim_time, value_type=bool)}],
        ),
        Node(
            condition=IfCondition(EqualsSubstitution(odometry_source, 'rf2o')),
            package='rf2o_laser_odometry',
            executable='rf2o_laser_odometry_node',
            name='rf2o_laser_odometry',
            output='screen',
            parameters=[{
                'use_sim_time': ParameterValue(use_sim_time, value_type=bool),
                'laser_scan_topic': '/scan',
                'odom_topic': '/odom_rf2o',
                'odom_frame_id': 'odom',
                'base_frame_id': 'base_link',
                'publish_tf': True,
                'init_pose_from_topic': '',
                'freq': 10.0,
            }],
        ),
        IncludeLaunchDescription(
            PythonLaunchDescriptionSource(PathJoinSubstitution([
                FindPackageShare('slam_toolbox'), 'launch', 'online_async_launch.py',
            ])),
            launch_arguments={
                'use_sim_time': use_sim_time,
                'slam_params_file': LaunchConfiguration('slam_params_file'),
            }.items(),
        ),
        Node(
            condition=IfCondition(LaunchConfiguration('use_rviz')),
            package='rviz2',
            executable='rviz2',
            name='mapping_rviz',
            arguments=['-d', PathJoinSubstitution([
                FindPackageShare('toilet_robot_mapping'), 'config', 'mapping.rviz',
            ])],
            parameters=[{'use_sim_time': ParameterValue(use_sim_time, value_type=bool)}],
            output='screen',
        ),
    ])
