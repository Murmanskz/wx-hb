import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_chat/history.dart';
import 'package:lan_chat/session.dart';
import 'package:lan_chat/packet_form.dart';

void main() {
  test('两个真实回环会话：双向确认、待发补送、红包回执、重复投递', () async {
    final a = Session(History.memory()..name = '甲');
    final b = Session(History.memory()..name = '乙');
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    Future<void> until(Session s, bool Function() done) async {
      if (done()) return;
      final signal = Completer<void>();
      void check() { if (done() && !signal.isCompleted) signal.complete(); }
      s.addListener(check);
      try { await signal.future.timeout(const Duration(seconds: 8)); }
      finally { s.removeListener(check); }
    }
    for (final session in [a,b]) {
      await session.start(bindAddress:InternetAddress.loopbackIPv4,discoveryPort:0);
      expect(session.ready,isTrue);
    }
    a.lan!.probe('127.0.0.1',port:b.lan!.discoveryPort);
    await until(a,()=>a.history.chats.isNotEmpty);
    await until(b,()=>b.history.chats.isNotEmpty);
    final toB = a.history.chats[b.history.id]!;
    final toA = b.history.chats[a.history.id]!;
    await a.approve(toB,b.lan!.fingerprint(b.history.id)!);
    expect(toA.requested,isTrue);
    expect(toB.connected,isFalse);
    final message = Message.envelope(Packet(cents:88,mine:true));
    a.post(toB,message);
    await b.approve(toA,a.lan!.fingerprint(a.history.id)!);
    await until(b,()=>toA.messages.isNotEmpty);
    await until(a,()=>!message.pending);
    await a.lan!.send(toB.id,{'type':'message',...await message.wire()});
    expect(toA.messages.length,1);
    b.claim(toA,toA.messages.single);
    await until(a,()=>message.packet!.claimed);
    await until(b,()=>!toA.messages.single.pending);
    expect(toB.messages.single.packet!.amount,'0.88');

    // 模拟锁屏后旧套接字已失效，双方的在线缓存都不再可靠。
    final old = a.lan!;
    final pin = old.fingerprint(a.history.id);
    a.background();
    old.dispose();
    toB.online = toB.connected = false;
    toA.online = toA.connected = false;
    final queued = Message('锁屏时待发',mine:true);
    a.post(toB,queued);
    await Future.wait([a.resume(),a.resume()]);
    expect(a.lan, isNot(same(old)));
    expect(a.lan!.fingerprint(a.history.id),pin);
    await until(a,()=>toB.connected && !queued.pending);
    await until(b,()=>toA.connected && toA.messages.length == 2);
    expect(toA.messages.last.text,'锁屏时待发');
    final reply = Message('已恢复',mine:true);
    b.post(toA,reply);
    await until(b,()=>!reply.pending);
    expect(toB.messages.last.text,'已恢复');
    expect(toA.messages.where((m)=>m.id==queued.id).length,1);
  });

  test('短暂失焦不重建，恢复后重绑，退出后不重新启动', () async {
    final session = Session(History.memory());
    await session.start(bindAddress:InternetAddress.loopbackIPv4,discoveryPort:0);
    final first = session.lan;
    await session.resume();
    expect(session.lan,same(first));
    session.background();
    await session.resume();
    expect(session.ready,isTrue);
    expect(session.lan,isNot(same(first)));
    session.dispose();
    await session.resume();
    expect(session.lan,isNull);
  });

  test('双方同意前拒收，重发只保留一条，领取回执只更新原红包', () async {
    final a = Session(History.memory());
    final b = Session(History.memory());
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    final peer = a.history.id;
    final chat = b.history.chats[peer] = Conversation(peer, '甲');
    final message = Message.envelope(Packet(cents: 66, mine: true));
    final frame = {'type': 'message', ...await message.wire()};
    await expectLater(b.receive(peer, frame), throwsStateError);
    chat.approved = true;
    chat.connected = true;
    await b.receive(peer, frame);
    await b.receive(peer, frame);
    expect(chat.unread, 1);
    expect(chat.messages.single.packet!.mine, isFalse);
    final back = a.history.chats[b.history.id] = Conversation(b.history.id, '乙')
      ..approved = true ..connected = true ..messages.add(message);
    await a.receive(back.id, {'type':'receipt','id':message.id});
    expect(message.packet!.claimed, isTrue);
    await expectLater(b.receive(peer, {'type':'receipt','id':message.id}),throwsStateError);
  });

  test('离线消息入队，不把失败当作送达；演示消息不入发送队列', () async {
    final s = Session(History.memory());
    addTearDown(s.dispose);
    final chat = Conversation(newId(), '测试')..approved = true;
    s.history.chats[chat.id] = chat;
    s.post(chat, Message('等等', mine:true));
    expect(chat.messages.single.pending, isTrue);
    s.post(s.demo,Message('本机', mine:true));
    expect(s.demo.messages.last.pending, isFalse);
  });
}
