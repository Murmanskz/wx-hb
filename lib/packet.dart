import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'appearance.dart';
import 'packet_form.dart';

const _gold = Color(0xffffdfa3);

class PacketCard extends StatelessWidget {
  const PacketCard({super.key, required this.packet, required this.onTap, required this.onTools});
  final Packet packet;
  final VoidCallback onTap;
  final VoidCallback? onTools;

  @override
  Widget build(BuildContext context) {
    final decorated = packet.cover != Cover.classic;
    final fortune = packet.cover == Cover.fortune;
    final claimed = packet.claimed;
    final background = context.night
        ? (claimed ? const Color(0xffb47433) : const Color(0xffe18d35))
        : (claimed ? const Color(0xfff5c68c) : const Color(0xfffa9d3b));
    final ink = claimed
        ? (context.night ? const Color(0xfff2bf86) : const Color(0xff865127))
        : const Color(0xfffff6ea);
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return GestureDetector(
      onTap: onTap, onLongPress: onTools, behavior: HitTestBehavior.opaque,
      child: SizedBox(width: 234, child: LayoutBuilder(builder: (context, box) {
        // 参考图以 120px 头像对应 40dp；正文和挂饰共享坐标系，不分栏。
        final w = box.maxWidth;
        final k = w / 234;
        final large = scale > 1.12 || w < 220;
        final bodyHeight = large ? math.max(86.0, 74 * scale + 20) : 86.0;
        final artHeight = (fortune ? 124 : 104) * k;
        final top = decorated ? math.max(0.0, (artHeight - bodyHeight) / 2) : 0.0;
        final head = bodyHeight - (large ? 16 * scale + 6 : 22);
        final artWidth = fortune ? 78 * k : artHeight * .75;
        final mark = ValueKey('packet-art-${packet.cover.name}');
        return SizedBox(height: bodyHeight + 2 * top, child: Stack(clipBehavior: Clip.none, children: [
          Positioned(top: top + 16, left: packet.mine ? null : -3.5, right: packet.mine ? -3.5 : null,
            child: Transform.rotate(angle: math.pi / 4, child: Container(width: 9, height: 9,
              decoration: BoxDecoration(color: background,borderRadius: BorderRadius.circular(1.5))))),
          Positioned.fill(top: top, bottom: top, child: ClipRRect(
            key: const ValueKey('packet-body'), borderRadius: BorderRadius.circular(4),
            child: Stack(fit: StackFit.expand, children: [
              ColoredBox(color: background),
              if (decorated) ...[
                // 书法底纹单独取原画中间的“涨”，不把整张原画压扁成横幅。
                if (fortune) Image.asset('assets/covers/fortune_wash.png',fit:BoxFit.cover)
                else Positioned.fill(left: w*.24, child: packet.art(alignment: const Alignment(0,-.34))),
                DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                  colors: [background,background,background.withValues(alpha:.53),background.withValues(alpha:.38)],
                  stops: const [0,.36,.64,1]))),
              ],
            ]))),
          if (decorated) Positioned(right: fortune ? 0 : 7*k, top: (bodyHeight+2*top-artHeight)/2,
            width: artWidth, height: artHeight, child: fortune
              ? Image.asset('assets/covers/fortune_card.png', key: mark, fit: BoxFit.contain)
              : ClipRRect(key: mark, borderRadius: BorderRadius.circular(4), child: packet.art(fit: BoxFit.contain))),
          if (decorated) Positioned(left: 45*k, right: 10*k, top: top+11, bottom: top+4,
            child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(3),
              gradient: LinearGradient(colors: [background.withValues(alpha:0),
                background.withValues(alpha:fortune ? .28 : .52),background.withValues(alpha:0)],
                stops: const [0,.83,1])))),
          Positioned(left: 16*k, top: top + (head-40)/2,
            child: Opacity(opacity: claimed ? .65 : 1,child: _TinyPacket(opened: claimed))),
          Positioned(left: 57*k, right: 10*k, top: top, height: head,
            child: Column(mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(packet.greeting, maxLines: large ? 2 : 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ink, fontSize: 16, height: 1.25, fontWeight: FontWeight.w500,
                    letterSpacing: .75, shadows: decorated ? const [Shadow(color: Colors.black26, blurRadius: 2)] : null)),
                if (claimed) Text('已领取', style: TextStyle(fontSize: 12, height: 1.45, color: ink)),
              ])),
          Positioned(top: top+head, left: 12*k, right: 12*k,
            child: const Divider(height: .5, thickness: .5, color: Color(0x1f633307))),
          Positioned(top: top+head, bottom: top, left: 12*k,right: 12*k,
            child: Align(alignment: Alignment.centerLeft, child: Text('模拟红包', maxLines: 1,
              style: TextStyle(fontSize: 11, height: 1.1, color: ink.withValues(alpha: .76))))),
        ]));
      })),
    );
  }
}

