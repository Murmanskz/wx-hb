import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'appearance.dart';

const _gold = Color(0xffffdfa3);
const _red = Color(0xffd95843);
const _greeting = '恭喜发财，大吉大利';
const _entry = Duration(milliseconds: 210);
const _opening = Duration(milliseconds: 820);

class PacketCard extends StatelessWidget {
  const PacketCard({super.key, required this.claimed, required this.onClaim});
  final bool claimed;
  final VoidCallback onClaim;

  void showPacket(BuildContext context) {
    FocusScope.of(context).unfocus();
    final reduce = MediaQuery.disableAnimationsOf(context);
    showGeneralDialog<void>(
      context: context, barrierDismissible: true, barrierLabel: '关闭模拟红包',
      barrierColor: const Color(0x99000000),
      transitionDuration: reduce ? Duration.zero : _entry,
      transitionBuilder: (_, animation, __, child) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: Tween(begin: .92, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation), child: child),
      ),
      pageBuilder: (_, __, ___) => _Envelope(claimed, onClaim),
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    color: context.night
        ? (claimed ? const Color(0xff69492e) : const Color(0xffa85218))
        : (claimed ? const Color(0xfff7ca92) : const Color(0xfffa9d3b)),
    borderRadius: BorderRadius.circular(6), clipBehavior: Clip.antiAlias,
    child: InkWell(onTap: () => showPacket(context), child: SizedBox(width: 232,
      child: DefaultTextStyle(style: TextStyle(color: context.night ? const Color(0xffffebd8)
          : claimed ? const Color(0xff704619) : Colors.white, fontSize: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.all(12), child: Row(children: [
            Container(width: 32, height: 42, alignment: Alignment.center,
              decoration: BoxDecoration(color: _red, borderRadius: BorderRadius.circular(4)),
              child: Icon(claimed ? Icons.drafts : Icons.paid, color: _gold, size: 19)),
            const SizedBox(width: 9),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text(_greeting),
              if (claimed) const Text('已领取', style: TextStyle(fontSize: 13)),
            ])),
          ])),
          const Divider(height: 1, thickness: .5, color: Colors.white30),
          const Padding(padding: EdgeInsets.fromLTRB(12, 4, 12, 5),
              child: Text('模拟红包', style: TextStyle(fontSize: 11))),
        ]),
      ),
    )),
  );
}

class _Envelope extends StatefulWidget {
  const _Envelope(this.claimed, this.onClaim);
  final bool claimed;
  final VoidCallback onClaim;
  @override
  State<_Envelope> createState() => _EnvelopeState();
}

class _EnvelopeState extends State<_Envelope> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(vsync: this, duration: _opening,
      value: widget.claimed ? 1.0 : 0.0);

  Future<void> open() async {
    if (controller.isAnimating || controller.isCompleted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = 1;
    } else {
      await controller.forward();
    }
    if (mounted && ModalRoute.of(context)?.isCurrent == true) widget.onClaim();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(child: Center(
    child: Material(type: MaterialType.transparency, child: FittedBox(
      fit: BoxFit.scaleDown, child: SizedBox(width: 326, height: 500,
        child: Column(children: [
          const SizedBox(height: 8),
          ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(
            width: 292, height: 420,
            child: AnimatedBuilder(animation: controller, builder: (_, __) {
              final t = controller.value;
              final split = const Interval(.60, 1, curve: Curves.easeOutCubic).transform(t);
              final turn = const Interval(0, .60, curve: Curves.easeInOut).transform(t);
              return Stack(fit: StackFit.expand, children: [
                if (split > 0) ColoredBox(color: context.night ? const Color(0xff241f1c) : const Color(0xfffffaf0), child: Column(
                  mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('小明的模拟红包', style: TextStyle(fontSize: 18, color: context.ink)),
                    const SizedBox(height: 12), Text(_greeting, style: TextStyle(color: context.ink)), const SizedBox(height: 28),
                    Text('8.88', style: TextStyle(color: context.night ? _gold : const Color(0xff926620), fontSize: 56,
                        fontWeight: FontWeight.w500)),
                    Text('元 · 仅供模拟，无实际金额', style: TextStyle(color: context.ink)),
                  ],
                )),
                if (split < 1) ...[
                  Positioned(top: 212 + 210 * split, left: 0, right: 0, height: 210,
                    child: ColoredBox(color: context.night ? const Color(0xff812d26) : const Color(0xffc94735), child: const Center(
                      child: Padding(padding: EdgeInsets.only(top: 118),
                        child: Text('模拟红包 · 无实际金额', style: TextStyle(color: _gold, fontSize: 13))),
                    ))),
                  Positioned(top: -284 * split, left: 0, right: 0, height: 284,
                    child: Container(decoration: BoxDecoration(color: context.night ? const Color(0xffa63f32) : _red,
                      borderRadius: const BorderRadius.vertical(bottom: Radius.elliptical(146, 72)),
                      boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 3))]),
                      child: const Column(children: [
                        SizedBox(height: 68),
                        Text('小明发来的模拟红包', style: TextStyle(color: _gold, fontSize: 17)),
                        SizedBox(height: 24),
                        Text(_greeting, style: TextStyle(color: _gold, fontSize: 23)),
                      ]),
                    )),
                  Positioned(top: 233 - split * 330, left: 102, width: 88, height: 88,
                    child: Transform(alignment: Alignment.center,
                      transform: Matrix4.identity()..setEntry(3, 2, .001)..rotateY(4 * math.pi * turn),
                      child: Material(shape: const CircleBorder(side: BorderSide(color: Color(0xffe8b869), width: 4)),
                        elevation: 4, color: _gold, child: InkWell(customBorder: const CircleBorder(),
                          onTap: open, child: const Center(child: Text('开',
                            style: TextStyle(fontSize: 38, color: Color(0xff51341e))))),
                      ),
                    )),
                ],
              ]);
            }),
          )),
          const SizedBox(height: 18),
          IconButton(tooltip: '关闭', onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.cancel_outlined, color: Colors.white70, size: 32)),
        ]),
      ),
    )),
  ));
}
