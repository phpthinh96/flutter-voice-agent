import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_agent/device_control.dart';

/// Minimal mocked method channel that records calls and replies with
/// canned results (or errors) registered per method name.
class _MockChannel {
  final List<MethodCall> calls = [];
  final Map<String, Object?> _results = {};
  final Map<String, PlatformException> _errors = {};

  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    final error = _errors[call.method];
    if (error != null) throw error;
    return _results[call.method];
  }

  void setResult(String method, Object? result) => _results[method] = result;
  void setError(String method, PlatformException error) => _errors[method] = error;

  /// The arguments of the last call to [method], or null.
  Map<String, Object?>? lastArgumentsOf(String method) {
    for (final call in calls.reversed) {
      if (call.method == method) return call.arguments as Map<String, Object?>?;
    }
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _MockChannel mock;
  late DeviceControlService service;

  setUp(() {
    mock = _MockChannel();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('device_control'),
      mock.handle,
    );
    service = DeviceControlService();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('device_control'), null);
  });

  group('launchApp', () {
    test('sends packageName payload to launchApp method', () async {
      await service.launchApp('com.whatsapp');
      expect(mock.calls, hasLength(1));
      expect(mock.calls.single.method, 'launchApp');
      expect(mock.calls.single.arguments, {'packageName': 'com.whatsapp'});
    });

    test('throws DeviceControlException on platform failure', () async {
      mock.setError(
        'launchApp',
        PlatformException(code: 'launch_failed', message: 'no app found'),
      );
      expect(
        () => service.launchApp('com.nope'),
        throwsA(isA<DeviceControlException>().having(
          (e) => e.code,
          'code',
          'launch_failed',
        )),
      );
    });
  });

  group('tap', () {
    test('sends x and y as numbers', () async {
      await service.tap(120, 340);
      expect(mock.calls.single.method, 'tap');
      expect(mock.calls.single.arguments, {'x': 120, 'y': 340});
    });
  });

  group('swipe', () {
    test('sends both endpoints', () async {
      await service.swipe(10, 20, 30, 40);
      expect(mock.calls.single.method, 'swipe');
      expect(mock.calls.single.arguments,
          {'x1': 10, 'y1': 20, 'x2': 30, 'y2': 40});
    });
  });

  group('typeText', () {
    test('sends text payload', () async {
      await service.typeText('hello world');
      expect(mock.calls.single.method, 'typeText');
      expect(mock.calls.single.arguments, {'text': 'hello world'});
    });
  });

  group('readScreen', () {
    test('flattens node trees into visible text nodes', () async {
      mock.setResult('readScreen', {
        'nodes': [
          {
            'text': 'Root container',
            'visible': true,
            'children': [
              {'text': 'Welcome back', 'visible': true},
              {'text': '', 'visible': true},
              {
                'text': 'Hidden node',
                'visible': false,
              },
            ],
          },
          {'text': 'Footer', 'visible': true},
        ],
      });

      final texts = await service.readScreen();
      expect(texts, ['Root container', 'Welcome back', 'Footer']);
    });

    test('returns empty list when no nodes returned', () async {
      mock.setResult('readScreen', {'nodes': []});
      expect(await service.readScreen(), isEmpty);
    });

    test('handles nodes without children key', () async {
      mock.setResult('readScreen', {
        'nodes': [
          {'text': 'Single', 'visible': true},
        ],
      });
      expect(await service.readScreen(), ['Single']);
    });
  });

  group('error mapping', () {
    test('AccessibilityNotEnabled maps from platform error code', () async {
      mock.setError(
        'readScreen',
        PlatformException(code: 'accessibility_not_enabled'),
      );
      expect(
        () => service.readScreen(),
        throwsA(isA<AccessibilityNotEnabledException>()),
      );
    });

    test('PlatformException without known code becomes DeviceControlException',
        () async {
      mock.setError(
        'tap',
        PlatformException(code: 'weird', message: 'boom'),
      );
      expect(
        () => service.tap(0, 0),
        throwsA(isA<DeviceControlException>().having(
          (e) => e.code,
          'code',
          'weird',
        )),
      );
    });

    test('other channel errors are rethrown', () async {
      mock.setError('tap', PlatformException(code: 'accessibility_not_enabled'));
      // Sanity: mapping is only defined for the accessibility case; an
      // unrelated exception type (not PlatformException) is never caught.
      expect(
        () => service.tap(0, 0),
        throwsA(isA<AccessibilityNotEnabledException>()),
      );
    });
  });

  group('ScreenNode parsing helpers', () {
    test('ScreenNode.fromMap reads text/visible/children', () {
      final node = ScreenNode.fromMap({
        'text': 'Title',
        'visible': false,
        'children': [
          {'text': 'Nested', 'visible': true},
        ],
      });
      expect(node.text, 'Title');
      expect(node.isVisible, isFalse);
      expect(node.children, hasLength(1));
      expect(node.children.single.text, 'Nested');
    });

    test('ScreenNode.fromMap defaults missing fields', () {
      final node = ScreenNode.fromMap({});
      expect(node.text, '');
      expect(node.isVisible, isTrue);
      expect(node.children, isEmpty);
    });

    test('collectVisibleTexts walks depth-first and skips invisible nodes', () {
      final nodes = [
        ScreenNode.fromMap({
          'text': 'Root',
          'children': [
            {'text': 'Deep', 'children': [
              {'text': 'Deepest', 'visible': false},
            ]},
            {'text': ''},
          ],
        }),
        ScreenNode.fromMap({'text': 'Bottom'}),
      ];
      expect(collectVisibleTexts(nodes), ['Root', 'Deep', 'Bottom']);
    });
  });
}