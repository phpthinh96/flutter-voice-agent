/// Dart wrapper around the native Android `device_control` platform channel.
///
/// Keeps the Kotlin side thin: all parsing and formatting of the node tree
/// happens here so it can be unit-tested without a device.
library;

import 'package:flutter/services.dart';

/// Method channel name shared with the Android plugin.
const String kDeviceControlChannel = 'device_control';

/// Base class for typed errors surfaced by [DeviceControlService].
class DeviceControlException implements Exception {
  /// Machine-readable error code as returned by the platform.
  final String code;

  /// Human-readable detail when the platform provided one.
  final String? message;

  DeviceControlException(this.code, this.message);

  @override
  String toString() =>
      'DeviceControlException($code${message != null ? ': $message' : ''})';
}

/// Raised when the accessibility service is not enabled in system settings.
class AccessibilityNotEnabledException extends DeviceControlException {
  AccessibilityNotEnabledException([String? message])
      : super(DeviceControlService.accessibilityNotEnabledCode, message);
}

/// A single node in the accessibility node tree, mirroring the payload
/// produced by the Kotlin service.
class ScreenNode {
  /// Visible text of the node, empty when the node carries no text.
  final String text;

  /// Whether the node is currently visible on screen.
  final bool isVisible;

  /// X position of the node's bounding box in logical pixels, or null when
  /// the platform did not report bounds.
  final double? x;

  /// Y position of the node's bounding box in logical pixels, or null when
  /// the platform did not report bounds.
  final double? y;

  /// Width of the node's bounding box in logical pixels, or null when the
  /// platform did not report bounds.
  final double? width;

  /// Height of the node's bounding box in logical pixels, or null when the
  /// platform did not report bounds.
  final double? height;

  /// Child nodes of this node.
  final List<ScreenNode> children;

  ScreenNode({
    this.text = '',
    this.isVisible = true,
    this.x,
    this.y,
    this.width,
    this.height,
    List<ScreenNode>? children,
  }) : children = children ?? const [];

  /// Center of the node's bounding box, or null when bounds are missing.
  ({double x, double y})? get center {
    final node = this;
    final x = node.x, y = node.y, width = node.width, height = node.height;
    if (x == null || y == null || width == null || height == null) {
      return null;
    }
    return (x: x + width / 2, y: y + height / 2);
  }

  factory ScreenNode.fromMap(Map<String, Object?> map) {
    return ScreenNode(
      text: map['text'] as String? ?? '',
      isVisible: map['visible'] as bool? ?? true,
      x: (map['x'] as num?)?.toDouble(),
      y: (map['y'] as num?)?.toDouble(),
      width: (map['width'] as num?)?.toDouble(),
      height: (map['height'] as num?)?.toDouble(),
      children: (map['children'] as List<Object?>?)
              ?.map((child) => ScreenNode.fromMap(
                    Map<String, Object?>.from(
                      (child as Map<Object?, Object?>)
                          .cast<Object?, Object?>(),
                    ),
                  ))
              .toList() ??
          const [],
    );
  }
}

/// Depth-first collection of visible, non-empty texts from [nodes].
List<String> collectVisibleTexts(List<ScreenNode> nodes) {
  final result = <String>[];
  void walk(ScreenNode node) {
    if (node.isVisible && node.text.isNotEmpty) result.add(node.text);
    for (final child in node.children) {
      walk(child);
    }
  }

  for (final node in nodes) {
    walk(node);
  }
  return result;
}

/// Typed client of the `device_control` method channel.
class DeviceControlService {
  /// Platform error code reported when the accessibility service is off.
  static const String accessibilityNotEnabledCode =
      'accessibility_not_enabled';

  DeviceControlService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(kDeviceControlChannel);

  final MethodChannel _channel;

  /// Whether the Android service is running and granted.
  Future<bool> isEnabled() async {
    final enabled = await _invoke('isEnabled');
    return enabled == true;
  }

  /// Launches the app identified by [packageName].
  Future<void> launchApp(String packageName) async {
    await _invoke('launchApp', {'packageName': packageName});
  }

  /// Taps the screen at [x], [y] using the accessibility gesture API.
  Future<void> tap(double x, double y) async {
    await _invoke('tap', {'x': x, 'y': y});
  }

  /// Swipes from [x1], [y1] to [x2], [y2].
  Future<void> swipe(double x1, double y1, double x2, double y2) async {
    await _invoke('swipe', {
      'x1': x1,
      'y1': y1,
      'x2': x2,
      'y2': y2,
    });
  }

  /// Types [text] into the currently focused accessibility node.
  Future<void> typeText(String text) async {
    await _invoke('typeText', {'text': text});
  }

  /// Returns the full accessibility node tree of the current screen,
  /// including node bounds, for element targeting.
  Future<List<ScreenNode>> readNodes() async {
    final result = await _invoke('readScreen');
    final map = result is Map
        ? Map<String, Object?>.from(result.cast<Object?, Object?>())
        : const <String, Object?>{};
    final nodes = (map['nodes'] as List<Object?>?)
            ?.whereType<Map<Object?, Object?>>()
            .map((node) => ScreenNode.fromMap(
                  Map<String, Object?>.from(node.cast<Object?, Object?>()),
                ))
            .toList() ??
        const <ScreenNode>[];
    return nodes;
  }

  /// Returns the visible text nodes on the current screen, in reading order.
  Future<List<String>> readScreen() async =>
      collectVisibleTexts(await readNodes());

  Future<Object?> _invoke(String method, [Map<String, Object?>? arguments]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on PlatformException catch (e) {
      switch (e.code) {
        case accessibilityNotEnabledCode:
          throw AccessibilityNotEnabledException(e.message);
        default:
          throw DeviceControlException(e.code, e.message);
      }
    }
  }
}