import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';

/// Snapshot of the Android DNS filter, as reported by the service.
@immutable
class BlockerStatus {
  const BlockerStatus({
    required this.running,
    required this.blocked,
    required this.allowed,
    required this.permission,
    required this.autoStart,
    required this.upstream,
    this.error,
  });

  const BlockerStatus.idle()
      : running = false,
        blocked = 0,
        allowed = 0,
        permission = false,
        autoStart = false,
        upstream = '1.1.1.1',
        error = null;

  final bool running;
  final int blocked;
  final int allowed;
  final bool permission;
  final bool autoStart;
  final String upstream;
  final String? error;

  factory BlockerStatus.fromMap(Map<Object?, Object?> map) {
    int asInt(Object? v) => v is int ? v : (v is num ? v.toInt() : 0);
    return BlockerStatus(
      running: map['running'] == true,
      blocked: asInt(map['blocked']),
      allowed: asInt(map['allowed']),
      permission: map['permission'] == true,
      autoStart: map['autoStart'] == true,
      upstream: map['upstream'] as String? ?? '1.1.1.1',
      error: map['error'] as String?,
    );
  }
}

/// Bridge to the Kotlin local-VPN blocker.
///
/// iOS has no equivalent channel: Safari filtering there runs in the content
/// blocker extension, so every call is a no-op that reports "unsupported".
class BlockerBridge {
  BlockerBridge({MethodChannel? channel}) : _channel = channel ?? _defaultChannel;

  static const MethodChannel _defaultChannel = MethodChannel('focusshield/blocker');

  final MethodChannel _channel;

  bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<BlockerStatus> status() async {
    if (!isSupported) return const BlockerStatus.idle();
    final map = await _channel.invokeMapMethod<String, Object?>('status');
    return map == null ? const BlockerStatus.idle() : BlockerStatus.fromMap(map);
  }

  /// Returns true when the system VPN consent dialog was shown.
  Future<bool> requestPermission() async {
    if (!isSupported) return false;
    final shown = await _channel.invokeMethod<bool>('requestPermission');
    return shown ?? false;
  }

  /// Returns 'started', 'needs_permission' or 'error:<message>'.
  Future<String> start() async {
    if (!isSupported) return 'unsupported';
    final result = await _channel.invokeMethod<String>('start');
    return result ?? 'error:no_result';
  }

  Future<void> stop() async {
    if (!isSupported) return;
    await _channel.invokeMethod<bool>('stop');
  }

  Future<void> setUpstream(String host) async {
    if (!isSupported) return;
    await _channel.invokeMethod<bool>('setUpstream', {'host': host});
  }

  Future<void> setAutoStart(bool enabled) async {
    if (!isSupported) return;
    await _channel.invokeMethod<bool>('setAutoStart', {'enabled': enabled});
  }

  /// Pushes the current list to the native sinkhole.
  Future<void> syncBlocklist(List<String> hosts) async {
    if (!isSupported) return;
    await _channel.invokeMethod<bool>('syncBlocklist', {'hosts': hosts});
  }

  Future<void> syncRules(List<CustomRule> rules) async {
    if (!isSupported) return;
    await _channel.invokeMethod<bool>('setCustomRules', {
      'allow': rules.where((r) => r.allow).map((r) => r.host).toList(),
      'block': rules.where((r) => !r.allow).map((r) => r.host).toList(),
    });
  }
}
