import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'appearance.dart';
import 'composer.dart';
import 'packet.dart';
import 'packet_form.dart';

void main() => runApp(const RootRestorationScope(
  restorationId: 'lan_chat', child: ChatApp(home: Inbox()),
));

class Message {
  Message(this.text, {this.mine = false, this.quote, this.packet, this.stamp});
  Message.envelope(Packet value, {DateTime? time}) : this('[模拟红包] ${value.greeting}',
      mine: value.mine, packet: value, stamp: time);
  final String text;
  final String? quote;
  final bool mine;
  final Packet? packet;
  final DateTime? stamp;
  String get attribution => '${mine ? '我' : '小明'}：$text';
}

String clock(DateTime? time) => time == null ? '14:20' :
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

class Conversation {
  final messages = [
    Message('到哪儿了？大家都在等你呢'),
    Message('快到了，给我留个位置', mine: true),
    Message('好嘞，先给你发个小红包'),
    Message.envelope(Packet(cents: 888)),
  ];
  bool slow = false;
  String draft = '';
  String? quote;
  String get preview => draft.isNotEmpty ? '[草稿] $draft' :
      messages.last.packet?.claimed == true ? receipt(messages.last) : messages.last.text;
  String receipt(Message msg) => msg.mine ? '小明领取了你的模拟红包' : '你领取了小明的模拟红包';
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, this.mine = false, this.size = 40});
  final bool mine;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size, height: size, alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(5),
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: mine ? const [Color(0xffb6dacd), Color(0xff32695f)]
                     : const [Color(0xfff6d2a2), Color(0xffcf714d)]),
    ),
    child: Icon(mine ? Icons.landscape_rounded : Icons.pets_rounded,
        color: Colors.white, size: size * .64),
  );
}

class Inbox extends StatefulWidget {
  const Inbox({super.key});
  @override
  State<Inbox> createState() => _InboxState();
}

class _InboxState extends State<Inbox> {
  final chat = Conversation();

  Future<void> open() async {
    await Navigator.push<void>(context, PageRouteBuilder<void>(
      transitionDuration: context.duration(260),
      reverseTransitionDuration: context.duration(210),
      pageBuilder: (_, __, ___) => Chat(chat: chat),
      transitionsBuilder: (_, animation, __, child) => SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero)
            .chain(CurveTween(curve: motion)).animate(animation), child: child,
      ),
    ));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.surface,
    appBar: AppBar(title: const Text('邻聊'), actions: const [AppearanceButton()]),
    body: SafeArea(child: ListView(children: [
      InkWell(onTap: open, child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          const Avatar(size: 48), const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('小明', style: TextStyle(fontSize: 17, color: context.ink))),
              Text(clock(chat.messages.last.stamp), style: TextStyle(fontSize: 12, color: context.hint)),
            ]),
            const SizedBox(height: 4),
            Text(chat.preview, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.hint)),
          ])),
        ]),
      )),
      Divider(indent: 76, height: 1, thickness: .5, color: Theme.of(context).dividerColor),
      Padding(padding: const EdgeInsets.all(24), child: Center(child: Text('本机演示 · 消息不会发送到其他设备',
          style: TextStyle(color: context.hint, fontSize: 12)))),
    ])),
  );
}

class Chat extends StatefulWidget {
  const Chat({super.key, required this.chat});
  final Conversation chat;
  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  final scroll = ScrollController();
  final composer = GlobalKey<ComposerState>();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void send(String text) {
    final chat = widget.chat;
    setState(() {
      chat.messages.add(Message(text, mine: true, quote: chat.quote, stamp: DateTime.now()));
      chat.quote = null;
      chat.draft = '';
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> composePacket({bool incoming = false}) async {
    composer.currentState?.dismiss();
    final packet = await Navigator.push<Packet>(context, PageRouteBuilder<Packet>(
      transitionDuration: context.duration(260), reverseTransitionDuration: context.duration(200),
      pageBuilder: (_, __, ___) => PacketForm(incoming: incoming),
      transitionsBuilder: (_, animation, __, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero)
            .chain(CurveTween(curve: motion)).animate(animation), child: child),
    ));
    if (!mounted || packet == null) return;
    setState(() => widget.chat.messages.add(Message.envelope(packet, time: DateTime.now())));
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
      setState(() => widget.chat.quote = message.attribution);
      composer.currentState?.keyboard();
    }
  }

  Widget row(int index) {
    final chat = widget.chat;
    final msg = chat.messages[index];
    final packet = msg.packet;
    final prior = index == 0 ? null : chat.messages[index - 1].stamp;
    final stamp = msg.stamp;
    final showTime = index == 0 || (stamp != null &&
        (prior == null || stamp.difference(prior) >= const Duration(minutes: 5)));
    return Column(children: [
      if (showTime) Padding(padding: const EdgeInsets.only(bottom: 16),
        child: Text(clock(stamp), style: TextStyle(color: context.hint, fontSize: 12))),
      Row(textDirection: msg.mine ? TextDirection.rtl : TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Avatar(mine: msg.mine), const SizedBox(width: 10),
          Flexible(child: packet != null ? PacketCard(packet: packet,
            onTools: () => packetTools(packet), onTap: () {
              composer.currentState?.dismiss();
              showEnvelope(context, packet, slow: chat.slow, onClaim: () {
                if (mounted) setState(() => packet.received ??= DateTime.now());
              });
            }) : GestureDetector(
            onLongPressStart: (details) => menu(msg, details.globalPosition),
            child: Bubble(msg),
          )),
        ]),
      const SizedBox(height: 16),
      if (packet?.claimed == true) Padding(padding: const EdgeInsets.only(bottom: 16),
        child: Text(chat.receipt(msg), style: TextStyle(color: context.hint, fontSize: 12))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;
    return Scaffold(
      appBar: AppBar(leading: const BackButton(), title: const Text('小明'),
        actions: const [AppearanceButton(inChat: true)],
        bottom: PreferredSize(preferredSize: const Size.fromHeight(.5),
          child: Divider(height: .5, thickness: .5, color: Theme.of(context).dividerColor))),
      body: SafeArea(bottom: false, child: LayoutBuilder(builder: (context, bounds) => Column(children: [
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
        ConstrainedBox(constraints: BoxConstraints(maxHeight: bounds.maxHeight),
          child: Composer(key: composer,
          draft: chat.draft, quote: chat.quote,
          keyboardHeight: MediaQuery.viewInsetsOf(context).bottom,
          onPacket: () => composePacket(),
          onDraft: (text) => chat.draft = text,
          cancelQuote: () => setState(() => chat.quote = null), onSend: send)),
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
