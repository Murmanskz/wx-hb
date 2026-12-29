import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'appearance.dart';
import 'history.dart';
import 'media.dart';
import 'session.dart';

class Avatar extends StatelessWidget {
  const Avatar({super.key, this.mine = false, this.size = 40, this.bytes});
  final bool mine;
  final double size;
  final Uint8List? bytes;
  @override
  Widget build(BuildContext context) {
    final icon = Icon(mine ? Icons.landscape_rounded : Icons.pets_rounded,
        color: Colors.white, size: size * .64);
    return Container(width: size, height: size, alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(5),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: mine ? const [Color(0xffb6dacd), Color(0xff32695f)]
                       : const [Color(0xfff6d2a2), Color(0xffcf714d)])),
      child: bytes == null || bytes!.isEmpty ? icon : Image.memory(bytes!, width:size, height:size,
        cacheWidth: 200, fit: BoxFit.cover, errorBuilder: (_, __, ___) => icon));
  }
}

String _fingerprint(String? value) => value == null ? '暂不可用' :
    RegExp('.{1,8}').allMatches(value).map((m) => m.group(0)).join(' ');

class Profile extends StatefulWidget {
  const Profile(this.session,{super.key});
  final Session session;
  @override
  State<Profile> createState() => _ProfileState();
}

class _ProfileState extends State<Profile> {
  late final name = TextEditingController(text: widget.session.history.name);
  final address = TextEditingController();
  String? path, error, result;
  bool remove = false, saving = false;
  @override
  void dispose() {
    name.dispose(); address.dispose(); super.dispose();
  }

  Future<void> pick() async {
    final value = await pickMedia(context,'avatar');
    if (mounted && value != null) setState(() { path = value; remove = false; });
  }

  Future<void> save() async {
    final value = name.text.trim();
    if (value.isEmpty || value.length > 128 || value.runes.length > 80 ||
        value.contains(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'))) {
      setState(() => error = '请输入有效的昵称');
      return;
    }
    setState(() => saving = true);
    try {
      await widget.session.updateProfile(value,path,remove:remove);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() { saving = false; error = '更新失败，请换一张较小的图片'; });
    }
  }

  void probe() {
    final value = address.text.trim();
    final ip = InternetAddress.tryParse(value);
    final bytes = ip?.rawAddress;
    if (bytes == null || bytes.length != 4 || !(bytes[0] == 10 ||
        bytes[0] == 192 && bytes[1] == 168 || bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31 ||
        bytes[0] == 169 && bytes[1] == 254)) {
      setState(() => result = '请填写对方的局域网 IPv4 地址');
      return;
    }
    try {
      widget.session.lan!.probe(value);
      setState(() => result = '已发送发现请求，请返回会话列表查看');
    } catch (_) {
      setState(() => result = '局域网未就绪');
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final me = session.history;
    return Scaffold(appBar: AppBar(title: const Text('我与局域网'), actions: [
      TextButton(onPressed: saving ? null : save,child: const Text('保存')),
    ]),body: SafeArea(child: ListView(padding: const EdgeInsets.all(16),children: [
      Material(color: context.surface,borderRadius: BorderRadius.circular(10),child: Column(children: [
        ListTile(title: const Text('头像'),minTileHeight: 80,onTap: pick,
          trailing: path == null ? Avatar(bytes: remove ? null : me.avatar,mine:true,size:56) :
              ClipRRect(borderRadius: BorderRadius.circular(6),child: Image.file(File(path!),
                  cacheWidth: 160,width:56,height:56,fit:BoxFit.cover))),
        if (path != null || me.avatar != null && !remove) TextButton(
          onPressed: () => setState(() { remove = true; path = null; }),child: const Text('恢复默认头像')),
        Padding(padding: const EdgeInsets.symmetric(horizontal:16,vertical:8),child: TextField(
          controller:name,maxLength:20,decoration:InputDecoration(labelText:'昵称',errorText:error))),
      ])),
      const SizedBox(height:18),
      Text('同网段设备可发现你的昵称和设备标识。头像与消息仅发给已确认的设备。',
          style: TextStyle(fontSize:13,color:context.hint)),
      const SizedBox(height:16),
      ListenableBuilder(listenable:session,builder: (_, __) => SelectableText(
        '本机地址：${session.addresses.isEmpty ? '未连接' : session.addresses.join(' / ')}\n\n本机指纹\n${_fingerprint(session.lan?.fingerprint(me.id))}',
        style: TextStyle(color:context.ink,height:1.5))),
      const SizedBox(height:20),
      TextField(controller:address,keyboardType: const TextInputType.numberWithOptions(decimal:true),
        decoration:InputDecoration(filled:true,fillColor:context.field,hintText:'对方的局域网 IPv4 地址',
            suffixIcon: TextButton(onPressed:probe,child:const Text('查找')))),
      if (result != null) Text(result!),
      const SizedBox(height:10),
      Text('自动发现不可用时可手动查找。请保持两台设备的邻聊均在前台。',style:TextStyle(color:context.hint,fontSize:13)),
    ])));
  }
}

Future<void> peerSheet(BuildContext context,Session session,Conversation chat) async {
  final pin = session.lan?.fingerprint(chat.id);
  final choice = await showModalBottomSheet<String>(context: context, useSafeArea:true,
    isScrollControlled:true,backgroundColor:context.surface,builder: (sheet) => SafeArea(child: SingleChildScrollView(
      padding:const EdgeInsets.all(22),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(chat.name,style:const TextStyle(fontSize:20,fontWeight:FontWeight.w600)),
        Text(chat.host,style:TextStyle(color:sheet.hint)),
        const SizedBox(height:16),
        SelectableText('对方指纹\n${_fingerprint(pin ?? session.history.pins[chat.id])}\n\n本机指纹\n${_fingerprint(session.lan?.fingerprint(session.history.id))}',
          style:TextStyle(color:sheet.ink,height:1.45)),
        const SizedBox(height:14),
        const Text('请当面比对双方指纹，仅连接认识的设备。首次使用需要双方分别确认。'),
        const SizedBox(height:12),
        FilledButton(onPressed: pin == null || !chat.online ? null : () => Navigator.pop(sheet,'approve'),
          child:Text(chat.approved ? '重新连接' : '指纹一致，允许连接')),
        TextButton(onPressed:() => Navigator.pop(sheet,'forget'),child:Text(chat.approved ? '移除设备与本机记录' : '暂时忽略')),
      ]))));
  if (!context.mounted) return;
  if (choice == 'approve' && pin != null) {
    if (chat.approved) { await session.sync(chat); } else { await session.approve(chat,pin); }
  } else if (choice == 'forget') {
    if (chat.approved) {
      final confirm = await showDialog<bool>(context:context,builder:(d) => AlertDialog(
        title:const Text('移除设备？'),content:const Text('将清除此设备的本机消息和附件，本次启动期间不再发现它。'),
        actions:[TextButton(onPressed:()=>Navigator.pop(d),child:const Text('取消')),
          TextButton(onPressed:()=>Navigator.pop(d,true),child:const Text('移除'))]));
      if (confirm != true) return;
    }
    await session.forget(chat);
  }
}
