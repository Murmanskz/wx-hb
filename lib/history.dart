import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'packet_form.dart';

final _random = Random.secure();
List<int> _randomBytes(int count) => List.generate(count, (_) => _random.nextInt(256));
String newId() => _randomBytes(16).map((v) => v.toRadixString(16).padLeft(2, '0')).join();
const mediaLimit = 16 * 1024 * 1024;
const avatarLimit = 256 * 1024;
const _labels = {'voice': '[语音]', 'image': '[图片]', 'video': '[视频]'};
const _extensions = {
  'voice': {'m4a', 'aac', 'wav'},
  'image': {'jpg','jpeg','gif','png','webp'},
  'video': {'mp4','mov','m4v','3gp','webm'},
};

String checked(Object? value, int limit, {bool empty = false}) {
  if (value is! String || value.length > limit || (!empty && value.trim().isEmpty)) {
    throw const FormatException('内容不符合要求');
  }
  return value;
}

DateTime? _date(dynamic ms) => ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms as int);

class Message {
  Message(this.text, {this.mine = false, this.quote, this.packet, this.stamp,
    this.path, this.seconds = 0, this.kind = 'text', String? id}) : id = id ?? newId();
  Message.envelope(Packet value, {DateTime? time, String? id}) : this('[模拟红包] ${value.greeting}',
      mine: value.mine, packet: value, stamp: time, kind: 'packet', id: id);
  final String text, id, kind;
  final String? quote, path;
  final int seconds;
  final bool mine;
  final Packet? packet;
  final DateTime? stamp;
  bool pending = false;
  bool sending = false;

  Map<String,dynamic> _payload() => {
    'id': id, 'kind': kind, 'text': text, 'quote': quote,
    if (packet != null) ...{'cents': packet!.cents, 'greeting': packet!.greeting, 'cover': packet!.cover.name,
      if (packet!.cover == Cover.custom) 'art':base64Encode(packet!.customArt!)},
    if (path != null) ...{'ext': path!.split('.').last.toLowerCase(), 'seconds': seconds},
  };

  Future<Map<String,dynamic>> wire() async {
    final data = _payload();
    if (path != null) {
      final file = File(path!);
      if (await file.length() > mediaLimit) throw const FormatException('文件超过 16 MB');
      data['data'] = await compute(base64Encode, await file.readAsBytes());
    }
    return data;
  }

  Map<String,dynamic> toJson() => {..._payload(), 'mine': mine, 'pending': pending,
    'path': path?.split('/').last, 'stamp': stamp?.millisecondsSinceEpoch,
    'received': packet?.received?.millisecondsSinceEpoch};

  factory Message.restore(Map<String,dynamic> json, Directory dir) {
    final mine = json['mine'] as bool;
    final attachment = json['path'] as String?;
    final packet = json['kind'] == 'packet' ? (Packet(cents: json['cents'],
        greeting: json['greeting'], cover: Cover.values.byName(json['cover']), mine: mine,
        customArt:json['art']==null?null:base64Decode(json['art']))
        ..received = _date(json['received'])) : null;
    return Message(json['text'], mine: mine, quote: json['quote'], packet: packet,
      id: json['id'], stamp: _date(json['stamp']), kind: json['kind'], seconds: json['seconds'] ?? 0,
      path: attachment == null ? null : '${dir.path}/${attachment.split('/').last}')
      ..pending = json['pending'] == true;
  }
}

class Conversation {
  Conversation(this.id, this.name);
  final String id;
  String name;
  String host = '';
  bool approved = false, online = false, slow = false, requested = false, connected = false;
  bool get demo => id == 'demo';
  Uint8List? avatar;
  int unread = 0;
  final messages = <Message>[];
  String draft = '';
  String? quote;
  String get preview {
    if (draft.isNotEmpty) return '[草稿] $draft';
    if (messages.isEmpty) return approved ? (online ? '在线 · 点击聊天' : '离线') : '点击确认设备';
    final last = messages.last;
    return last.packet?.claimed == true ? receipt(last) : last.text;
  }
  String receipt(Message msg) => msg.mine ? '${name}领取了你的模拟红包' : '你领取了${name}的模拟红包';
  Map<String,dynamic> toJson() => {
    'id': id,'name': name,'host':host,'draft': draft,'quote': quote,'approved': approved,'unread': unread,
    'avatar': avatar == null ? null : base64Encode(avatar!),
    'messages': messages.map((m) => m.toJson()).toList(),
  };
  factory Conversation.restore(Map<String,dynamic> data, Directory dir) => Conversation(data['id'],data['name'])
    ..host = data['host'] as String? ?? ''
    ..draft = data['draft'] ..quote = data['quote'] ..approved = data['approved']
    ..unread = data['unread'] ..avatar = data['avatar'] == null ? null : base64Decode(data['avatar'])
    ..messages.addAll((data['messages'] as List).map((m) => Message.restore(m,dir)));
}

