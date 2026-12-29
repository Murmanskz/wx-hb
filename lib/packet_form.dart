import 'package:flutter/material.dart';
import 'appearance.dart';

enum Cover {
  classic('经典', Color(0xffdb5543), Color(0xffab3329), Icons.local_florist_outlined),
  stars('星夜', Color(0xff50549b), Color(0xff25234d), Icons.auto_awesome),
  spring('春日', Color(0xffba5268), Color(0xff832b49), Icons.spa_outlined);

  const Cover(this.label, this.top, this.base, this.icon);
  final String label;
  final Color top;
  final Color base;
  final IconData icon;
  Color shade(bool night) => night ? Color.alphaBlend(Colors.black26, top) : top;
}

class Packet {
  Packet({required this.cents, this.greeting = '恭喜发财，大吉大利',
      this.cover = Cover.classic, this.mine = false, this.peerName = '小明'});
  String peerName;
  bool demo = true;
  final int cents;
  final String greeting;
  final Cover cover;
  final bool mine;
  DateTime? received;
  bool get claimed => received != null;
  String get amount => money(cents);
  String get sender => mine ? '我' : peerName;
  String get recipient => mine ? peerName : '我';
}

String money(int cents) => '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

int? parseAmount(String raw) {
  if (!RegExp(r'^[0-9]{1,3}(\.[0-9]{1,2})?$').hasMatch(raw)) return null;
  final parts = raw.split('.');
  final cents = int.parse(parts.first) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  return cents >= 1 && cents <= 20000 ? cents : null;
}

class PacketForm extends StatefulWidget {
  const PacketForm({super.key, this.incoming = false, this.peerName = '小明',this.demo = true});
  final String peerName;
  final bool demo;
  final bool incoming;
  @override
  State<PacketForm> createState() => _PacketFormState();
}

class _PacketFormState extends State<PacketForm> {
  String amount = '';
  String greeting = '';
  Cover cover = Cover.classic;
  bool confirming = false;

  Future<void> submit() async {
    final cents = parseAmount(amount);
    if (confirming || cents == null) return;
    confirming = true;
    FocusScope.of(context).unfocus();
    final packet = Packet(cents: cents, mine: !widget.incoming, cover: cover,
        greeting: greeting.trim().isEmpty ? '恭喜发财，大吉大利' : greeting.trim());
    if (!widget.incoming) {
      final accepted = await showModalBottomSheet<bool>(
        context: context, useSafeArea: true, isScrollControlled: true,
        backgroundColor: context.surface,
        builder: (_) => _DemoKeypad(packet.amount),
      );
      confirming = false;
      if (!mounted || accepted != true || ModalRoute.of(context)?.isCurrent != true) return;
    }
    if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context, packet);
  }

  @override
  Widget build(BuildContext context) {
    final cents = parseAmount(amount);
    final invalid = amount.isNotEmpty && cents == null;
    return Scaffold(
      appBar: AppBar(title: Text(widget.incoming ? '模拟收到红包' : '发模拟红包'),
          leading: CloseButton(onPressed: () => Navigator.pop(context))),
      body: SafeArea(child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        children: [
          Text('${widget.incoming ? '来自' : '发给'}${widget.peerName} · ${widget.demo ? '本机演示' : '局域网模拟'}',
              style: TextStyle(color: context.hint, fontSize: 13)),
          const SizedBox(height: 12),
          TextField(keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next, textAlign: TextAlign.end,
            onChanged: (value) => setState(() => amount = value),
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500, color: context.ink),
            decoration: InputDecoration(filled: true, fillColor: context.field,
              prefixIcon: const Padding(padding: EdgeInsets.all(16), child: Text('金额', style: TextStyle(fontSize: 16))),
              suffixText: ' 元', hintText: '0.00',
              border: const OutlineInputBorder(borderSide: BorderSide.none,borderRadius: BorderRadius.all(Radius.circular(8))))),
          const SizedBox(height: 6),
          Text(invalid ? '请输入 0.01 至 200.00 元，最多两位小数' : '单个模拟红包上限 200 元',
            style: TextStyle(fontSize: 12, color: invalid ? Theme.of(context).colorScheme.error : context.hint)),
          const SizedBox(height: 16),
          TextField(maxLength: 20, onChanged: (value) => greeting = value,
            decoration: InputDecoration(hintText: '恭喜发财，大吉大利', filled: true, fillColor: context.field,
              border: const OutlineInputBorder(borderSide: BorderSide.none,borderRadius: BorderRadius.all(Radius.circular(8))))),
          const SizedBox(height: 10),
          const Text('红包封面', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
          const SizedBox(height: 12),
          Row(children: [for (final style in Cover.values) Expanded(child: Semantics(
            selected: style == cover, button: true, child: GestureDetector(
              onTap: () {
                FocusScope.of(context).unfocus();
                setState(() => cover = style);
              },
              child: AnimatedContainer(duration: context.duration(160),
                height: 110, margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(9),
                  gradient: LinearGradient(begin: Alignment.topLeft,end: Alignment.bottomRight,
                    colors: [style.shade(context.night),style.base]),
                  border: Border.all(width: 2,color: style == cover ? const Color(0xffe4ae55) : Colors.transparent)),
                child: Stack(alignment: Alignment.center, children: [
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(style.icon, color: const Color(0xffffdfa3), size: 36),
                    const SizedBox(height: 8), Text(style.label, style: const TextStyle(color: Colors.white)),
                  ]),
                  if (style == cover) const Positioned(right: 4, top: 4, child: Icon(Icons.check_circle,
                      size: 17,color: Color(0xffffdfa3))),
                ]),
              ),
            ),
          ))]),
          const SizedBox(height: 26),
          Center(child: FittedBox(child: Text('¥ ${money(cents ?? 0)}',
              style: TextStyle(fontSize: 44, fontWeight: FontWeight.w600, color: context.ink)))),
          const SizedBox(height: 16),
          Center(child: FilledButton(onPressed: cents == null ? null : submit,
              style: FilledButton.styleFrom(backgroundColor: const Color(0xffcb4638), foregroundColor: Colors.white,
                minimumSize: const Size(184, 46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7))),
              child: Text(widget.incoming ? '生成收到的红包' : '塞钱进红包',style: const TextStyle(fontSize: 16)))),
          const SizedBox(height: 16),
          Center(child: Text('仅供模拟，不涉及真实资金',style: TextStyle(color: context.hint,fontSize: 13))),
        ],
      )),
    );
  }
}

