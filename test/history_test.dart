import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_chat/history.dart';
import 'package:lan_chat/packet_form.dart';

void main() {
  test('馆藏封面均有本地图片，跨端消息只传稳定标识', () async {
    final history = History.memory();
    for (final id in ['dragon','egret','goldfish','peacock','sakura','wave','harvest','sunflower']) {
      final cover = Cover.values.byName(id);
      expect(await File('assets/covers/$id.webp').length(), greaterThan(1024));
      final data = await Message.envelope(Packet(cents: 88,cover: cover,mine:true)).wire();
      expect(data.containsKey('art'),isFalse);
      expect((await history.decodeIncoming(data)).packet!.cover,cover);
    }
  });

  test('自制封面随红包同步，缺失或非图片的内容应拒绝', () async {
    final bytes = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    final msg = Message.envelope(Packet(cents: 18,cover: Cover.custom,customArt:bytes,mine:true));
    final data = await msg.wire();
    final history = History.memory();
    final received = await history.decodeIncoming(data);
    expect(received.packet!.customArt,bytes);
    expect(received.packet!.cover,Cover.custom);
    await expectLater(history.decodeIncoming({...data,'art':'AQID'}),throwsFormatException);
  });

  test('关闭后恢复设备、草稿、已领取红包和待重发消息', () async {
    final dir = await Directory.systemTemp.createTemp('lan-history-');
    addTearDown(() => dir.delete(recursive: true));
    final store = await History.open(dir);
    store.name = '林间';
    final chat = Conversation('abcd', '邻居')..approved = true..draft = '到家了'
      ..host = '192.168.1.20'..online = true..connected = true;
    store.chats[chat.id] = chat;
    final packet = Packet(cents: 56, cover: Cover.stars)..received = DateTime.now();
    chat.messages.add(Message.envelope(packet)..pending = true);
    await store.save();
    final again = await History.open(dir);
    expect(again.id, store.id);
    expect(again.name, '林间');
    final restored = again.chats['abcd']!;
    expect(restored.online, isFalse);
    expect(restored.connected, isFalse);
    expect(restored.host, '192.168.1.20');
    expect(restored.draft, '到家了');
    expect(restored.messages.single.packet!.amount, '0.56');
    expect(restored.messages.single.packet!.claimed, isTrue);
    expect(restored.messages.single.pending, isTrue);
  });

  test('消息只信任本机确定的方向，不接受远端文件路径或收款状态', () async {
    final store = History.memory();
    final data = Message.envelope(Packet(cents: 123, mine: true, cover: Cover.spring)).toJson();
    final item = await store.decodeIncoming({...data,'received': 1, 'path': '/tmp/bad'});
    expect(item.mine, isFalse);
    expect(item.packet!.claimed, isFalse);
    expect(item.path, isNull);
    expect(item.packet!.cover, Cover.spring);
    await expectLater(store.decodeIncoming({...data,'cents': 0}), throwsFormatException);
    await expectLater(store.decodeIncoming({...data,'id':'../bad'}), throwsFormatException);
  });

  test('附件保存到本机目录，重发不传输本地路径', () async {
    final dir = await Directory.systemTemp.createTemp('lan-media-');
    addTearDown(() => dir.delete(recursive: true));
    final store = await History.open(dir);
    final bytes = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    final data = {'id': newId(), 'kind':'image', 'ext':'png', 'data':base64Encode(bytes)};
    final message = await store.decodeIncoming(data);
    expect(await File(message.path!).readAsBytes(), bytes);
    final wire = await message.wire();
    expect(wire.containsKey('path'), isFalse);
    expect(wire['data'], data['data']);
    await expectLater(store.decodeIncoming({...data,'ext':'../png'}), throwsFormatException);
  });
}
