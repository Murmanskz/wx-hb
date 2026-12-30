import 'dart:async';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:lan_chat/capture_access.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_chat/calls.dart';
import 'package:lan_chat/call_candidates.dart';

void main() {
  test('候选地址等待描述就绪，按序投递，单条失败不影响后续地址', () async {
    final sent = <int>[];
    var active = 0;
    var peak = 0;
    final queue = CallCandidates<int>((value) async {
      active++;
      if (active > peak) peak = active;
      await Future<void>.delayed(Duration.zero);
      active--;
      if (value == 3) throw StateError('单条路径不可用');
      sent.add(value);
    });
    for (var i = 0; i < 12; i++) { queue.add(i); }
    expect(sent, isEmpty);
    queue.ready();
    queue.add(12);
    await queue.drained;
    expect(sent, [0,1,2,4,5,6,7,8,9,10,11,12]);
    expect(peak,1);
    expect(queue.failed,1);
  });

  test('挂断时丢弃未处理的候选地址，关闭后不再接收', () async {
    final sent = <int>[];
    final gate = Completer<void>();
    final queue = CallCandidates<int>((value) async { sent.add(value); await gate.future; });
    queue.ready();
    queue.add(1);
    queue.add(2);
    await Future<void>.delayed(Duration.zero);
    queue.close();
    gate.complete();
    queue.add(3);
    await queue.drained;
    expect(sent,[1]);
  });

  late Calls calls;
  late List<Map<String, dynamic>> sent;

  Future<void> start(WidgetTester t, {CaptureAccess? access}) async {
    sent = [];
    final key = GlobalKey<NavigatorState>();
    calls = Calls(
      access: access ?? CaptureAccess(read: (_) async => PermissionStatus.granted,
          request: (_) async => fail('已授权时不能再次申请')),
      navigator: key,
      send: (peer, data) async => sent.add({'peer': peer, ...data}),
      nameOf: (peer) => '联系人$peer',
    );
    addTearDown(calls.dispose);
    await t.pumpWidget(MaterialApp(
      navigatorKey: key,
      home: const Scaffold(body: Text('会话')),
    ));
  }

  const invite = {'op': 'invite', 'id': 'abc', 'video': true};

  testWidgets('接听后对方音轨初始化失败，在主叫端保留具体阶段', (t) async {
    await start(t);
    await calls.dial('乙', video:false);
    await t.pumpAndSettle();
    await calls.receive('乙', {'op':'end','id':sent.single['id'],'failed':true,'stage':'audio'});
    await t.pumpAndSettle();
    expect(find.text('对端失败：启动通话麦克风'),findsOneWidget);
    expect(find.text('复制诊断'),findsOneWidget);
    expect(calls.busy,isFalse);
  });

  testWidgets('远端建立连接失败与普通挂断分开提示', (t) async {
    await start(t);
    await calls.dial('乙',video:true);
    await t.pumpAndSettle();
    await calls.receive('乙',{'op':'end','id':sent.single['id'],'failed':true});
    await t.pumpAndSettle();
    expect(find.text('对端连接失败，请查看对端诊断'),findsOneWidget);
    expect(find.text('复制诊断'),findsOneWidget);
    expect(calls.busy,isFalse);
  });

  testWidgets('主叫先确认授权，审批中不发送邀请，拒绝相机不呼出', (t) async {
    final decision = Completer<PermissionStatus>();
    await start(t, access: CaptureAccess(read: (permission) async {
      if (permission == Permission.camera) return decision.future;
      return PermissionStatus.granted;
    }, request: (_) async => fail('不重复申请')));
    final pending = calls.dial('乙', video: true);
    await t.pump();
    expect(sent, isEmpty);
    decision.complete(PermissionStatus.permanentlyDenied);
    await pending;
    await t.pumpAndSettle();
    expect(sent, isEmpty);
    expect(calls.busy, isFalse);
    expect(find.text('未授予相机权限'), findsOneWidget);
  });

  testWidgets('收到接听后立即确认信令，不等待主叫设备初始化', (t) async {
    final status = Completer<PermissionStatus>();
    var reads = 0;
    await start(t, access: CaptureAccess(read: (_) async {
      if (++reads == 1) return PermissionStatus.granted;
      return status.future;
    }, request: (_) async => fail('接听后不应二次弹窗')));
    await calls.dial('乙', video:false);
    await t.pumpAndSettle();
    var acknowledged = false;
    final accepted = calls.receive('乙', {'op':'accept','id':sent.first['id']})
        .then((_) => acknowledged = true);
    await t.pump();
    expect(acknowledged, isTrue);
    expect(reads, 2);
    status.complete(PermissionStatus.denied);
    await accepted;
    await t.pumpAndSettle();
    expect(calls.busy,isFalse);
    expect(sent.last['op'],'end');
  });

  testWidgets('来电在接听前不能开启设备、处理对端媒体或自动接受', (t) async {
    await start(t);
    await calls.receive('甲', invite);
    await calls.receive('甲', {'op': 'offer', 'id': 'abc', 'sdp': 'invalid'});
    await t.pumpAndSettle();
    expect(find.text('接听'), findsOneWidget);
    expect(find.text('联系人甲'), findsOneWidget);
    expect(sent, isEmpty);
    await t.tap(find.text('拒绝'));
    await t.pumpAndSettle();
    expect(sent.single, {'peer': '甲', 'id': 'abc', 'op': 'decline'});
    expect(find.text('会话'), findsOneWidget);
  });

  testWidgets('拒绝重复及第三方呼叫；无关挂断不能终止当前会话', (t) async {
    await start(t);
    await calls.receive('甲', invite);
    await calls.receive('甲', invite);
    await calls.receive('乙', invite);
    await calls.receive('乙', {'op': 'end', 'id': 'abc'});
    await calls.receive('甲', {'op': 'end', 'id': 'other'});
    await t.pumpAndSettle();
    expect(sent.single, {'peer': '乙', 'id': 'abc', 'op': 'busy'});
    expect(find.text('联系人甲'), findsOneWidget);
    await calls.receive('甲', {'op': 'end', 'id': 'abc'});
    await t.pumpAndSettle();
    expect(find.text('会话'), findsOneWidget);
    expect(sent.length, 1);
  });

  testWidgets('语音呼叫通过系统返回取消，只通知一次', (t) async {
    await start(t);
    await calls.dial('乙', video: false);
    await t.pumpAndSettle();
    expect(sent.single['video'], isFalse);
    expect(sent.single['op'], 'invite');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(sent.map((item) => item['op']), ['invite', 'end']);
    expect(sent.last['id'], sent.first['id']);
    expect(find.text('会话'), findsOneWidget);
  });

  testWidgets('无人接听超时释放通话，再次拨出不受影响', (t) async {
    await start(t);
    await calls.dial('乙', video: true);
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 46));
    await t.pumpAndSettle();
    expect(find.text('会话'), findsOneWidget);
    expect(find.text('无人接听'), findsOneWidget);
    expect(calls.busy, isFalse);
    expect(sent.last['op'], 'end');
    await calls.dial('甲', video: false);
    await t.pumpAndSettle();
    expect(find.text('联系人甲'), findsOneWidget);
    expect(find.text('无人接听'), findsNothing);
    expect(find.text('挂断').hitTestable(), findsOneWidget);
    await t.tap(find.text('挂断'));
    await t.pumpAndSettle();
    expect(calls.busy, isFalse);
    expect(sent.map((event) => event['op']), ['invite', 'end', 'invite', 'end']);
    expect(sent.last['id'], sent[2]['id']);
    expect(find.text('会话'), findsOneWidget);
  });
}