class _DemoKeypad extends StatefulWidget {
  const _DemoKeypad(this.amount);
  final String amount;
  @override
  State<_DemoKeypad> createState() => _DemoKeypadState();
}

class _DemoKeypadState extends State<_DemoKeypad> {
  // 只记录每一位是否匹配公开的演示序列，不保存输入的数字。
  final matches = <bool>[];
  bool wrong = false;
  void press(int digit) {
    if (matches.length == 6 || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() {
      wrong = false;
      if (digit < 0) {
        if (matches.isNotEmpty) matches.removeLast();
      } else {
        matches.add(digit == matches.length + 1);
        if (matches.length == 6 && matches.contains(false)) {
          matches.clear();
          wrong = true;
        }
      }
    });
    if (matches.length == 6) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => SafeArea(child: SingleChildScrollView(child: Column(
    mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        IconButton(tooltip: '取消确认',icon: const Icon(Icons.close),onPressed: () => Navigator.pop(context)),
        const Expanded(child: Center(child: Text('模拟红包确认',style: TextStyle(fontSize: 17,fontWeight: FontWeight.w600)))),
        const SizedBox(width: 48),
      ]),
      Text('¥ ${widget.amount}',style: const TextStyle(fontSize: 34,fontWeight: FontWeight.w600)),
      const Text('演示码 123456 · 请勿输入真实密码'),
      const SizedBox(height: 14),
      Row(mainAxisAlignment: MainAxisAlignment.center,children: [for (int i = 0; i < 6; i++)
        Container(width: 38,height: 42,alignment: Alignment.center,
            margin: const EdgeInsets.symmetric(horizontal: 2), decoration: BoxDecoration(
              color: Theme.of(context).scaffoldBackgroundColor,borderRadius: BorderRadius.circular(5)),
            child: i < matches.length ? const Icon(Icons.circle,size: 12) : null)]),
      Padding(padding: const EdgeInsets.symmetric(vertical: 8),child: Text(wrong ? '演示码不正确，请重试' : '仅供模拟，不会扣款',
          style: TextStyle(color: wrong ? Theme.of(context).colorScheme.error : context.hint,fontSize: 13))),
      for (final row in const [[1,2,3],[4,5,6],[7,8,9],[-2,0,-1]])
        Row(children: [for (final digit in row) Expanded(child: SizedBox(height: 52,
          child: digit == -2 ? null : InkWell(onTap: () => press(digit), child: Center(child: digit < 0
              ? const Icon(Icons.backspace_outlined,semanticLabel: '退格')
              : Text('$digit',style: const TextStyle(fontSize: 24))))))]),
    ],
  )));
}