class _TinyPacket extends StatelessWidget {
  const _TinyPacket({this.opened=false});
  final bool opened;
  @override
  Widget build(BuildContext context) => SizedBox(width:32,height:40,child:DecoratedBox(
    decoration:BoxDecoration(color:opened?const Color(0xff994c27):const Color(0xffdf4948),
        borderRadius:BorderRadius.circular(1.5)),
    child:Stack(alignment:Alignment.topCenter,children:[
      Container(height:opened?14:19,decoration:BoxDecoration(color:opened?const Color(0xffbc8661):const Color(0xfffa524f),
          borderRadius:const BorderRadius.vertical(top:Radius.circular(1.5),bottom:Radius.elliptical(16,5)))),
      Positioned(top:opened?12:13.5,child:CircleAvatar(radius:5,backgroundColor:opened?_gold:const Color(0xffffca54),
          child:const Text('¥',textScaler:TextScaler.noScaling,style:TextStyle(fontSize:8,height:1,color:Color(0xff945520))))),
    ])));
}

class ReceiptNotice extends StatelessWidget {
  const ReceiptNotice({super.key,required this.text,required this.onTap});
  final String text;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tooltip(message:'查看领取详情',child:GestureDetector(onTap:onTap,
    child:Container(padding:const EdgeInsets.symmetric(vertical:4,horizontal:7),
      decoration:BoxDecoration(color:context.night?const Color(0xff242424):const Color(0xffdedede),
        borderRadius:BorderRadius.circular(4)),
      child:Row(mainAxisSize:MainAxisSize.min,children:[
        const SizedBox(width:13,height:16,child:FittedBox(child:_TinyPacket())),const SizedBox(width:7),
        Flexible(child:Text.rich(TextSpan(children:[
          TextSpan(text:text.substring(0,text.length-2)),
          TextSpan(text:'红包',style:TextStyle(color:context.night?const Color(0xffffa54d):const Color(0xffac500a))),
        ]),style:TextStyle(color:context.night?const Color(0xffaaaaaa):const Color(0xff595959),fontSize:13))),
      ]))));
}

void showEnvelope(BuildContext context, Packet packet, {required bool slow,
    bool replay = false, VoidCallback? onClaim}) {
  final details = !replay && (packet.mine || packet.claimed);
  showGeneralDialog<void>(
    context: context, barrierDismissible: true, barrierLabel: '关闭模拟红包',
    barrierColor: const Color(0x99000000), transitionDuration: context.duration(260),
    transitionBuilder: (_, animation, __, child) {
      final ease = animation.drive(CurveTween(curve: motion));
      if (details) {
        return SlideTransition(position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(ease), child: child);
      }
      return FadeTransition(opacity: ease, child: ScaleTransition(
          scale: Tween(begin: .92, end: 1.0).animate(ease), child: child));
    },
    pageBuilder: (_, __, ___) => details ? _Details(packet) : _Envelope(packet, slow, replay, onClaim),
  );
}

const _vermillion = Color(0xffef5544);

class _Envelope extends StatefulWidget {
  const _Envelope(this.packet, this.slow, this.replay, this.onClaim);
  final Packet packet;
  final bool slow;
  final bool replay;
  final VoidCallback? onClaim;
  @override
  State<_Envelope> createState() => _EnvelopeState();
}

