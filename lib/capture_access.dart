import 'dart:async';
import 'dart:io';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

typedef _Check = Future<PermissionStatus> Function(Permission permission);

/// 所有采集入口共用一个申请队列。每次都查系统，不缓存历史授权。
class CaptureAccess {
  CaptureAccess({required this.read, required this.request});
  final _Check read;
  final _Check request;
  Future<void>? _tail;

  Future<bool> ensure(Permission permission, {bool ask = true}) async {
    // 空闲时不保留已完成的 Future，避免下一次查询沿用旧的异步执行环境。
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    try {
      if (previous != null) await previous;
      return await _check(permission, ask);
    } finally {
      if (identical(_tail, done.future)) _tail = null;
      done.complete();
    }
  }

  Future<bool> _check(Permission permission, bool ask) async {
    Future<PermissionStatus> status() => read(permission).timeout(const Duration(seconds: 3));
    final initial = await status();
    if (initial.isGranted) return true;
    if (!ask || initial.isPermanentlyDenied || initial.isRestricted) return false;
    // 申请回调可能先于授权状态更新返回，最终以操作系统查询结果为准。
    try {
      await request(permission).timeout(const Duration(seconds: 30));
    } catch (_) {
      if ((await status()).isGranted) return true;
      rethrow;
    }
    for (final ms in [0, 120, 300]) {
      if (ms > 0) await Future<void>.delayed(Duration(milliseconds: ms));
      if ((await status()).isGranted) return true;
    }
    return false;
  }
}

Future<PermissionStatus> _readSystemStatus(Permission permission) async {
  if (Platform.operatingSystem == 'ohos' && permission == Permission.microphone) {
    // record_ohos 在 request:false 时直接调用系统 checkAccessToken，不打开麦克风。
    final recorder = AudioRecorder();
    try {
      if (await recorder.hasPermission(request: false)) return PermissionStatus.granted;
    } catch (_) {
      // 录音插件不可用时仍通过系统权限插件查询，不推定已获准。
    } finally {
      await recorder.dispose();
    }
  }
  return permission.status;
}

final captureAccess = CaptureAccess(
  read: _readSystemStatus,
  request: (permission) => permission.request(),
);
