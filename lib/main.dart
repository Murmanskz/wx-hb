import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'appearance.dart';
import 'composer.dart';
import 'history.dart';
import 'media.dart';
import 'packet.dart';
import 'packet_form.dart';
import 'people.dart';
import 'session.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RootRestorationScope(restorationId:'lan_chat',child: Launch()));
}

class Launch extends StatefulWidget {
  const Launch({super.key,this.loadHistory});
  final Future<History> Function()? loadHistory;
  @override
  State<Launch> createState() => _LaunchState();
}

class _LaunchState extends State<Launch> with WidgetsBindingObserver {
  Session? session;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(load());
  }
  Future<void> load() async {
    History history;
    try {
      if (widget.loadHistory != null) {
        history = await widget.loadHistory!();
      } else {
        final root = await getApplicationSupportDirectory();
        history = await History.open(Directory('${root.path}/lan_chat'));
      }
    } catch (_) {
      history = History.memory();
    }
    if (!mounted) return;
    final model = Session(history);
    setState(() => session = model);
    if (history.directory != null) {
      unawaited(model.start());
    } else {
      model.alert('本地存储不可用，已暂停局域网，仅可使用演示会话');
    }
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final model = session;
    if (model == null) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      model.background();
    } else if (state == AppLifecycleState.resumed) {
      unawaited(model.resume());
    }
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    session?.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final model = session;
    if (model == null) return const ColoredBox(color:Color(0xff191919));
    return ChatApp(navigatorKey:model.navigator,home:Inbox(model));
  }
}

String clock(DateTime? time) => time == null ? '14:20' :
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

class Inbox extends StatelessWidget {
  const Inbox(this.session,{super.key});
  final Session session;

  Future<void> open(BuildContext context,Conversation chat) async {
    if (!chat.demo && !chat.approved) {
      await peerSheet(context,session,chat);
      return;
    }
    session.active = chat.id;
    chat.unread = 0;
    session.refresh();
    await Navigator.push<void>(context, PageRouteBuilder<void>(
      transitionDuration: context.duration(260),reverseTransitionDuration:context.duration(210),
      pageBuilder: (_, __, ___) => Chat(chat:chat,session:session),
      transitionsBuilder: (_, animation, __, child) => SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero)
            .chain(CurveTween(curve: motion)).animate(animation), child: child),
    ));
    session.active = null;
    session.refresh();
    if (!chat.demo) await session.save();
  }

  Widget tile(BuildContext context,Conversation chat) {
    final badge = chat.demo ? '演示' : chat.connected ? '在线' : chat.requested ? '请求连接' :
        !chat.online ? '离线' : chat.approved ? '等待确认' : '附近设备';
    return InkWell(onTap:()=>open(context,chat),
      onLongPress:chat.demo ? null : ()=>peerSheet(context,session,chat),
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:12),child:Row(children:[
        Badge(isLabelVisible:chat.unread>0,label:Text('${chat.unread}'),
            child:Avatar(size:48,bytes:chat.avatar)),const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Flexible(child:Text(chat.name,maxLines:1,overflow:TextOverflow.ellipsis,
                style:TextStyle(fontSize:17,color:context.ink))),
            const SizedBox(width:7), Text(badge,style:TextStyle(fontSize:11,
                color:chat.connected || chat.requested ? green : context.hint)),
            const Spacer(),
            if (chat.messages.isNotEmpty) Text(clock(chat.messages.last.stamp),
                style:TextStyle(fontSize:12,color:context.hint)),
          ]),
          const SizedBox(height:4),
          Text(chat.preview,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:context.hint)),
        ])),
      ])));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable:session,builder: (_, __) {
    final chats = session.history.chats.values.toList()..sort((a,b) {
      int rank(Conversation c) => c.requested ? 3 : c.approved ? 2 : 1;
      int time(Conversation c) => c.messages.isEmpty ? 0 : c.messages.last.stamp?.millisecondsSinceEpoch ?? 0;
      final order = rank(b).compareTo(rank(a));
      return order != 0 ? order : time(b).compareTo(time(a));
    });
    return Scaffold(backgroundColor:context.surface,
      appBar:AppBar(title:const Text('邻聊'),leading:IconButton(tooltip:'我与局域网',
        icon:Avatar(mine:true,size:31,bytes:session.history.avatar),onPressed:()=>Navigator.push(context,
          MaterialPageRoute<void>(builder:(_)=>Profile(session)))),actions:[
            if (session.history.directory != null) IconButton(tooltip:'重新发现设备',
              onPressed:session.recovering || session.calls.busy ? null : session.reconnect,
              icon:const Icon(Icons.refresh)),const AppearanceButton()]),
      body: SafeArea(child:ListView(children:[
        if (session.warning != null) ListTile(title:Text(session.warning!,style:const TextStyle(fontSize:13)),
          trailing:IconButton(icon:const Icon(Icons.close),onPressed:(){session.warning = null;session.refresh();})),
        if (session.recovering) const LinearProgressIndicator(minHeight:2),
        if (!session.ready && session.history.directory != null && session.lan == null)
          TextButton(onPressed:session.reconnect,child:const Text('重试局域网连接')),
        for (final c in [...chats,session.demo]) ...[
          tile(context,c),Divider(height:1,indent:76,thickness:.5,color:Theme.of(context).dividerColor),
        ],
        Padding(padding:const EdgeInsets.all(22), child:Text(chats.isEmpty ?
            '同一 Wi-Fi 下打开邻聊，附近设备会出现在这里。点左上角可修改资料或手动查找。' :
            '长按设备核对指纹、重新连接或移除记录',textAlign:TextAlign.center,
            style:TextStyle(fontSize:13,color:context.hint))),
      ])));
  });
}

