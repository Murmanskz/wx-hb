import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'appearance.dart';
import 'media.dart';

void notice(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(milliseconds: 1400)));
}

enum _Panel { none, emoji, more, voice }

class Composer extends StatefulWidget {
  const Composer({super.key, required this.draft, required this.quote,
    required this.keyboardHeight, required this.onPacket, required this.onDraft, required this.cancelQuote, required this.onSend,
    required this.onTool, required this.onVoice});
  final ValueChanged<String> onTool;
  final void Function(String path,int seconds) onVoice;
  final VoidCallback onPacket;
  final double keyboardHeight;
  final String draft;
  final String? quote;
  final ValueChanged<String> onDraft;
  final VoidCallback cancelQuote;
  final ValueChanged<String> onSend;
  @override
  State<Composer> createState() => ComposerState();
}

class ComposerState extends State<Composer> {
  late final input = TextEditingController(text: widget.draft);
  final focus = FocusNode();
  _Panel panel = _Panel.none;
  bool get expanded => panel == _Panel.emoji || panel == _Panel.more;
  bool get voice => panel == _Panel.voice;

  @override
  void initState() {
    super.initState();
    input.addListener(changed);
    focus.addListener(focusChanged);
  }

  void changed() => widget.onDraft(input.text);
  void focusChanged() {
    if (focus.hasFocus && expanded) setState(() => panel = _Panel.none);
  }

  @override
  void dispose() {
    focus.dispose();
    input.dispose();
    super.dispose();
  }

  void dismiss() {
    focus.unfocus();
    if (panel != _Panel.none) setState(() => panel = _Panel.none);
  }

