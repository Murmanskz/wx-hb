import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

const _protocol = 'lan-chat/1';
const _maxBody = 24 * 1024 * 1024;
const _maxUnpaired = 128 * 1024;
const _chunk = 128 * 1024;
const _maxPeers = 128;
const _interval = Duration(seconds: 5);
final _idPattern = RegExp(r'^[a-f0-9]{32}$');
final _invalidName = RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]');
final _random = Random.secure();
String _hex(List<int> bytes) => bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
String _token() => _hex(List.generate(16, (_) => _random.nextInt(256)));

bool _local(InternetAddress ip) {
  if (ip.type != InternetAddressType.IPv4) return false;
  final b = ip.rawAddress;
  return b[0] == 10 || b[0] == 127 ||
      (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
      (b[0] == 192 && b[1] == 168) || (b[0] == 169 && b[1] == 254);
}

bool _nameValid(String value) => value.trim().isNotEmpty &&
    value.runes.length <= 80 && !_invalidName.hasMatch(value);

class _Peer {
  _Peer(this.id, this.name, this.host, this.udp, this.tcp, this.public,
      this.fingerprint, this.key);
  final String id, name, public, fingerprint;
  final InternetAddress host;
  final int udp, tcp;
  final SecretKey key;
  final seen = Stopwatch()..start();
}

/// 前台 IPv4 局域网。发现包携带公开资料；配对指纹由上层核对和保存。
/// 每条消息独占一个 TCP 连接，允许接收回调等待反向发送，无请求队列互锁。
class Lan {
  Lan({required this.id, required String name, required this.onPeer,
      required this.onMessage, required this.onError,
      List<int>? privateKeySeed, this.trustedFingerprints,
      InternetAddress? bindAddress, int discoveryPort = 43738, this.onListenerLost})
      : _name = name, _seed = privateKeySeed == null ? null : Uint8List.fromList(privateKeySeed),
        _bind = bindAddress ?? InternetAddress.anyIPv4, _port = discoveryPort;

  final String id;
  String _name;
  final Uint8List? _seed;
  final Map<String, String>? trustedFingerprints;
  final void Function(String id, String name, String host, bool online) onPeer;
  final Future<void> Function(String peer, Map<String, dynamic> body) onMessage;
  final void Function(String) onError;
  final void Function()? onListenerLost;
  final InternetAddress _bind;
  final int _port;
  int get discoveryPort => _udp?.port ?? _port;
  int? peerPort(String peer) => _peers[peer]?.udp;
  void _lost() {
    if (!_closed) onListenerLost?.call();
  }
  final _exchange = X25519();
  final _kdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  final _cipher = Chacha20.poly1305Aead();
  late final SimpleKeyPair _identity;
  late final String _public;
  String? _fingerprint;
  String? fingerprint(String peer) => peer == id ? _fingerprint : _peers[peer]?.fingerprint;

  final _peers = <String, _Peer>{};
  final _sockets = <Socket>{};
  final _outbound = <Socket,String>{};
  void _cancelOldEndpoint(String id) {
    for (final entry in _outbound.entries.toList()) {
      if (entry.value == id) entry.key.destroy();
    }
  }
  final _receipts = <String, Future<bool>>{};
  final _pending = <String>{};
  final _warnings = <String>{};
  String _challenge = _token();
  String? _previous;
  ServerSocket? _server;
  RawDatagramSocket? _udp;
  Timer? _timer;
  Future<void>? _starting;
  bool _closed = false;
  int _incomingBytes = 0, _outgoingBytes = 0, _sending = 0, _discoveries = 0;

  Future<void> start() async {
    if (_closed) throw const SocketException('局域网已关闭');
    await (_starting ??= _start());
  }

  Future<void> _start() async {
    try {
      if (!_idPattern.hasMatch(id) || !_nameValid(_name) || (_seed != null && _seed.length != 32)) {
        throw const FormatException('无效的设备资料');
      }
      _identity = _seed == null ? await _exchange.newKeyPair()
          : await _exchange.newKeyPairFromSeed(Uint8List.fromList(_seed));
      final bytes = (await _identity.extractPublicKey()).bytes;
      _public = base64Encode(bytes);
      _fingerprint = _hex((await Sha256().hash(bytes)).bytes);
      if (_closed) return;
      final tcp = await ServerSocket.bind(_bind, 0, backlog: 12);
      if (_closed) { await tcp.close(); return; }
      _server = tcp;
      tcp.listen(_accept, onError: (_) => _warn('接收连接失败'), onDone:_lost);
      final udp = await RawDatagramSocket.bind(_bind, _port, reuseAddress: false);
      if (_closed) { udp.close(); return; }
      _udp = udp;
      udp.writeEventsEnabled = false;
      if (!_bind.isLoopback) udp.broadcastEnabled = true;
      udp.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = udp.receive();
        if (packet != null && !_closed && _pending.length < 8 && _discoveries < 512 &&
            packet.data.length <= 1024 && _local(packet.address)) {
          _discoveries++;
          unawaited(_discover(packet));
        }
      }, onError: (_) => _warn('局域网发现失败，请尝试手动输入地址'), onDone:_lost);
      _timer = Timer.periodic(_interval, (_) => _tick());
      _tick();
    } catch (_) {
      dispose();
      rethrow;
    } finally {
      if (_seed != null) _seed.fillRange(0, _seed.length, 0);
    }
  }

  void _warn(String message) {
    if (!_closed && _warnings.add(message)) onError(message);
  }

  void _tick() {
    if (_closed) return;
    _previous = _challenge;
    _challenge = _token();
    _warnings.clear();
    _discoveries = 0;
    if (!_bind.isLoopback && _port > 0) {
      _hello(InternetAddress('255.255.255.255'), _port);
    }
    for (final peer in _peers.values.toList()) {
      if (peer.seen.elapsed > const Duration(seconds: 22)) {
        _peers.remove(peer.id);
        _cancelOldEndpoint(peer.id);
        onPeer(peer.id, peer.name, peer.host.address, false);
      } else if (peer.seen.elapsed >= _interval) {
        _hello(peer.host, peer.udp);
      }
    }
  }

  void probe(String ipv4, {int? port}) {
    final address = InternetAddress.tryParse(ipv4.trim());
    final target = port ?? _port;
    if (address == null || !_local(address) || target < 1 || target > 65535) {
      _warn('请输入局域网 IPv4 地址');
      return;
    }
    _hello(address, target);
  }

  void rename(String name) {
    if (!_nameValid(name) || _name == name || _closed) return;
    _name = name;
    if (_udp == null) return;
    for (final p in _peers.values) { _hello(p.host, p.udp); }
    if (!_bind.isLoopback && _port > 0) _hello(InternetAddress('255.255.255.255'), _port);
  }

  void _hello(InternetAddress host, int port) {
    if (_closed || _udp == null) return;
    _datagram(host, port, [_protocol, id, _name, _server!.port, _public, _challenge]);
  }

  void _datagram(InternetAddress host, int port, List<Object> fields) {
    if (_closed) return;
    try {
      _udp?.send(utf8.encode(jsonEncode(fields)), host, port);
    } on SocketException {
      _warn('当前网络不支持自动发现，可手动输入地址');
    }
  }

  bool _trusted(String peer, String value) {
    final pin = trustedFingerprints?[peer];
    return pin == null || pin == value;
  }

  int _limit(String peer) => trustedFingerprints != null && trustedFingerprints![peer] == null
      ? _maxUnpaired : _maxBody;

  Future<SecretKey> _derive(String who, List<int> bytes) async {
    final secret = await _exchange.sharedSecretKey(keyPair: _identity,
        remotePublicKey: SimplePublicKey(bytes, type: KeyPairType.x25519));
    if ((await secret.extractBytes()).every((v) => v == 0)) throw const FormatException();
    final names = [id, who]..sort();
    return _kdf.deriveKey(secretKey: secret, info: utf8.encode('$_protocol/${names.join('/')}'));
  }

  // 只有响应了本机最近一次挑战、且经密钥认证的资料才允许进入在线列表。
  // 双向回包避免单播探测仅发现一端。UDP 报文不接受自报 IP 地址。
  Future<void> _discover(Datagram packet) async {
    String? pending;
    try {
      final data = jsonDecode(utf8.decode(packet.data));
      if (data is! List || (data.length != 6 && data.length != 9) || data[0] != _protocol) return;
      final who = data[1] as String;
      final name = data[2] as String;
      final port = data[3] as int;
      final pub = data[4] as String;
      final challenge = data[5] as String;
      if (who == id || !_idPattern.hasMatch(who) || !_nameValid(name) ||
          port < 1 || port > 65535 || !_idPattern.hasMatch(challenge) || pub == _public) return;
      final proof = data.length == 9;
      if (proof && (data[6] != _challenge && data[6] != _previous || data[6] == null)) return;
      final old = _peers[who];
      if (old == null && _peers.length >= _maxPeers) return;
      final entry = '$who:${packet.address.address}:$proof';
      if (!_pending.add(entry)) return;
      pending = entry;
      final bytes = base64Decode(pub);
      if (bytes.length != 32) return;
      if (old != null && old.public != pub) return;
      final fp = old?.fingerprint ?? _hex((await Sha256().hash(bytes)).bytes);
      if (!_trusted(who, fp)) return;
      final key = old?.key ?? await _derive(who, bytes);
      if (proof) {
        final auth = SecretBox.fromConcatenation(base64Decode(data[8] as String), nonceLength: 12, macLength: 16);
        final marker = await _cipher.decrypt(auth, secretKey: key,
            aad: utf8.encode(jsonEncode([...data.take(8), id])));
        if (marker.length != 1 || marker.first != 1) return;
      }
      if (_closed || !_trusted(who, fp)) return;
      if (!proof || data[7] == true) {
        final fields = <Object>[_protocol, id, _name, _server!.port, _public,
          _challenge, challenge, !proof];
        final tag = await _cipher.encrypt(const <int>[1], secretKey: key,
            aad: utf8.encode(jsonEncode([...fields, who])));
        _datagram(packet.address, packet.port, [...fields, base64Encode(tag.concatenation())]);
      }
      if (!proof || _closed || !_trusted(who, fp)) return;
      final active = _peers[who];
      if ((active != null && active.fingerprint != fp) || (active == null && _peers.length >= _maxPeers)) return;
      _peers[who] = _Peer(who, name, packet.address, packet.port, port, pub, fp, key);
      if (active != null && (active.tcp != port || active.host.address != packet.address.address)) {
        _cancelOldEndpoint(who);
      }
      if (active == null || active.name != name || active.host.address != packet.address.address || active.tcp != port) {
        onPeer(who, name, packet.address.address, true);
      }
    } catch (_) {
      // 忽略无效或无法认证的局域网数据，不回显报文或密钥。
    } finally {
      if (pending != null) _pending.remove(pending);
    }
  }

  Future<void> send(String peer, Map<String, dynamic> body) async {
    final target = _peers[peer];
    if (_closed || target == null) throw const SocketException('对方不在线');
    if (!_trusted(peer, target.fingerprint)) throw const SocketException('设备指纹不匹配');
    if (_sending >= 8) throw const SocketException('发送繁忙，请稍后重试');
    final bytes = utf8.encode(jsonEncode(body));
    if (bytes.length > _limit(peer)) throw const SocketException('消息过大或未配对');
    if (_outgoingBytes + bytes.length > _maxBody + _maxUnpaired * 8) {
      throw const SocketException('媒体正在发送，请稍后重试');
    }
    _sending++;
    _outgoingBytes += bytes.length;
    final token = _token();
    final initialPin = trustedFingerprints?[peer];
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        final current = _peers[peer];
        if (_closed || current == null || current.fingerprint != target.fingerprint ||
            (initialPin != null && trustedFingerprints?[peer] != initialPin) ||
            !_trusted(peer, target.fingerprint)) break;
        try {
          final accepted = await _transmit(current, token, bytes);
          if (!accepted) throw const _Rejected();
          return;
        } on _Rejected {
          throw const SocketException('对方未接受该消息');
        } catch (_) {
          if (attempt < 2 && !_closed) {
            _hello(current.host, current.udp);
            await Future<void>.delayed(Duration(milliseconds: 350 * (attempt + 1)));
          }
        }
      }
      throw const SocketException('未收到送达确认，请稍后重试');
    } finally {
      _outgoingBytes -= bytes.length;
      _sending--;
    }
  }

  Future<bool> _transmit(_Peer peer, String token, Uint8List data) async {
    final initialPin = trustedFingerprints?[peer.id];
    final socket = await Socket.connect(peer.host, peer.tcp, timeout: const Duration(seconds: 4));
    _sockets.add(socket);
    _outbound[socket] = peer.id;
    final reader = _Reader(socket);
    final deadline = Timer(const Duration(seconds: 125), socket.destroy);
    try {
      final latest = _peers[peer.id];
      if (_closed || latest == null || latest.tcp != peer.tcp || latest.host.address != peer.host.address) {
        throw const SocketException('对端地址已失效');
      }
      socket.add(ascii.encode('$id$token'));
      socket.add((ByteData(4)..setUint32(0, data.length)).buffer.asUint8List());
      await socket.flush().timeout(const Duration(seconds: 4));
      final challenge = ascii.decode(await reader.read(32).timeout(const Duration(seconds: 5)));
      if (!_idPattern.hasMatch(challenge)) throw const FormatException();
      final session = '$_protocol/$id/${peer.id}/$token/$challenge/${data.length}';
      for (int i = 0; i < data.length; i += _chunk) {
        if (_closed || !_trusted(peer.id, peer.fingerprint) || data.length > _limit(peer.id) ||
            (initialPin != null && trustedFingerprints?[peer.id] != initialPin)) {
          throw const SocketException('连接已关闭');
        }
        final chunk = Uint8List.sublistView(data, i, min(i + _chunk, data.length));
        final box = await _cipher.encrypt(chunk, secretKey: peer.key, aad: ascii.encode('$session/$i'));
        socket.add(box.concatenation());
        await socket.flush().timeout(const Duration(seconds: 10));
        if (i % (_chunk * 4) == 0) await Future<void>.delayed(Duration.zero);
      }
      final ack = await reader.read(29).timeout(const Duration(seconds: 40));
      final clear = await _cipher.decrypt(_box(ack), secretKey: peer.key,
          aad: ascii.encode('$session/ack'));
      return clear.single == 1;
    } finally {
      deadline.cancel();
      _outbound.remove(socket);
      _sockets.remove(socket);
      socket.destroy();
    }
  }

  SecretBox _box(Uint8List data) => SecretBox.fromConcatenation(data,
      nonceLength: 12, macLength: 16, copy: false);

  void _accept(Socket socket) {
    if (_closed || _sockets.length >= 16 || !_local(socket.remoteAddress)) {
      socket.destroy();
      return;
    }
    _sockets.add(socket);
    unawaited(_receive(socket));
  }

  Future<void> _receive(Socket socket) async {
    final reader = _Reader(socket);
    final deadline = Timer(const Duration(seconds: 120), socket.destroy);
    var reserved = 0;
    try {
      final header = await reader.read(68).timeout(const Duration(seconds: 5));
      final who = ascii.decode(header.sublist(0, 32));
      final token = ascii.decode(header.sublist(32, 64));
      final length = ByteData.sublistView(header).getUint32(64);
      final peer = _peers[who];
      if (peer == null || peer.host.address != socket.remoteAddress.address || !_trusted(who, peer.fingerprint) ||
          !_idPattern.hasMatch(token) || length < 2 || length > _limit(who) ||
          _incomingBytes + length > _maxBody + _maxUnpaired * 8) return;
      final challenge = _token();
      socket.add(ascii.encode(challenge));
      await socket.flush().timeout(const Duration(seconds: 4));
      final session = '$_protocol/$who/$id/$token/$challenge/$length';
      Uint8List? bytes;
      for (int i = 0; i < length; i += _chunk) {
        final size = min(length - i, _chunk);
        final frame = await reader.read(size + 28).timeout(const Duration(seconds: 12));
        final clear = await _cipher.decrypt(_box(frame), secretKey: peer.key,
            aad: ascii.encode('$session/$i'));
        if (_closed || !_trusted(who, peer.fingerprint)) return;
        if (bytes == null) {
          // 验证首段后才为整条消息申请空间。
          if (_incomingBytes + length > _maxBody + _maxUnpaired * 8) return;
          _incomingBytes += length;
          reserved = length;
          bytes = Uint8List(length);
        }
        bytes.setRange(i, i + size, clear);
      }
      if (_peers[who]?.fingerprint != peer.fingerprint || length > _limit(who)) return;
      final receipt = '$who:${peer.fingerprint}:$token';
      final prior = _receipts[receipt];
      final result = prior ?? _deliver(who, bytes!);
      _receipts[receipt] = result;
      if (_receipts.length > 2048) _receipts.remove(_receipts.keys.first);
      final accepted = await result;
      final ack = await _cipher.encrypt([accepted ? 1 : 0], secretKey: peer.key,
          aad: ascii.encode('$session/ack'));
      socket.add(ack.concatenation());
      await socket.flush().timeout(const Duration(seconds: 5));
      await socket.close().timeout(const Duration(seconds: 3));
    } catch (_) {
      // 断链、错误来源和无效帧只关闭当前连接，不记录或转发异常原文。
    } finally {
      deadline.cancel();
      _incomingBytes -= reserved;
      _sockets.remove(socket);
      socket.destroy();
    }
  }

  Future<bool> _deliver(String peer, Uint8List bytes) async {
    try {
      final body = jsonDecode(utf8.decode(bytes));
      if (body is! Map<String, dynamic> || body.length > 128 || _closed) return false;
      await onMessage(peer, body).timeout(const Duration(seconds: 30));
      return true;
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _timer?.cancel();
    _udp?.close();
    _server?.close();
    for (final socket in _sockets.toList()) { socket.destroy(); }
    _peers.clear();
    _receipts.clear();
  }
}

class _Rejected implements Exception {
  const _Rejected();
}

// TCP 是字节流，并不保证一次回调对应一个分段。保留粘包尾部供下一次读取。
class _Reader {
  _Reader(Socket socket) : _stream = StreamIterator<Uint8List>(socket);
  final StreamIterator<Uint8List> _stream;
  Uint8List _buffer = Uint8List(0);
  int _offset = 0;

  Future<Uint8List> read(int size) async {
    final output = Uint8List(size);
    var copied = 0;
    while (copied < size) {
      if (_offset == _buffer.length) {
        if (!await _stream.moveNext()) throw const SocketException('连接中断');
        _buffer = _stream.current;
        _offset = 0;
      }
      final count = min(size - copied, _buffer.length - _offset);
      output.setRange(copied, copied + count, _buffer, _offset);
      copied += count;
      _offset += count;
    }
    return output;
  }
}