class History {
  History.memory() : directory = null;
  History._(this.directory);
  final Directory? directory;
  String id = newId();
  List<int> seed = _randomBytes(32);
  String name = '邻居';
  Uint8List? avatar;
  final pins = <String,String>{};
  final chats = <String,Conversation>{};
  Future<void> _writes = Future.value();

  static Future<History> open(Directory dir) async {
    await dir.create(recursive: true);
    final h = History._(dir);
    final file = File('${dir.path}/history.json');
    if (!await file.exists()) {
      h.name = '邻居 ${h.id.substring(0,4)}';
      await h.save();
      return h;
    }
    final data = jsonDecode(await file.readAsString()) as Map<String,dynamic>;
    h.id = data['id'];
    h.seed = base64Decode(data['seed']);
    h.name = data['name'];
    if (data['avatar'] != null) h.avatar = base64Decode(data['avatar']);
    h.pins.addAll(Map<String,String>.from(data['pins']));
    for (final item in data['chats']) {
      final chat = Conversation.restore(item,dir);
      h.chats[chat.id] = chat;
    }
    return h;
  }

  Future<void> save() {
    final dir = directory;
    if (dir == null) return Future.value();
    final task = _writes.then((_) async {
      final data = {'id': id,'name': name,'seed': base64Encode(seed), 'pins': pins,
        'avatar': avatar == null ? null : base64Encode(avatar!),
        'chats': chats.values.where((c) => c.approved && !c.demo).map((c) => c.toJson()).toList()};
      final temp = File('${dir.path}/history.next');
      await temp.writeAsString(jsonEncode(data), flush: true);
      await temp.rename('${dir.path}/history.json');
    });
    _writes = task.catchError((Object _) {});
    return task;
  }

  Future<Message> _attachment(String id,String kind,String ext,int seconds,Uint8List bytes,bool mine) async {
    if (_extensions[kind]?.contains(ext) != true || bytes.isEmpty || bytes.length > mediaLimit ||
        seconds < 0 || seconds > 3600 || directory == null) throw const FormatException('不支持的媒体文件');
    final file = File('${directory!.path}/${newId()}.$ext');
    await file.writeAsBytes(bytes, flush: true);
    return Message(_labels[kind]!, id: id, kind: kind, path: file.path, seconds: seconds,
        mine: mine, stamp: DateTime.now());
  }

  Future<Message> importMedia(String path,String kind,int seconds) async {
    final source = File(path);
    if (await source.length() > mediaLimit) throw const FormatException('文件超过 16 MB');
    return _attachment(newId(),kind,path.split('.').last.toLowerCase(),seconds,await source.readAsBytes(),true);
  }

  Future<Message> decodeIncoming(Map<String,dynamic> body) async {
    final id = checked(body['id'],32);
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) throw const FormatException('消息编号错误');
    final kind = checked(body['kind'],10);
    final now = DateTime.now();
    if (kind == 'packet') {
      final cents = body['cents'];
      final cover = checked(body['cover'],12);
      if (cents is! int || cents < 1 || cents > 20000 || !Cover.values.any((c) => c.name == cover)) {
        throw const FormatException('红包格式错误');
      }
      Uint8List? art;
      if (cover == Cover.custom.name) {
        art = base64Decode(checked(body['art'],((maxCoverBytes+2)~/3)*4));
        if (art.length < 24 || art.length > maxCoverBytes ||
            !listEquals(art.sublist(0,8),const [137,80,78,71,13,10,26,10])) {
          throw const FormatException('封面格式错误');
        }
        final header = ByteData.sublistView(art);
        final width = header.getUint32(16), height = header.getUint32(20);
        if (width < 1 || height < 1 || width > 480 || height > 640) throw const FormatException('封面尺寸错误');
      }
      return Message.envelope(Packet(cents: cents, greeting: checked(body['greeting'],256),
          cover: Cover.values.byName(cover),customArt:art),time: now,id: id);
    }
    if (kind == 'text') {
      return Message(checked(body['text'],8192),id: id,stamp: now,
        quote: body['quote'] == null ? null : checked(body['quote'],8400));
    }
    final ext = checked(body['ext'],6);
    if (_extensions[kind]?.contains(ext) != true) throw const FormatException('不支持的附件');
    final encoded = checked(body['data'],((mediaLimit + 2) ~/ 3) * 4);
    return _attachment(id,kind,ext,body['seconds'] ?? 0,await compute(base64Decode,encoded),false);
  }
}
