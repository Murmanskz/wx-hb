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
  bool _background = false, _enabled = false, _checking = false;
  Future<void>? _rebuild;
  bool get recovering => _rebuild != null;
  Timer? _monitor, _retryBind;
  int _failures = 0, _ticks = 0;
  InternetAddress? _bindAddress;
  int _discoveryPort = 43738;
  final _ports = <String,int>{};
  DateTime _lastCheck = DateTime.now();
  DateTime? _lastSilentRestart;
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
    if (_disposed || _enabled) return;
    _enabled = true;
    _bindAddress = bindAddress;
    _discoveryPort = discoveryPort;
    await reconnect();
  }

  void background() {
    if (_disposed || _background) return;
    _background = true;
    _monitor?.cancel();
    _retryBind?.cancel();
    _draft?.cancel();
    unawaited(save());
    // 不主动断开仍可用的监听；允许系统正常挂起应用。
  }

  Future<void> resume() async {
    if (_disposed || !_enabled) return;
    final paused = _background;
    _background = false;
    if (active != null) history.chats[active]?.unread = 0;
    if (paused || !ready || DateTime.now().difference(_lastCheck).inSeconds >= 15) {
      await reconnect();
    } else {
      // 权限对话框也会触发 inactive → resumed，不能因此中断正在建立的通话。
      await _checkNetwork();
    }
  }

  Future<void> reconnect() {
    if (_disposed || !_enabled || _background) return Future.value();
    if (_rebuild != null) return _rebuild!;
    final done = Completer<void>();
    _rebuild = done.future;
    unawaited(_restart().whenComplete(() {
      _rebuild = null;
      done.complete();
      refresh();
    }));
    return done.future;
  }

  Future<List<String>?> _addresses() async {
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4)
          .timeout(const Duration(seconds: 3));
      return interfaces.expand((i) => i.addresses).map((a) => a.address).toSet().toList()..sort();
    } catch (_) { return null; }
  }

  void _probeKnown(Lan network) {
    for (final c in history.chats.values) {
      if (c.approved && !c.online && c.host.isNotEmpty) {
        network.probe(c.host,port:_ports[c.id]);
      }
    }
  }

  Future<void> _checkNetwork() async {
    final network = lan;
    if (_checking || recovering || _disposed || _background || network == null) return;
    _checking = true;
    try {
      final now = DateTime.now();
      final gap = now.difference(_lastCheck);
      _lastCheck = now;
      final current = await _addresses();
      if (network != lan || _disposed || _background) return;
      if (gap.inSeconds >= 15 || (current != null && current.join(',') != addresses.join(','))) {
        await reconnect();
        return;
      }
      _ticks++;
      // Wi-Fi 断开再连可能仍分配相同 IP，旧 UDP 监听也可能不报错。
      // 仅存在待发消息且所有可信设备均失联时低频重建，避免对端关机导致频繁重绑。
      final known = history.chats.values.where((c) => c.approved);
      if (_ticks >= 7 && !calls.busy && !known.any((c) => c.online) &&
          known.any((c) => c.messages.any((m) => m.pending)) &&
          (_lastSilentRestart == null || now.difference(_lastSilentRestart!).inMinutes >= 2)) {
        _lastSilentRestart = now;
        await reconnect();
        return;
      }
      if (_ticks <= 3 || _ticks % 4 == 0) _probeKnown(network);
      for (final c in history.chats.values.toList()) {
        if (!c.approved || !c.online) continue;
        if (!c.connected && (_ticks <= 3 || _ticks % 4 == 0)) {
          unawaited(sync(c));
        } else if (c.connected && _ticks % 4 == 0 && c.messages.any((m) => m.pending)) {
          unawaited(_flush(c));
        }
      }
    } finally { _checking = false; }
  }

  void _scheduleRetry() {
    if (_background || _disposed || _retryBind?.isActive == true) return;
    final delay = [1,2,4,8,15][_failures < 4 ? _failures : 4];
    _failures++;
    _retryBind = Timer(Duration(seconds:delay), () => unawaited(reconnect()));
  }

  Future<void> _restart() async {
    _retryBind?.cancel();
    _monitor?.cancel();
    final old = lan;
    lan = null;
    old?.dispose();
    ready = false;
    _ticks = 0;
    _sending.clear();
    _syncing.clear();
    _waiting.clear();
    history.chats.removeWhere((_, c) => !c.approved);
    for (final c in history.chats.values) {
      c.online = c.connected = false;
      for (final m in c.messages) { m.sending = false; }
    }
    warning = null;
    refresh();
    late final Lan network;
    network = Lan(id: history.id, name: history.name,
        privateKeySeed: history.seed, trustedFingerprints: history.pins,
        bindAddress:_bindAddress,discoveryPort:_discoveryPort,
        onPeer: (id,name,host,online) {
          if (network == lan) _peer(id,name,host,online);
        },
        onMessage: (peer,body) async {
          if (network != lan) throw StateError('旧连接');
          await receive(peer,body);
        },
        onListenerLost: () { if (network == lan) _scheduleRetry(); },
        onError: (message) { if (network == lan) alert(message); });
    lan = network;
    try {
      await network.start().timeout(const Duration(seconds:10));
      if (_disposed || network != lan) return;
      ready = true;
      _failures = 0;
      _probeKnown(network);
      addresses = await _addresses() ?? [];
      if (_disposed || network != lan) return;
      _lastCheck = DateTime.now();
      if (!_background) {
        _monitor = Timer.periodic(const Duration(seconds: 4), (_) => unawaited(_checkNetwork()));
      }
      refresh();
    } catch (_) {
      if (network != lan) return;
      network.dispose();
      lan = null;
      ready = false;
      alert('局域网暂不可用，正在自动重试');
      _scheduleRetry();
    }
  }

  void _peer(String id,String name,String host,bool online) {
    if (_disposed || id == history.id || id == demo.id || _declined.contains(id)) return;
    if (!history.chats.containsKey(id) && (!online || history.chats.length >= 128)) return;
    final chat = history.chats.putIfAbsent(id, () => Conversation(id,name));
    // onPeer 也会在对方重启、IP 不变但 TCP 端口改变时触发。
    if (online) _ports[id] = lan?.peerPort(id) ?? _discoveryPort;
    chat.host = host;
    chat.online = online;
    if (!chat.approved) chat.name = name;
    if (!online) {
      chat.connected = false;
      if (!chat.approved) history.chats.remove(id);
    } else if (chat.approved) {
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
    _ports.remove(chat.id);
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
    final network = lan;
    if (network == null || !c.connected || !c.approved) return;
    try {
      await network.send(c.id, {'type':'profile','name': history.name,
        'avatar': history.avatar == null ? null : base64Encode(history.avatar!)});
    } catch (_) {
      if (network == lan && c.connected) alert('资料同步失败，可在设备列表重新连接');
    }
  }

  Future<void> sync(Conversation c) async {
    final network = lan;
    if (network == null || !c.online || !c.approved || !_syncing.add(c.id)) return;
    try {
      await network.send(c.id, {'type':'hello'});
      if (network == lan && c.connected) await _flush(c);
    } catch (_) {
      if (network != lan || !c.approved) return;
      c.connected = false;
      refresh();
    } finally {
      if (network == lan) _syncing.remove(c.id);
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
      final network = lan!;
      c.connected = true;
      try {
        await network.send(peer, {'type':'accepted'});
      } catch (_) {
        if (network == lan) c.connected = false;
        rethrow;
      }
      if (network != lan) return;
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
    if (_background || active != c.id) c.unread++;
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

  Future<void> retry(Conversation chat) {
    if (!chat.online || !ready) return reconnect();
    return chat.connected ? _flush(chat) : sync(chat);
  }

  Future<void> _flush(Conversation c) async {
    final network = lan;
    if (network == null || !c.connected || !c.approved) return;
    if (!_sending.add(c.id)) {
      _waiting.add(c.id);
      return;
    }
    try {
      for (final m in c.messages.where((m) => m.pending).toList()) {
        if (network != lan || !c.connected || _disposed || !c.approved) break;
        m.sending = true;
        refresh();
        try {
          final data = m.mine ? {'type':'message', ...await m.wire()} : {'type':'receipt','id':m.id};
          if (network != lan || !c.approved || !c.connected || _disposed) break;
          await network.send(c.id,data);
          if (network != lan) break;
          m.pending = false;
          await save();
        } on SocketException {
          if (network != lan) break;
          c.connected = false;
          if (c.online && c.approved && c.host.isNotEmpty) {
            network.probe(c.host,port:_ports[c.id]);
          }
          break;
        } catch (_) {
          if (network != lan) break;
          alert('有消息未送达，点消息旁的重试按钮重新发送');
          if (!c.connected) break;
        } finally {
          if (network == lan) {
            m.sending = false;
            refresh();
          }
        }
      }
    } finally {
      if (network == lan) {
        _sending.remove(c.id);
        if (_waiting.remove(c.id)) unawaited(_flush(c));
      }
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
    _monitor?.cancel();
    _retryBind?.cancel();
    _draft?.cancel();
    calls.dispose();
    lan?.dispose();
    lan = null;
    super.dispose();
  }
}
