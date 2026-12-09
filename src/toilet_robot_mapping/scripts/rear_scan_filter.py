#!/usr/bin/env python3
"""Invalidate LiDAR beams within 60 degrees of the vehicle's rear axis."""

import math

import rclpy
from rclpy.node import Node
from rclpy.qos import qos_profile_sensor_data
from rclpy.time import Time
from sensor_msgs.msg import LaserScan
from tf2_ros import Buffer, TransformException, TransformListener


class RearScanFilter(Node):
    def __init__(self):
        super().__init__('rear_scan_filter')
        self.tf_buffer = Buffer()
        self.tf_listener = TransformListener(self.tf_buffer, self)
        self.filtered_scan = self.create_publisher(LaserScan, '/scan', 5)
        self.raw_scan = self.create_subscription(
            LaserScan, '/scan_raw', self.filter_scan, qos_profile_sensor_data,
        )

    def filter_scan(self, scan):
        try:
            # The mounting orientation is fixed. Only rotate each beam's direction.
            rotation = self.tf_buffer.lookup_transform(
                'base_link', scan.header.frame_id, Time(),
            ).transform.rotation
        except TransformException as error:
            self.get_logger().warning(
                f'Waiting for base_link -> {scan.header.frame_id}: {error}',
                throttle_duration_sec=5.0,
            )
            return

        # First two rows of the rotation matrix; a scan beam has z = 0.
        x_from_x = 1.0 - 2.0 * (rotation.y**2 + rotation.z**2)
        x_from_y = 2.0 * (rotation.x * rotation.y - rotation.w * rotation.z)
        y_from_x = 2.0 * (rotation.x * rotation.y + rotation.w * rotation.z)
        y_from_y = 1.0 - 2.0 * (rotation.x**2 + rotation.z**2)

        for index in range(len(scan.ranges)):
            angle = scan.angle_min + index * scan.angle_increment
            cos_angle, sin_angle = math.cos(angle), math.sin(angle)
            x = x_from_x * cos_angle + x_from_y * sin_angle
            y = y_from_x * cos_angle + y_from_y * sin_angle
            horizontal_length = math.hypot(x, y)
            # cos(120°) = -0.5. Allow for float32 scan angles at the boundary.
            if horizontal_length > 1e-9 and x <= (-0.5 + 1e-6) * horizontal_length:
                scan.ranges[index] = math.nan

        self.filtered_scan.publish(scan)


def main():
    rclpy.init()
    node = RearScanFilter()
    try:
        rclpy.spin(node)
    except (KeyboardInterrupt, rclpy.executors.ExternalShutdownException):
        pass
    finally:
        node.destroy_node()
        rclpy.try_shutdown()


if __name__ == '__main__':
    main()