class _EnvelopeState extends State<_Envelope> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(vsync: this,
      duration: Duration(milliseconds: widget.slow ? 3680 : 1840));

  @override
  void initState() {
    super.initState();
    if (widget.replay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) open();
      });
    }
  }

  Future<void> open() async {
    if (controller.isAnimating || controller.isCompleted || ModalRoute.of(context)?.isCurrent != true) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = 1;
    } else {
      await controller.forward();
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (!widget.replay && !widget.packet.claimed) widget.onClaim?.call();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final packet = widget.packet;
    final travel = MediaQuery.sizeOf(context).height / 2 + 320;
    return AnimatedBuilder(animation: controller,
      child: RepaintBoundary(child: _Flap(packet)),
      builder: (context, flap) {
        final t = controller.value;
        // 轻压、持续翻转、落定，再分离封套；金额只在分离阶段出现。
        final turn = const Interval(.055, .615, curve: Curves.easeInOut).transform(t);
        final angle = turn * math.pi * 6;
        final press = math.sin(math.pi * math.min(1.0, t / .11));
        final split = const Interval(.67, 1, curve: Cubic(.45, 0, .18, 1)).transform(t);
        final reveal = const Interval(.67, 1, curve: Curves.easeOutCubic).transform(t);
        return Stack(fit: StackFit.expand, children: [
          if (reveal > 0) IgnorePointer(ignoring: t < 1, child: Opacity(opacity: reveal,
            child: Transform.translate(offset: Offset(0, 56 * (1 - reveal)),
              child: _Details(packet, replay: widget.replay)))),
          if (t < 1) DefaultTextStyle(style: const TextStyle(color: _gold, fontSize: 14),
            child: SafeArea(child: Center(child: FittedBox(fit: BoxFit.scaleDown,
            child: SizedBox(width: 324, height: 542, child: Stack(clipBehavior: Clip.none, children: [
              Positioned(left: 18, width: 288, top: 312 + travel * split, height: 164,
                child: const DecoratedBox(decoration: BoxDecoration(color: _vermillion,
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(10))),
                  child: Align(alignment: Alignment(0, .68), child: Text('模拟红包 · 无实际金额',
                      style: TextStyle(color: _gold, fontSize: 13))))),
              Positioned(left: 18, width: 288, top: 4 - travel * split, height: 376,
                child: flap!),
              Positioned(top: 335 - travel * split, left: 117, width: 90, height: 90,
                child: Transform.scale(scale: 1 - press * .085,
                  child: _Seal(angle: angle, icon: packet.cover.icon,
                    onTap: controller.isAnimating ? null : open))),
              Positioned(top: 490, left: 138, child: Opacity(opacity: 1 - split,
                child: Material(type: MaterialType.transparency, child: IconButton(tooltip: '关闭',
                  onPressed: () => Navigator.pop(context), icon: const Icon(Icons.cancel_outlined,
                    color: Colors.white70, size: 32))))),
            ])),
          )))),
        ]);
      });
  }
}

class _Flap extends StatelessWidget {
  const _Flap(this.packet);
  final Packet packet;
  @override
  Widget build(BuildContext context) {
    final decorated = packet.cover != Cover.classic;
    return PhysicalShape(clipper: const _ArcClip(34, roundedTop: true),
      clipBehavior: Clip.antiAlias, color: _vermillion, elevation: 2,
      shadowColor: const Color(0x88381207), child: Stack(fit: StackFit.expand, children: [
        if (decorated) ...[
          packet.art(),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Colors.transparent, Color(0x990e0600), Color(0xb30e0600), Colors.transparent],
            stops: [0, .22, .55, .95]))),
        ],
        Padding(padding: const EdgeInsets.fromLTRB(18, 62, 18, 58), child: Column(children: [
          _PacketAvatar(packet, size: 44),
          const SizedBox(height: 14),
          FittedBox(fit: BoxFit.scaleDown, child: Text('${packet.sender}发来的模拟红包',
              style: const TextStyle(color: _gold, fontSize: 17))),
          const SizedBox(height: 24),
          Expanded(child: Text(packet.greeting, textAlign: TextAlign.center, maxLines: 3,
              overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 23,
              fontWeight: FontWeight.w500, color: _gold))),
        ])),
      ]));
  }
}

