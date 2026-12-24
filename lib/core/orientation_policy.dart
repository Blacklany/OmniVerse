import 'package:flutter/services.dart';

/// Orientation rules: the app is portrait everywhere except the video
/// player, which auto-rotates to landscape and restores portrait on exit.
class OrientationPolicy {
  static const List<DeviceOrientation> portrait = [
    DeviceOrientation.portraitUp,
  ];
  static const List<DeviceOrientation> landscape = [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ];

  static Future<void> lockPortrait() =>
      SystemChrome.setPreferredOrientations(portrait);
  static Future<void> lockLandscape() =>
      SystemChrome.setPreferredOrientations(landscape);
}
