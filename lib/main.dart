import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'packet.dart';

const paper = Color(0xffededed);
const green = Color(0xff07c160);
const bubbleGreen = Color(0xff95ec69);
const muted = Color(0xff888888);
const slideTime = Duration(milliseconds: 260);

void main() => runApp(MaterialApp(
  title: '邻聊',
  debugShowCheckedModeBanner: false,
  theme: ThemeData(
    scaffoldBackgroundColor: paper,
    colorScheme: ColorScheme.fromSeed(seedColor: green),
    appBarTheme: const AppBarTheme(
      backgroundColor: paper, foregroundColor: Color(0xff191919),
      centerTitle: true, toolbarHeight: 48, scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(color: Color(0xff191919), fontSize: 17,
          fontWeight: FontWeight.w600),
    ),
  ),
  home: const Inbox(),
));

class Conversation {
  final messages = <String>[];
  bool claimed = false;
  String time = '14:20';
  String get preview => messages.isNotEmpty ? messages.last :
      claimed ? '你领取了小明的模拟红包' : '[模拟红包] 恭喜发财，大吉大利';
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
    final reduce = MediaQuery.disableAnimationsOf(context);
    await Navigator.push<void>(context, PageRouteBuilder<void>(
      transitionDuration: reduce ? Duration.zero : slideTime,
      reverseTransitionDuration: reduce ? Duration.zero : const Duration(milliseconds: 210),
      pageBuilder: (_, __, ___) => Chat(chat: chat),
      transitionsBuilder: (_, animation, __, child) => SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero)
            .chain(CurveTween(curve: const Cubic(.22, .72, .16, 1))).animate(animation),
        child: child,
      ),
    ));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppBar(title: const Text('邻聊')),
    body: Column(children: [
      InkWell(onTap: open, child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          const Avatar(size: 48), const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(child: Text('小明', style: TextStyle(fontSize: 17))),
              Text(chat.time, style: const TextStyle(fontSize: 12, color: muted)),
            ]),
            const SizedBox(height: 4),
            Text(chat.preview, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: muted)),
          ])),
        ]),
      )),
      const Divider(indent: 76, height: 1, thickness: .5, color: paper),
      const Padding(padding: EdgeInsets.all(24), child: Text('本机演示 · 消息不会发送到其他设备',
          style: TextStyle(color: muted, fontSize: 12))),
    ]),
  );
}

class Chat extends StatefulWidget {
  const Chat({super.key, required this.chat});
  final Conversation chat;
  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  final input = TextEditingController();
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    input.dispose();
    super.dispose();
  }

  void send() {
    final text = input.text.trim();
    if (text.isEmpty) return;
    final now = TimeOfDay.now();
    setState(() {
      widget.chat.messages.add(text);
      widget.chat.time = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
      input.clear();
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;
    return Scaffold(
      appBar: AppBar(leading: const BackButton(), title: const Text('小明'),
          bottom: const PreferredSize(preferredSize: Size.fromHeight(.5),
              child: Divider(height: .5, thickness: .5, color: Colors.black12))),
      body: Column(children: [
        Expanded(child: Align(alignment: Alignment.topCenter, child: ListView.builder(
          controller: scroll, reverse: true, shrinkWrap: true,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
          itemCount: chat.messages.length + 1,
          itemBuilder: (context, index) {
            final i = chat.messages.length - 1 - index;
            if (i >= 0) return Bubble(chat.messages[i], mine: true);
            return Column(children: [
              const Text('14:20', style: TextStyle(color: muted, fontSize: 12)),
              const SizedBox(height: 16),
              const Bubble('到哪儿了？大家都在等你呢'),
              const Bubble('快到了，给我留个位置', mine: true),
              const Bubble('好嘞，先给你发个小红包'),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Avatar(), const SizedBox(width: 10),
                Flexible(child: PacketCard(claimed: chat.claimed, onClaim: () {
                  if (mounted) setState(() => chat.claimed = true);
                })),
              ]),
              const SizedBox(height: 16),
              if (chat.claimed) const Padding(padding: EdgeInsets.only(bottom: 16),
                  child: Text('你领取了小明的模拟红包', style: TextStyle(color: muted, fontSize: 12))),
            ]);
          },
        ))),
        ColoredBox(color: const Color(0xfff7f7f7), child: SafeArea(top: false,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(children: [
              Expanded(child: TextField(controller: input, minLines: 1, maxLines: 5,
                textInputAction: TextInputAction.send, onSubmitted: (_) => send(),
                cursorColor: green, style: const TextStyle(fontSize: 17),
                decoration: const InputDecoration(filled: true, fillColor: Colors.white,
                  isDense: true, contentPadding: EdgeInsets.all(9),
                  border: OutlineInputBorder(borderSide: BorderSide.none,
                      borderRadius: BorderRadius.all(Radius.circular(5)))),
              )),
              const SizedBox(width: 8),
              ValueListenableBuilder(valueListenable: input, builder: (_, value, __) =>
                FilledButton(onPressed: value.text.trim().isEmpty ? null : send,
                  style: FilledButton.styleFrom(backgroundColor: green,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5))),
                  child: const Text('发送'))),
            ]),
          ),
        )),
      ]),
    );
  }
}

class Bubble extends StatelessWidget {
  const Bubble(this.text, {super.key, this.mine = false});
  final String text;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final color = mine ? bubbleGreen : Colors.white;
    return Padding(padding: const EdgeInsets.only(bottom: 16), child: Row(
      textDirection: mine ? TextDirection.rtl : TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Avatar(mine: mine), const SizedBox(width: 10),
        Flexible(child: GestureDetector(
          onLongPress: () => Clipboard.setData(ClipboardData(text: text)),
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(top: 16, left: mine ? null : -4, right: mine ? -4 : null,
              child: Transform.rotate(angle: .7854, child: Container(width: 9, height: 9, color: color))),
            Container(constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .65),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(5)),
              child: Text(text, style: const TextStyle(fontSize: 17, height: 1.34, color: Colors.black))),
          ]),
        )),
      ],
    ));
  }
}