class _Seal extends StatelessWidget {
  const _Seal({required this.angle, required this.icon, this.onTap});
  final double angle;
  final IconData icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final front = math.cos(angle) >= 0;
    return Semantics(button: true, label: onTap == null ? '正在拆模拟红包' : '开',
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap,
        child: Transform(alignment: Alignment.center,
          transform: Matrix4.identity()..setEntry(3, 2, .001)..rotateY(angle),
          child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle,
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: front ? const [Color(0xffffe5ae), Color(0xfff3d195), Color(0xffeac17f)]
                            : const [Color(0xffdfad62), Color(0xfff5d99b)]),
            border: Border.all(color: const Color(0xfff6d693), width: 2),
            boxShadow: const [BoxShadow(color: Color(0xffc39252), offset: Offset(0, 2)),
              BoxShadow(color: Color(0x402e140a), blurRadius: 6, offset: Offset(0, 4))]),
            child: Center(child: front ? const Text('开', style: TextStyle(fontSize: 38,
              fontWeight: FontWeight.w500, color: Color(0xff624421))) :
              Icon(icon, size: 37, color: const Color(0xffad7432)))))));
  }
}

class _PacketAvatar extends StatelessWidget {
  const _PacketAvatar(this.packet, {required this.size, this.recipient = false});
  final Packet packet;
  final double size;
  final bool recipient;
  @override
  Widget build(BuildContext context) {
    final mine = recipient ? !packet.mine : packet.mine;
    final bytes = recipient ? packet.recipientAvatar : packet.senderAvatar;
    final icon = Icon(mine ? Icons.landscape_rounded : Icons.pets_rounded,
        size: size * .65, color: Colors.white);
    return Container(width: size, height: size, clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: mine ? const Color(0xff538879) : const Color(0xffd98b5a),
        borderRadius: BorderRadius.circular(size * .1)),
      child: bytes == null || bytes.isEmpty ? icon : Image.memory(bytes, fit: BoxFit.cover,
        cacheWidth: 160, errorBuilder: (_, __, ___) => icon));
  }
}

class _ArcClip extends CustomClipper<Path> {
  const _ArcClip(this.depth, {this.roundedTop = false});
  final double depth;
  final bool roundedTop;
  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final r = roundedTop ? 10.0 : 0.0;
    return Path()..moveTo(0, r)..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(w - r, 0)..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, h - depth)..quadraticBezierTo(w / 2, h + depth, 0, h - depth)..close();
  }
  @override
  bool shouldReclip(_ArcClip oldClipper) => depth != oldClipper.depth || roundedTop != oldClipper.roundedTop;
}

class _Details extends StatefulWidget {
  const _Details(this.packet, {this.replay = false});
  final Packet packet;
  final bool replay;
  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  bool expanded = false;
  Packet get packet => widget.packet;
  bool get decorated => packet.cover != Cover.classic;
  void toggle() => setState(() => expanded = !expanded);

