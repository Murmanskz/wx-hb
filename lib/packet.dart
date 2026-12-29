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
    final claimed = packet.claimed;
    final cover = packet.cover;
    final background = context.night
        ? (claimed ? const Color(0xff69492e) : const Color(0xffa85218))
        : (claimed ? const Color(0xfff7ca92) : const Color(0xfff59b39));
    return Material(color: background, borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias, child: InkWell(onTap: onTap, onLongPress: onTools,
        child: SizedBox(width: 232, child: DefaultTextStyle(
          style: TextStyle(color: context.night ? const Color(0xffffebd8)
              : claimed ? const Color(0xff704619) : Colors.white, fontSize: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.all(12), child: Row(children: [
              Container(width: 32, height: 42, alignment: Alignment.center,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(4),
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                      colors: [cover.shade(context.night), cover.base])),
                child: Icon(claimed ? Icons.drafts : cover.icon, color: _gold, size: 19)),
              const SizedBox(width: 9),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(packet.greeting, maxLines: 2, overflow: TextOverflow.ellipsis),
                if (claimed) const Text('已领取', style: TextStyle(fontSize: 13)),
              ])),
            ])),
            const Divider(height: 1, thickness: .5, color: Colors.white30),
            const Padding(padding: EdgeInsets.fromLTRB(12, 4, 12, 5),
                child: Text('模拟红包', style: TextStyle(fontSize: 11))),
          ]),
        )),
      ));
  }
}

void showEnvelope(BuildContext context, Packet packet, {required bool slow,
    bool replay = false, VoidCallback? onClaim}) {
  final details = !replay && (packet.mine || packet.claimed);
  showGeneralDialog<void>(
    context: context, barrierDismissible: true, barrierLabel: '关闭模拟红包',
    barrierColor: const Color(0x99000000), transitionDuration: context.duration(210),
    transitionBuilder: (_, animation, __, child) {
      final ease = animation.drive(CurveTween(curve: motion));
      if (details) {
        return SlideTransition(position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(ease), child: child);
      }
      return FadeTransition(opacity: ease, child: ScaleTransition(
          scale: Tween(begin: .91, end: 1.0).animate(ease), child: child));
    },
    pageBuilder: (_, __, ___) => details ? _Details(packet) : _Envelope(packet, slow, replay, onClaim),
  );
}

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
      duration: Duration(milliseconds: widget.slow ? 1640 : 820));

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
    if (controller.isAnimating || controller.isCompleted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = 1;
    } else {
      await controller.forward();
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (!widget.replay) widget.onClaim?.call();
    setState(() {});
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final packet = widget.packet;
    final cover = packet.cover;
    final travel = MediaQuery.sizeOf(context).height / 2 + 260;
    return AnimatedBuilder(animation: controller, builder: (context, _) {
      final t = controller.value;
      final split = const Interval(.54, 1, curve: Curves.easeOutCubic).transform(t);
      final turn = const Interval(.05, .58, curve: Curves.easeInOut).transform(t);
      final shrink = 1 - .06 * math.sin(math.pi * math.min(1.0, t / .15));
      final angle = turn * math.pi * 4;
      return Stack(fit: StackFit.expand, children: [
        if (split > 0) IgnorePointer(ignoring: t < 1, child: Opacity(opacity: split,
          child: Transform.translate(offset: Offset(0, 48 * (1 - split)),
            child: _Details(packet, replay: widget.replay)))),
        if (t < 1) DefaultTextStyle(style: const TextStyle(fontSize: 14, color: _gold),
          child: SafeArea(child: Center(child: FittedBox(fit: BoxFit.scaleDown,
          child: SizedBox(width: 312, height: 496, child: Stack(clipBehavior: Clip.none, children: [
            Positioned(left: 10, width: 292, top: 204 + travel * split, height: 222,
              child: DecoratedBox(decoration: BoxDecoration(color: cover.base,
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12))),
                child: const Align(alignment: Alignment(0, .68), child: Text('模拟红包 · 无实际金额',
                    style: TextStyle(color: _gold, fontSize: 13))))),
            Positioned(left: 10, width: 292, top: 6 - travel * split, height: 278,
              child: DecoratedBox(decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: [cover.shade(context.night), cover.base]),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(12),bottom: Radius.elliptical(146, 74)),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 3))]),
                child: DefaultTextStyle(style: const TextStyle(color: _gold, fontSize: 17), child: Stack(children: [
                  Positioned(right: -14, top: -14, child: Icon(cover.icon, size: 132, color: Colors.white10)),
                  Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20),child: Column(children: [
                    const SizedBox(height: 44),
                    _SenderIcon(packet.mine), const SizedBox(height: 12),
                    FittedBox(child: Text('${packet.sender}发来的模拟红包')),
                    const SizedBox(height: 20),
                    Flexible(child: Text(packet.greeting, textAlign: TextAlign.center, maxLines: 2,
                        overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 22))),
                    const SizedBox(height: 56),
                  ]))),
                ])),
              )),
            Positioned(top: 232 - travel * split,left: 112,width: 88,height: 88,
              child: Transform(alignment: Alignment.center,
                transform: Matrix4.identity()..setEntry(3, 2, .001)..rotateY(angle),
                child: Transform.scale(scale: shrink, child: Material(
                  shape: const CircleBorder(side: BorderSide(color: Color(0xffe8b869),width: 4)),
                  elevation: 5, color: _gold, child: InkWell(customBorder: const CircleBorder(),onTap: open,
                    child: Center(child: math.cos(angle) < 0
                        ? Icon(cover.icon,size: 36,color: const Color(0xff9e702e))
                        : const Text('开', style: TextStyle(fontSize: 38,color: Color(0xff51341e))))),
                )))),
            Positioned(top: 442,left: 132, child: Opacity(opacity: 1 - split,
              child: Material(type: MaterialType.transparency, child: IconButton(tooltip: '关闭',
                onPressed: () => Navigator.pop(context), icon: const Icon(Icons.cancel_outlined,color: Colors.white70,size: 32))))),
          ])),
        )))),
      ]);
    });
  }
}