  void keyboard() {
    setState(() => panel = _Panel.none);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && panel == _Panel.none) focus.requestFocus();
    });
  }

  void toggle(_Panel next) {
    if (panel == next) {
      keyboard();
      return;
    }
    focus.unfocus();
    setState(() => panel = next);
    if (next == _Panel.voice) prepareVoice(context);
  }

  void insert(String value) {
    final old = input.value;
    final range = old.selection;
    final start = range.isValid ? range.start : old.text.length;
    final end = range.isValid ? range.end : start;
    input.value = TextEditingValue(text: old.text.replaceRange(start, end, value),
      selection: TextSelection.collapsed(offset: start + value.length));
  }

  void backspace() {
    final selection = input.selection;
    if (selection.isValid && !selection.isCollapsed) return insert('');
    final end = selection.isValid ? selection.end : input.text.length;
    if (end == 0) return;
    final start = end - input.text.substring(0, end).characters.last.length;
    input.selection = TextSelection(baseOffset: start, extentOffset: end);
    insert('');
  }

  void send() {
    final text = input.text.trim();
    if (text.isEmpty) return;
    widget.onSend(text);
    input.clear();
  }

  Widget control(String label, IconData icon, VoidCallback action) => IconButton(
    tooltip: label, onPressed: action, color: context.ink,
    constraints: const BoxConstraints.tightFor(width: 42, height: 46),
    padding: EdgeInsets.zero, icon: Icon(icon, size: 29),
  );

  Widget bar() => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
    control(voice ? '键盘输入' : '语音输入', voice ? Icons.keyboard_outlined : Icons.record_voice_over_outlined,
        () => toggle(_Panel.voice)),
    Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 3),
      child: voice ? VoiceButton(onSend:widget.onVoice)
      : TextField(controller: input, focusNode: focus, minLines: 1, maxLines: 5,
          inputFormatters: [TextInputFormatter.withFunction((old, next) => next.text.length <= 8192 ? next : old)],
          onTap: () { if (expanded) setState(() => panel = _Panel.none); },
          textInputAction: TextInputAction.send, onEditingComplete: send,
          keyboardAppearance: Theme.of(context).brightness,
          style: TextStyle(fontSize: 17, color: context.ink, height: 1.3),
          decoration: InputDecoration(filled: true, fillColor: context.field,
            isDense: true, contentPadding: const EdgeInsets.all(9),
            border: const OutlineInputBorder(borderSide: BorderSide.none,
                borderRadius: BorderRadius.all(Radius.circular(5)))),
        ),
    )),
    control(panel == _Panel.emoji ? '切回键盘' : '表情',
        panel == _Panel.emoji ? Icons.keyboard_outlined : Icons.sentiment_satisfied_alt_outlined,
        () => toggle(_Panel.emoji)),
    ValueListenableBuilder<TextEditingValue>(valueListenable: input, builder: (_, value, __) {
      if (voice || value.text.trim().isEmpty) {
        return control('更多功能', Icons.add_circle_outline, () => toggle(_Panel.more));
      }
      return Padding(padding: const EdgeInsets.only(right: 6, bottom: 5), child: SizedBox(
        height: 36, width: 58, child: FilledButton(onPressed: send,
          style: FilledButton.styleFrom(backgroundColor: green, foregroundColor: Colors.white,
            padding: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5))),
          child: const Text('发送'))));
    }),
  ]);

  Widget emojiGrid() {
    const faces = ['😊','😄','😂','🥰','😎','🥹','🤔','😅','😘','🤗','😭','😴','😮','😆',
      '👍','👏','🙏','🤝','👌','✌️','💪','🎉','🌹','❤️','☀️','🌙','🍀','☕','🎂','🧧'];
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 12), primary: false,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 52, mainAxisExtent: 45),
      itemCount: faces.length + 1,
      itemBuilder: (_, i) => i == faces.length ? IconButton(tooltip: '删除表情',
          onPressed: backspace, icon: const Icon(Icons.backspace_outlined)) :
          InkWell(onTap: () => insert(faces[i]), child: Center(child: Text(faces[i],
              style: const TextStyle(fontSize: 25)))),
    );
  }

  Widget tools() => SingleChildScrollView(primary: false, child: Column(children: [
    GridView.count(primary: false, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 4, mainAxisExtent: 98, padding: const EdgeInsets.fromLTRB(12, 20, 12, 0), children: [
      for (final (label, icon, key) in const [
        ('相册', Icons.photo_outlined,'image'), ('拍摄', Icons.camera_alt_outlined,'camera'),
        ('视频通话', Icons.videocam_outlined,'videoCall'), ('红包', Icons.redeem_outlined,'packet'),
        ('视频',Icons.video_library_outlined,'video'), ('语音通话',Icons.call_outlined,'audioCall'),
      ]) InkWell(onTap: key == 'packet' ? widget.onPacket : () => widget.onTool(key),
        child: Column(children: [
        Material(color: context.field, borderRadius: BorderRadius.circular(12),
          child: SizedBox.square(dimension: 58, child: Icon(icon,
              color: label == '红包' ? const Color(0xffdf5540) : context.hint, size: 29))),
        const SizedBox(height: 6),
        Text(label, maxLines: 1, style: TextStyle(color: context.hint, fontSize: 12)),
      ])),
    ]),
    Text('红包仅供模拟 · 单个附件最大 16 MB', style: TextStyle(fontSize: 12, color: context.hint)),
    const SizedBox(height: 12),
  ]));

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // Scaffold 已避让键盘，只补齐面板与键盘的高度差。
    final keyboardHeight = widget.keyboardHeight;
    final height = math.min(260.0, size.height * .34);
    return PopScope<void>(canPop: !expanded,
      onPopInvokedWithResult: (popped, _) { if (!popped && expanded) dismiss(); },
      child: Material(color: context.toolbar, child: SafeArea(top: false,
        child: SingleChildScrollView(primary: false, child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          Divider(height: .5, thickness: .5, color: Theme.of(context).dividerColor),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4), child: bar()),
          if (widget.quote != null) Padding(padding: const EdgeInsets.only(left: 14),
            child: Row(children: [
              Expanded(child: Text(widget.quote!, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: context.hint))),
              IconButton(tooltip: '取消引用', onPressed: widget.cancelQuote,
                  icon: const Icon(Icons.cancel, size: 17)),
            ])),
          AnimatedSize(duration: context.duration(200), reverseDuration: context.duration(160),
            curve: motion, alignment: Alignment.topCenter,
            child: SizedBox(width: double.infinity, height: expanded ? math.max(0.0, height - keyboardHeight) : 0,
              child: !expanded ? null : panel == _Panel.emoji ? emojiGrid() : tools())),
        ],
      )))),
    );
  }
}
