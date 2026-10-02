import 'dart:async';

import 'package:flutter/services.dart' show EventChannel;

import '../astronomy/angle_utils.dart';
import '../astronomy/projection.dart';
import '../models/device_orientation.dart';

class OrientationService {
  OrientationService({this.smoothingFactor = 0.18});

  static const _channel = EventChannel('stellarium/orientation');

  final double smoothingFactor;
  DeviceOrientation? _smoothed;

  Stream<DeviceOrientation> get stream => _channel
      .receiveBroadcastStream()
      .map(_decode)
      .where((orientation) => orientation != null)
      .cast<DeviceOrientation>()
      .map(_smooth);

  DeviceOrientation? _decode(dynamic event) {
    if (event is! Map) return null;
    final azimuth = event['azimuth'];
    final altitude = event['altitude'];
    final upEast = event['upEast'];
    final upNorth = event['upNorth'];
    final upZenith = event['upZenith'];
    if (azimuth is! num ||
        altitude is! num ||
        upEast is! num ||
        upNorth is! num ||
        upZenith is! num) {
      return null;
    }

    final azimuthDegrees = normalizeDegrees(azimuth.toDouble());
    final altitudeDegrees = altitude.toDouble().clamp(-90.0, 90.0);
    return DeviceOrientation(
      azimuthDegrees: azimuthDegrees,
      altitudeDegrees: altitudeDegrees,
      // 네이티브는 화면 위쪽 방향만 보내고, 비틀림 각도는 여기서 구한다.
      rollDegrees: viewRollDegrees(
        azimuthDegrees: azimuthDegrees,
        altitudeDegrees: altitudeDegrees,
        screenUpEast: upEast.toDouble(),
        screenUpNorth: upNorth.toDouble(),
        screenUpZenith: upZenith.toDouble(),
      ),
    );
  }

  DeviceOrientation _smooth(DeviceOrientation next) {
    final previous = _smoothed;
    if (previous == null) return _smoothed = next;
    return _smoothed = DeviceOrientation(
      azimuthDegrees: circularLerpDegrees(
        previous.azimuthDegrees,
        next.azimuthDegrees,
        smoothingFactor,
      ),
      altitudeDegrees:
          previous.altitudeDegrees +
          (next.altitudeDegrees - previous.altitudeDegrees) * smoothingFactor,
      rollDegrees:
          previous.rollDegrees +
          normalizeSignedDegrees(next.rollDegrees - previous.rollDegrees) *
              smoothingFactor,
    );
  }

  void reset() => _smoothed = null;
}
