import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'calls.dart';
import 'history.dart';
import 'lan.dart';
import 'packet_form.dart';

class Session extends ChangeNotifier {
  Session(this.history) {
    calls = Calls(navigator: navigator, nameOf: (id) => history.chats[id]?.name ?? '未知设备',
      send: (id, data) async {
        if (history.chats[id]?.connected != true || lan == null) throw StateError('设备不在线');
        await lan!.send(id, {'type':'call','signal':data});
      });
  }
  final History history;
  final navigator = GlobalKey<NavigatorState>();
  late final Calls calls;
  final demo = Conversation('demo','小明')..messages.addAll([
    Message('到哪儿了？大家都在等你呢'), Message('快到了，给我留个位置',mine:true),
    Message('好嘞，先给你发个小红包'),Message.envelope(Packet(cents:888)),
  ]);
  Lan? lan;
  String? active;
  String? warning;
  bool ready = false;
  bool _disposed = false;
  Timer? _draft;
  List<String> addresses = [];
  final _sending = <String>{};
  final _receiving = <String,Future<void>>{};
  final _syncing = <String>{};
  final _waiting = <String>{};
  final _declined = <String>{};

  void refresh() { if (!_disposed) notifyListeners(); }
  void alert(String text) {
    warning = text;
    refresh();
  }

  Future<void> start({InternetAddress? bindAddress,int discoveryPort = 43738}) async {
    if (_disposed || lan != null) return;
    warning = null;
    final network = lan = Lan(id: history.id, name: history.name,
        privateKeySeed: history.seed, trustedFingerprints: history.pins,
        bindAddress:bindAddress,discoveryPort:discoveryPort,
        onPeer: _peer, onMessage: receive, onError: alert);
    try {
      await network.start();
      if (_disposed || network != lan) return;
      ready = true;
      try {
        final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
        addresses = interfaces.expand((i) => i.addresses).map((a) => a.address).toList();
      } catch (_) {
        addresses = [];
      }
      refresh();
    } catch (_) {
      if (network != lan) return;
      network.dispose();
      lan = null;
      ready = false;
      alert('未能开启局域网，请检查网络权限和 Wi-Fi 后重试');
    }
  }

  void _peer(String id,String name,String host,bool online) {
    if (_disposed || id == history.id || id == demo.id || _declined.contains(id)) return;
    if (!history.chats.containsKey(id) && (!online || history.chats.length >= 128)) return;
    final chat = history.chats.putIfAbsent(id, () => Conversation(id,name));
    final reconnect = online && (!chat.online || chat.host != host || !chat.connected);
    chat.host = host;
    chat.online = online;
    if (!chat.approved) chat.name = name;
    if (!online) {
      chat.connected = false;
      if (!chat.approved) history.chats.remove(id);
    } else if (chat.approved && reconnect) {
      unawaited(sync(chat));
    }
    refresh();
  }

  Future<void> approve(Conversation chat,String displayedFingerprint) async {
    if (displayedFingerprint.isEmpty || lan?.fingerprint(chat.id) != displayedFingerprint || !chat.online) {
      alert('设备信息已改变，请重新核对');
      return;
    }
    history.pins[chat.id] = displayedFingerprint;
    chat.approved = true;
    chat.requested = false;
    refresh();
    await save();
    await sync(chat);
  }

  Future<void> forget(Conversation chat) async {
    _declined.add(chat.id);
    chat.approved = false;
    chat.connected = false;
    history.chats.remove(chat.id);
    history.pins.remove(chat.id);
    refresh();
    await save();
    for (final m in chat.messages) {
      if (m.path == null) continue;
      try { await File(m.path!).delete(); } on FileSystemException { /* 已被清理 */ }
    }
  }

  Future<void> updateProfile(String name, String? path,{bool remove = false}) async {
    if (path != null) {
      final file = File(path);
      if (await file.length() > avatarLimit) throw const FormatException('头像过大');
      history.avatar = await file.readAsBytes();
    } else if (remove) {
      history.avatar = null;
    }
    history.name = name;
    lan?.rename(name);
    await save();
    refresh();
    for (final c in history.chats.values) {
      if (c.connected) unawaited(_profile(c));
    }
  }

  Future<void> _profile(Conversation c) async {
    if (!c.connected || !c.approved) return;
    try {
      await lan?.send(c.id, {'type':'profile','name': history.name,
        'avatar': history.avatar == null ? null : base64Encode(history.avatar!)});
    } catch (_) {
      if (c.connected) alert('资料同步失败，可在设备列表重新连接');
    }
  }

