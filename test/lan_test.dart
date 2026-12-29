import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_chat/lan.dart';

const first = '0123456789abcdef0123456789abcdef';
const second = 'abcdef0123456789abcdef0123456789';

typedef Handler = Future<void> Function(String, Map<String, dynamic>);

// 用两个只监听回环的实例测试真实 UDP、TCP 和接收确认；不向宿主网络广播。
Future<Lan> node(String id, {Handler? handler, void Function(String, String)? found,
    Map<String, String>? trusted, List<int>? seed}) async {
  final lan = Lan(id: id, name: id == first ? '甲' : '乙',
    bindAddress: InternetAddress.loopbackIPv4, discoveryPort: 0,
    trustedFingerprints: trusted, privateKeySeed: seed,
    onPeer: (peer, name, host, online) {
      if (online && host == '127.0.0.1') found?.call(peer, name);
    },
    onMessage: handler ?? (_, __) async {}, onError: (_) {});
  addTearDown(lan.dispose);
  await lan.start();
  return lan;
}

Future<(Lan, Lan)> pair({Handler? a, Handler? b, Map<String, String>? trusted}) async {
  final seenA = Completer<void>();
  final seenB = Completer<void>();
  final left = await node(first, handler: a, trusted: trusted, found: (peer, name) {
    if (peer == second && name == '乙' && !seenB.isCompleted) seenB.complete();
  });
  final right = await node(second, handler: b, found: (peer, name) {
    if (peer == first && name == '甲' && !seenA.isCompleted) seenA.complete();
  });
  left.probe('127.0.0.1', port: right.discoveryPort);
  await Future.wait([seenA.future, seenB.future]).timeout(const Duration(seconds: 6));
  return (left, right);
}

void main() {
  test('相互发现并核验指纹；接收处理完成后才确认，允许回调内反向发送', () async {
    final events = <String>[];
    late Lan receiver;
    final (left, right) = await pair(a: (peer, body) async {
      events.add('$peer:${body['text']}');
    }, b: (peer, body) async {
      events.add('$peer:${body['text']}');
      await receiver.send(peer, {'text': '收到'});
      events.add('处理完毕');
    });
    receiver = right;
    expect(left.fingerprint(second), matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(left.fingerprint(second), right.fingerprint(second));
    await left.send(second, {'text': '你好😀'}).timeout(const Duration(seconds: 10));
    expect(events, ['$first:你好😀', '$second:收到', '处理完毕']);
  });

  test('应用明确拒收后不重试，不向发送端泄露异常内容', () async {
    var calls = 0;
    final (left, _) = await pair(b: (_, __) async {
      calls++;
      throw StateError('不应传输的内部信息');
    });
    await expectLater(left.send(second, {'text': '演示'}),
        throwsA(predicate((e) => !e.toString().contains('内部信息'))));
    expect(calls, 1);
  });

  test('分段媒体消息原样到达，不受 TCP 分片影响', () async {
    final data = base64Encode(Uint8List.fromList(List.generate(250000, (i) => i % 251)));
    String? received;
    final (left, _) = await pair(b: (_, body) async { received = body['data'] as String; });
    await left.send(second, {'kind': 'voice', 'data': data});
    expect(received, data);
  });

  test('信任指纹变化立即拒绝投递，关闭后拒绝使用', () async {
    final pins = <String, String>{};
    var deliveries = 0;
    final (left, _) = await pair(trusted: pins, b: (_, __) async { deliveries++; });
    pins[second] = '0' * 64;
    await expectLater(left.send(second, {'text': '不会发送'}), throwsA(isA<Exception>()));
    expect(deliveries, 0);
    left.dispose();
    await expectLater(left.send(second, {}), throwsA(isA<Exception>()));
  });

  test('未配对时拒绝大包，完成同意后无需重启即可发送', () async {
    final pins = <String, String>{};
    var deliveries = 0;
    final (left, right) = await pair(trusted: pins, b: (_, __) async { deliveries++; });
    final body = {'data': 'x' * (128 * 1024)};
    await expectLater(left.send(second, body), throwsA(isA<SocketException>()));
    expect(deliveries, 0);
    pins[second] = right.fingerprint(second)!;
    await left.send(second, body);
    expect(deliveries, 1);
  });

  test('加载同一私钥种子时设备指纹稳定', () async {
    final seed = List.generate(32, (index) => index);
    final before = await node(first, seed: seed);
    final fingerprint = before.fingerprint(first);
    before.dispose();
    final after = await node(first, seed: seed);
    expect(fingerprint, isNotNull);
    expect(after.fingerprint(first), fingerprint);
  });
}
