import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract class BackgroundSearchKeepAlive {
  Future<void> start({required String title, required String body});
  Future<void> update({required String title, required String body});
  Future<void> stop();
}

class NoopBackgroundSearchKeepAlive implements BackgroundSearchKeepAlive {
  const NoopBackgroundSearchKeepAlive();

  @override
  Future<void> start({required String title, required String body}) async {}

  @override
  Future<void> update({required String title, required String body}) async {}

  @override
  Future<void> stop() async {}
}

class AndroidBackgroundSearchKeepAlive implements BackgroundSearchKeepAlive {
  const AndroidBackgroundSearchKeepAlive();

  static const _channel = MethodChannel('hangyeol/background_search');

  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<void> start({required String title, required String body}) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<bool>('start', {
        'title': title,
        'body': body,
      });
    } catch (_) {
      // Ignore if host platform/test runner does not register the native channel.
    }
  }

  @override
  Future<void> update({required String title, required String body}) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<bool>('update', {
        'title': title,
        'body': body,
      });
    } catch (_) {}
  }

  @override
  Future<void> stop() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<bool>('stop');
    } catch (_) {}
  }
}
