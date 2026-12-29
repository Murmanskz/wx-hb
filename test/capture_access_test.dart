import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:lan_chat/capture_access.dart';

void main() {
  test('空闲队列立即查询，异常后下一次查询不会被阻塞', () async {
    var reads = 0;
    final access = CaptureAccess(read: (_) async {
      if (++reads == 1) throw StateError('首次查询失败');
      return PermissionStatus.granted;
    }, request: (_) async => fail('不应重复申请'));
    final first = access.ensure(Permission.microphone);
    expect(reads, 1);
    await expectLater(first, throwsStateError);
    final next = access.ensure(Permission.camera);
    expect(reads, 2);
    expect(await next, isTrue);
  });

  test('已授权时不再弹窗，撤销后不能复用上次结果', () async {
    var status = PermissionStatus.granted;
    final access = CaptureAccess(read: (_) async => status,
      request: (_) async => fail('不应请求权限'));
    expect(await access.ensure(Permission.microphone), isTrue);
    status = PermissionStatus.denied;
    expect(await access.ensure(Permission.microphone, ask: false), isFalse);
  });

  test('系统状态延迟更新时复查，申请返回不作为最终结果', () async {
    var readings = 0;
    var requests = 0;
    final access = CaptureAccess(read: (_) async => ++readings < 3
        ? PermissionStatus.denied : PermissionStatus.granted,
      request: (_) async { requests++; return PermissionStatus.denied; });
    expect(await access.ensure(Permission.camera), isTrue);
    expect(requests, 1);
  });

  test('系统仍拒绝时不启动采集，多个请求串行处理', () async {
    var active = 0;
    var maximum = 0;
    final access = CaptureAccess(read: (_) async => PermissionStatus.denied,
      request: (_) async {
        active++;
        if (active > maximum) maximum = active;
        await Future<void>.delayed(Duration.zero);
        active--;
        return PermissionStatus.granted;
      });
    expect(await Future.wait([access.ensure(Permission.camera),access.ensure(Permission.microphone)]),
        [false,false]);
    expect(maximum, 1);
  });
}