class Chat extends StatefulWidget {
  const Chat({super.key, required this.chat,required this.session});
  final Session session;
  final Conversation chat;
  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  final scroll = ScrollController();
  final composer = GlobalKey<ComposerState>();

  @override
  void initState() {
    super.initState();
    widget.session.addListener(changed);
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.session.removeListener(changed);
    scroll.dispose();
    super.dispose();
  }

  void send(String text) {
    final chat = widget.chat;
    final quote = chat.quote;
    chat.quote = null;
    chat.draft = '';
    widget.session.post(chat,Message(text, mine:true,quote:quote,stamp:DateTime.now()));
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> sendFile(String path,String kind,int seconds) async {
    try {
      final msg = await widget.session.history.importMedia(path,kind,seconds);
      if (!mounted) return;
      widget.session.post(widget.chat,msg);
      if (scroll.hasClients) scroll.jumpTo(0);
    } catch (_) {
      if (mounted) notice(context,'无法保存附件，请检查格式、大小和本机空间');
    }
  }

  Future<void> tool(String kind) async {
    composer.currentState?.dismiss();
    if (kind == 'audioCall' || kind == 'videoCall') {
      if (!widget.chat.connected) {
        notice(context,widget.chat.demo ? '请在已连接的真实设备会话中发起通话' : '对方尚未连接');
        return;
      }
      await widget.session.calls.dial(widget.chat.id,video:kind == 'videoCall');
      return;
    }
    final path = await pickMedia(context,kind);
    if (mounted && path != null) await sendFile(path,kind == 'camera' ? 'image' : kind,0);
  }

  Future<void> composePacket({bool incoming = false}) async {
    composer.currentState?.dismiss();
    final packet = await Navigator.push<Packet>(context, PageRouteBuilder<Packet>(
      transitionDuration: context.duration(260), reverseTransitionDuration: context.duration(200),
      pageBuilder: (_, __, ___) => PacketForm(incoming: incoming,peerName:widget.chat.name,demo:widget.chat.demo),
      transitionsBuilder: (_, animation, __, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero)
            .chain(CurveTween(curve: motion)).animate(animation), child: child),
    ));
    if (!mounted || packet == null) return;
    widget.session.post(widget.chat,Message.envelope(packet, time: DateTime.now()));
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> packetTools(Packet packet) async {
    composer.currentState?.dismiss();
    final chat = widget.chat;
    final action = await showModalBottomSheet<String>(context: context, useSafeArea: true,
      backgroundColor: context.surface, builder: (sheet) => SafeArea(child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.all(16), child: Text('模拟红包 · 调试工具')),
          for (final label in ['模拟收到红包', if (packet.mine && !packet.claimed) '模拟对方领取',
            '重置此红包', '重播拆包动画', chat.slow ? '恢复正常速度' : '慢速播放（0.5×）'])
            ListTile(title: Text(label), onTap: () => Navigator.pop(sheet, label)),
        ]),
      )));
    if (!mounted || action == null) return;
    switch (action) {
      case '模拟收到红包':
        await composePacket(incoming: true);
      case '模拟对方领取':
        setState(() => packet.received ??= DateTime.now());
      case '重置此红包':
        setState(() => packet.received = null);
      case '重播拆包动画':
        showEnvelope(context, packet, slow: chat.slow, replay: true);
      default:
        setState(() => chat.slow = !chat.slow);
        notice(context, chat.slow ? '拆包动画已切换为半速' : '拆包动画已恢复正常速度');
    }
  }

  Future<void> menu(Message message, Offset point) async {
    final overlay = Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final local = overlay.globalToLocal(point);
    final action = await showMenu<String>(
      context: context, color: const Color(0xff404040), surfaceTintColor: Colors.transparent,
      position: RelativeRect.fromRect(Rect.fromLTWH(local.dx, local.dy, 1, 1), Offset.zero & overlay.size),
      items: [for (final (label, icon) in const [('复制', Icons.copy_outlined), ('引用', Icons.format_quote)])
        PopupMenuItem(value: label, child: Row(children: [
          Icon(icon, color: Colors.white, size: 19), const SizedBox(width: 12),
          Text(label, style: const TextStyle(color: Colors.white)),
        ])),
      ],
    );
    if (!mounted) return;
    if (action == '复制') {
      await Clipboard.setData(ClipboardData(text: message.text));
      if (mounted) notice(context, '已复制');
    } else if (action == '引用') {
      setState(() => widget.chat.quote = '${message.mine ? '我' : widget.chat.name}：${message.text}');
      widget.session.draftChanged();
      composer.currentState?.keyboard();
    }
  }

  Widget row(int index) {
    final chat = widget.chat;
    final msg = chat.messages[index];
    final packet = msg.packet;
    if (packet != null) {
      packet.peerName = chat.name;
      packet.demo = chat.demo;
      packet.senderAvatar = msg.mine ? widget.session.history.avatar : chat.avatar;
      packet.recipientAvatar = msg.mine ? chat.avatar : widget.session.history.avatar;
      packet.sentAt = msg.stamp;
    }
    final prior = index == 0 ? null : chat.messages[index - 1].stamp;
    final stamp = msg.stamp;
    final showTime = index == 0 || (stamp != null &&
        (prior == null || stamp.difference(prior) >= const Duration(minutes: 5)));
    return Column(children: [
      if (showTime) Padding(padding: const EdgeInsets.only(bottom: 16),
        child: Text(clock(stamp), style: TextStyle(color: context.hint, fontSize: 12))),
      Row(textDirection: msg.mine ? TextDirection.rtl : TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Avatar(mine: msg.mine,bytes: msg.mine ? widget.session.history.avatar : chat.avatar), const SizedBox(width: 10),
          Flexible(child: packet != null ? PacketCard(packet: packet,
            onTools: chat.demo ? () => packetTools(packet) : null, onTap: () {
              composer.currentState?.dismiss();
              showEnvelope(context, packet, slow: chat.slow, onClaim: () {
                if (mounted) widget.session.claim(chat,msg);
              });
            }) : msg.path != null ? MediaBubble(key:ValueKey(msg.id),path:msg.path!,kind:msg.kind,
                seconds:msg.seconds,mine:msg.mine) : GestureDetector(
            onLongPressStart: (details) => menu(msg, details.globalPosition),
            child: Bubble(msg),
          )),
          if (msg.pending) SizedBox.square(dimension:32,child:msg.sending
            ? const Padding(padding:EdgeInsets.all(9),child:CircularProgressIndicator(strokeWidth:1.5))
            : IconButton(padding:EdgeInsets.zero,tooltip:'未送达，点此重试',color:Colors.red,
                onPressed:()=>widget.session.retry(chat),icon:const Icon(Icons.error_outline,size:19))),
        ]),
      const SizedBox(height: 16),
      if (packet?.claimed == true) Padding(padding: const EdgeInsets.only(bottom: 16),
        child: ReceiptNotice(text:chat.receipt(msg),onTap:(){
          composer.currentState?.dismiss();
          showEnvelope(context,packet!,slow:chat.slow);
        })),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;
    return Scaffold(
      appBar: AppBar(leading: const BackButton(), title: Text(chat.name,maxLines:1,overflow:TextOverflow.ellipsis),
        actions: const [AppearanceButton(inChat: true)],
        bottom: PreferredSize(preferredSize: const Size.fromHeight(.5),
          child: Divider(height: .5, thickness: .5, color: Theme.of(context).dividerColor))),
      body: SafeArea(bottom: false, child: LayoutBuilder(builder: (context, bounds) => Column(children: [
        if (!chat.demo && !chat.connected && bounds.maxHeight > 160)
          TextButton(onPressed:()=>widget.session.retry(chat),child:Text(widget.session.recovering ? '正在恢复局域网连接…' :
              chat.online ? '等待对方确认 · 重新连接' : '设备离线 · 点此重新发现并补发')),
        Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque,
          onTap: () => composer.currentState?.dismiss(),
          child: Align(alignment: Alignment.topCenter, child: ListView.builder(
            controller: scroll, reverse: true, shrinkWrap: true,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 4),
            itemCount: chat.messages.length,
            itemBuilder: (_, index) => row(chat.messages.length - 1 - index),
          )),
        )),
        ConstrainedBox(constraints: BoxConstraints(maxHeight: bounds.maxHeight -
            (!chat.demo && !chat.connected && bounds.maxHeight > 160 ? 56 : 0)),
          child: Composer(key: composer,
          draft: chat.draft, quote: chat.quote,
          keyboardHeight: MediaQuery.viewInsetsOf(context).bottom,
          onPacket: () => composePacket(),
          onTool:tool,onVoice:(path,seconds)=>sendFile(path,'voice',seconds),
          onDraft: (text) { chat.draft = text; if (!chat.demo) widget.session.draftChanged(); },
          cancelQuote: () { setState(() => chat.quote = null); widget.session.draftChanged(); }, onSend: send)),
      ]))),
    );
  }
}

class Bubble extends StatelessWidget {
  const Bubble(this.message, {super.key});
  final Message message;

  @override
  Widget build(BuildContext context) {
    final mine = message.mine;
    final color = mine ? context.outgoing : context.field;
    return ConstrainedBox(constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .65),
      child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min, children: [
          Stack(clipBehavior: Clip.none, children: [
            Positioned(top: 16, left: mine ? null : -4, right: mine ? -4 : null,
              child: Transform.rotate(angle: .7854, child: Container(width: 9, height: 9, color: color))),
            Container(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(5)),
              child: Text(message.text, style: TextStyle(fontSize: 17, height: 1.34,
                  color: mine ? const Color(0xff101810) : context.ink))),
          ]),
          if (message.quote != null) Container(
            margin: const EdgeInsets.only(top: 5), padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(color: Theme.of(context).dividerColor, borderRadius: BorderRadius.circular(4)),
            child: Text(message.quote!, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.ink, fontSize: 13))),
        ]),
    );
  }
}
