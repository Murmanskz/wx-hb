import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_chat/calls.dart';

void main() {
  late Calls calls;
  late List<Map<String, dynamic>> sent;

  Future<void> start(WidgetTester t) async {
    sent = [];
    final key = GlobalKey<NavigatorState>();
    calls = Calls(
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