  Future<void> sync(Conversation c) async {
    if (lan == null || !c.online || !c.approved || !_syncing.add(c.id)) return;
    try {
      await lan!.send(c.id, {'type':'hello'});
      if (c.connected) await _flush(c);
    } catch (_) {
      if (!c.connected) alert('无法连接 ${c.name}，请确认双方已开启邻聊');
    } finally {
      _syncing.remove(c.id);
    }
  }

  Future<void> _connected(Conversation chat) async {
    if (!chat.approved) return;
    chat.online = true;
    chat.connected = true;
    refresh();
    await _profile(chat);
    await _flush(chat);
  }

  Future<void> receive(String peer, Map<String,dynamic> body) async {
    final c = history.chats[peer];
    if (_disposed || c == null || c.demo) throw StateError('未知设备');
    if (body['type'] == 'hello') {
      if (!c.approved) {
        c.requested = true;
        refresh();
        return;
      }
      c.connected = true;
      try {
        await lan!.send(peer, {'type':'accepted'});
      } catch (_) {
        c.connected = false;
        rethrow;
      }
      unawaited(_connected(c));
      return;
    }
    if (!c.approved) throw StateError('未同意连接');
    if (body['type'] == 'accepted') {
      unawaited(_connected(c));
      return;
    }
    if (!c.connected) throw StateError('连接未确认');
    switch (body['type']) {
      case 'profile':
        final name = checked(body['name'], 128);
        final data = body['avatar'];
        final avatar = data == null ? null : base64Decode(checked(data,350000));
        if ((avatar?.length ?? 0) > avatarLimit || name.characters.length > 20) throw const FormatException();
        c.name = name;
        c.avatar = avatar;
      case 'call':
        await calls.receive(peer,body['signal'] as Map<String,dynamic>);
        return;
      case 'receipt':
        final msg = c.messages.firstWhere((m) => m.id == body['id'] && m.mine && m.packet != null);
        msg.packet!.received ??= DateTime.now();
        msg.pending = false;
      case 'message':
        final id = checked(body['id'],32);
        final key = '$peer:$id';
        final existing = _receiving[key];
        if (existing != null) return existing;
        if (c.messages.any((m) => !m.mine && m.id == id)) {
          await history.save();
          return;
        }
        final task = _appendIncoming(c,body);
        _receiving[key] = task;
        try { await task; } finally { _receiving.remove(key); }
        return;
      default: throw const FormatException('未知消息');
    }
    await history.save();
    refresh();
  }

  Future<void> _appendIncoming(Conversation c,Map<String,dynamic> body) async {
    final msg = await history.decodeIncoming(body);
    if (!c.approved || _disposed) throw StateError('连接已关闭');
    c.messages.add(msg);
    if (active != c.id) c.unread++;
    refresh();
    await history.save();
  }

  void post(Conversation c,Message m) {
    m.pending = !c.demo;
    c.messages.add(m);
    refresh();
    unawaited(save());
    unawaited(_flush(c));
  }

  void claim(Conversation c,Message m) {
    if (m.mine || m.packet == null || m.packet!.claimed) return;
    m.packet!.received = DateTime.now();
    m.pending = !c.demo;
    refresh();
    unawaited(save());
    unawaited(_flush(c));
  }

  Future<void> retry(Conversation chat) => chat.connected ? _flush(chat) : sync(chat);

  Future<void> _flush(Conversation c) async {
    if (lan == null || !c.connected || !c.approved) return;
    if (!_sending.add(c.id)) {
      _waiting.add(c.id);
      return;
    }
    try {
      for (final m in c.messages.where((m) => m.pending).toList()) {
        if (!c.connected || _disposed || !c.approved) break;
        m.sending = true;
        refresh();
        try {
          final data = m.mine ? {'type':'message', ...await m.wire()} : {'type':'receipt','id':m.id};
          if (!c.approved || !c.connected || _disposed) break;
          await lan!.send(c.id,data);
          m.pending = false;
          await save();
        } catch (_) {
          alert('有消息未送达，点消息旁的重试按钮重新发送');
          if (!c.connected) break;
        } finally {
          m.sending = false;
          refresh();
        }
      }
    } finally {
      _sending.remove(c.id);
      if (_waiting.remove(c.id)) unawaited(_flush(c));
    }
  }

  void draftChanged() {
    _draft?.cancel();
    if (history.directory != null) _draft = Timer(const Duration(milliseconds: 350),save);
  }
  Future<void> save() async {
    try { await history.save(); } catch (_) { alert('保存失败，请检查本机剩余空间'); }
  }
  @override
  void dispose() {
    _disposed = true;
    _draft?.cancel();
    calls.dispose();
    lan?.dispose();
    super.dispose();
  }
}