  String timeLabel(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time.month)}-${two(time.day)} ${two(time.hour)}:${two(time.minute)}';
  }

  Widget banner(double width) {
    final top = MediaQuery.paddingOf(context).top;
    final height = decorated ? (expanded ? width * 1.65 : width * .985) : width * .341;
    final depth = width * (decorated ? .095 : .129);
    return AnimatedContainer(curve: motion, duration: context.duration(360),
      height: math.max(height, top + 48 + depth), width: double.infinity,
      child: Stack(fit: StackFit.expand, children: [
        ClipPath(clipper: _ArcClip(depth), child: ColoredBox(color: decorated ? _gold : _vermillion)),
        if (decorated) ...[
          Padding(padding: const EdgeInsets.only(bottom: 1.3), child: ClipPath(clipper: _ArcClip(depth),
            child: Stack(fit: StackFit.expand, children: [packet.art(),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [Colors.black45, Colors.transparent], stops: [0, .32]))),
            ]))),
          Positioned(bottom: 5, left: 0, right: 0, child: Center(child: IconButton(
            tooltip: expanded ? '收起封面' : '展开封面', onPressed: toggle,
            icon: DecoratedBox(decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(16)),
              child: SizedBox(width: 52, height: 23, child: AnimatedRotation(turns: expanded ? .5 : 0,
                duration: context.duration(220), child: const Icon(Icons.keyboard_arrow_down, color: Colors.white, size: 22)))),
          ))),
        ],
        Positioned(top: top, left: 0, right: 0, child: Row(children: [
          const BackButton(color: Colors.white), const Spacer(),
          PopupMenuButton<String>(tooltip: '红包信息', icon: const Icon(Icons.more_horiz, color: Colors.white),
            itemBuilder: (_) => [
              PopupMenuItem<String>(enabled: false, child: Text('封面：${packet.coverName}')),
              if (packet.sentAt != null) PopupMenuItem<String>(enabled: false,
                  child: Text('发送时间：${timeLabel(packet.sentAt!)}')),
              if (decorated) PopupMenuItem<String>(value: 'toggle',child: Text(expanded ? '收起封面' : '展开封面')),
              const PopupMenuItem<String>(enabled: false,child: Text('模拟红包 · 无实际金额')),
            ], onSelected: (_) => toggle()),
        ])),
      ]));
  }

  Widget receipt(DateTime? time, Color secondary) {
    final sent = packet.sentAt;
    final elapsed = time != null && sent != null ? time.difference(sent).inMinutes : -1;
    final duration = elapsed > 0 ? '，${elapsed}分钟被领完' : '';
    final summary = widget.replay ? '仅回放，不改变领取状态' : time == null ? '等待对方领取' :
        '1个红包共${packet.amount}元$duration';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        child: Text(summary, style: TextStyle(fontSize: 13, color: secondary))),
      Divider(height: 1, thickness: .5, color: Theme.of(context).dividerColor),
      if (time != null && !widget.replay) Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(children: [
          _PacketAvatar(packet, recipient: true, size: 38), const SizedBox(width: 11),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(packet.recipient, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.ink, fontSize: 16)),
            Text(timeLabel(time), style: TextStyle(color: secondary, fontSize: 12)),
          ])),
          Text('${packet.amount}元',style: TextStyle(fontSize: 15, color: context.ink)),
        ])),
      if (time != null && !widget.replay) Divider(height: 1, thickness: .5, color: Theme.of(context).dividerColor),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final night = context.night;
    final background = night ? const Color(0xff191919) : Colors.white;
    final secondary = night ? const Color(0xff888888) : const Color(0xff777777);
    final gold = night ? const Color(0xffcaa16a) : const Color(0xffab7c43);
    final width = math.min(MediaQuery.sizeOf(context).width, 520.0);
    return Scaffold(backgroundColor: background, body: ColoredBox(color: background,
      child: SafeArea(top: false, child: SingleChildScrollView(child: Column(children: [
        banner(width),
        if (decorated) Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 19),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('封面来自  ', style: TextStyle(fontSize: 13, color: secondary)),
            Flexible(child: Text(packet.coverName, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: night ? const Color(0xff90a0ba) : const Color(0xff576b95), fontSize: 13))),
          ])) else SizedBox(height: width * .14),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16),child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _PacketAvatar(packet, size: 21), const SizedBox(width: 7),
          Flexible(child: Text('${packet.sender}发出的红包', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: context.ink, fontSize: 17, fontWeight: FontWeight.w500))),
          const SizedBox(width: 5),
          Container(decoration: BoxDecoration(border: Border.all(color: gold, width: .7),
              borderRadius: BorderRadius.circular(2)), padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(widget.replay ? '回放' : '模拟', style: TextStyle(fontSize: 10, color: gold))),
        ])),
        Padding(padding: const EdgeInsets.fromLTRB(20, 6, 20, 14), child: Text(packet.greeting,
          textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: secondary))),
        FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(packet.amount, style: TextStyle(fontSize: 54, height: 1.08, fontWeight: FontWeight.w600, color: gold)),
            const SizedBox(width: 3), Text('元', style: TextStyle(fontSize: 15, color: gold)),
          ])),
        SizedBox(height: width * .113),
        ValueListenableBuilder<DateTime?>(valueListenable: packet.receivedAt,
          builder: (_, time, __) => receipt(time, secondary)),
        Padding(padding: const EdgeInsets.symmetric(vertical: 30), child: Text('模拟红包 · 无实际金额',
          style: TextStyle(fontSize: 12, color: secondary))),
      ]))),
    ));
  }
}