class _SenderIcon extends StatelessWidget {
  const _SenderIcon(this.mine);
  final bool mine;
  @override
  Widget build(BuildContext context) => Container(width: 38, height: 38,
    decoration: BoxDecoration(color: mine ? const Color(0xff538879) : const Color(0xffd98b5a),
      border: Border.all(color: Colors.white38),borderRadius: BorderRadius.circular(6)),
    child: Icon(mine ? Icons.landscape_rounded : Icons.pets_rounded,color: Colors.white));
}

class _Details extends StatelessWidget {
  const _Details(this.packet, {this.replay = false});
  final Packet packet;
  final bool replay;
  @override
  Widget build(BuildContext context) {
    final cover = packet.cover;
    final time = packet.received;
    final background = context.night ? const Color(0xff241f1c) : const Color(0xfffffaf0);
    return Scaffold(backgroundColor: background,
      appBar: AppBar(leading: const BackButton(color: _gold),backgroundColor: cover.shade(context.night),
        title: Text(replay ? '动画回放' : '模拟红包详情',style: const TextStyle(color: _gold))),
      body: ColoredBox(color: background, child: SafeArea(top: false, child: SingleChildScrollView(
        child: Column(children: [
          Container(height: 84,width: double.infinity,decoration: BoxDecoration(color: cover.shade(context.night),
            borderRadius: const BorderRadius.vertical(bottom: Radius.elliptical(260, 44))),
            child: Icon(cover.icon,color: _gold,size: 38)),
          const SizedBox(height: 30),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _SenderIcon(packet.mine),const SizedBox(width: 10),
            Flexible(child: Text('${packet.sender}的模拟红包',style: TextStyle(color: context.ink,fontSize: 19))),
          ]),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 28,vertical: 16),
              child: Text(packet.greeting,textAlign: TextAlign.center,style: TextStyle(color: context.hint))),
          const SizedBox(height: 12),
          FittedBox(child: Text(packet.amount,style: TextStyle(fontSize: 56,fontWeight: FontWeight.w500,
              color: context.night ? _gold : const Color(0xff926620)))),
          Text('元 · 仅供模拟，无实际金额',style: TextStyle(color: context.hint)),
          const SizedBox(height: 40),
          const Divider(indent: 22,endIndent: 22),
          ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: _SenderIcon(!packet.mine),title: Text(packet.recipient),
            subtitle: Text(replay ? '仅回放，不改变领取状态' : time == null ? '等待对方领取' :
                '已领取 · ${TimeOfDay.fromDateTime(time).format(context)}'),
            trailing: Text(cover.label,style: TextStyle(color: context.hint))),
          const SizedBox(height: 18),
          if (packet.demo) Text('长按聊天中的红包卡片可打开调试工具', style: TextStyle(fontSize: 12,color: context.hint)),
        ]),
      ))));
  }
}
