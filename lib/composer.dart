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

class _ToolsPanel extends StatefulWidget {
  const _ToolsPanel({required this.onSelect});
  final void Function(String key,String label) onSelect;
  @override
  State<_ToolsPanel> createState() => _ToolsPanelState();
}

class _ToolsPanelState extends State<_ToolsPanel> {
  static const first = [
    ('照片','photo'), ('拍摄','camera'), ('语音通话','call'), ('位置','location'),
    ('红包','packet'), ('礼物','gift'), ('转账','transfer'), ('问小微','assistant'),
  ];
  final pages = PageController(keepPage:false);
  int page = 0;
  @override
  void dispose() { pages.dispose(); super.dispose(); }

  Widget tile(String label,String name,double u) {
    final color = context.night ? const Color(0xffbababa) : const Color(0xff444444);
    return Semantics(button:true,child:GestureDetector(
      behavior:HitTestBehavior.opaque,onTap:()=>widget.onSelect(name,label),
      child:Column(mainAxisSize:MainAxisSize.min,children:[
        Container(key:ValueKey('tool-$label'),width:190*u,height:190*u,
          alignment:Alignment.center,decoration:BoxDecoration(
            color:context.night ? const Color(0xff191919) : Colors.white,
            borderRadius:BorderRadius.circular(42*u)),
          child:name=='video' ? Icon(Icons.video_library_rounded,size:80*u,color:color)
            : Image.asset('assets/composer/$name.png',width:96*u,height:96*u,
                color:color,filterQuality:FilterQuality.high,excludeFromSemantics:true)),
        SizedBox(height:19*u),
        Flexible(child:FittedBox(fit:BoxFit.scaleDown,child:Text(label,maxLines:1,
          style:TextStyle(height:1.25,fontSize:36*u,color:context.night ? const Color(0xff8b8b8b) : context.hint)))),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color:context.night ? const Color(0xff121212) : const Color(0xfff5f5f5),
    child:LayoutBuilder(builder:(context,box) {
      if (box.maxHeight < 1) return const SizedBox.shrink();
      final u = math.min(box.maxWidth/1316,1/3);
      final width = 1316*u;
      return Center(child:SizedBox(width:width,child:SingleChildScrollView(primary:false,
        child:SizedBox(height:720*u,child:Stack(children:[
          Positioned.fill(child:PageView.builder(key:const ValueKey('composer-pages'),
            controller:pages,itemCount:2,onPageChanged:(value)=>setState(()=>page=value),
            itemBuilder:(_,index) {
              final items = index==0 ? first : const [('视频','video')];
              return Stack(children:[
                for (var i=0;i<items.length;i++) Positioned(
                  left:([186,500,815,1129][i%4]-142)*u,top:(47+286*(i~/4))*u,
                  width:284*u,height:270*u,
                  child:Align(alignment:Alignment.topCenter,child:tile(items[i].$1,items[i].$2,u))),
              ]);
            })),
          Positioned(top:639*u,left:0,right:0,child:IgnorePointer(child:Row(
            mainAxisAlignment:MainAxisAlignment.center,children:[
              for (var i=0;i<2;i++) AnimatedContainer(duration:context.duration(140),
                margin:EdgeInsets.symmetric(horizontal:12*u),width:24*u,height:24*u,
                decoration:BoxDecoration(shape:BoxShape.circle,color:context.night
                  ? (page==i?const Color(0xffd4d4d4):const Color(0xff292929))
                  : (page==i?const Color(0xff555555):const Color(0xffcccccc)))),
            ]))),
        ])))));
    }));
}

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

  // 参考画布 1316px，图标为 96px 的透明蒙版，轮廓约 80px。
  double get unit => (MediaQuery.sizeOf(context).width / 1316).clamp(.255, 1/3).toDouble();

  Widget glyph(String name, Color color, double size) => Image.asset(
    'assets/composer/$name.png', width:size, height:size, fit:BoxFit.contain,
    color:color, filterQuality:FilterQuality.high, excludeFromSemantics:true);

  Widget control(String label, String name, VoidCallback action, double width) {
    final color = context.night ? const Color(0xffd4d4d4) : context.ink;
    return SizedBox(width:width, height:42, child: IconButton(
      tooltip:label, onPressed:action, padding:EdgeInsets.zero,
      constraints:const BoxConstraints(),
      icon: name == 'keyboard' ? Icon(Icons.keyboard_outlined,size:28,color:color)
          : glyph(name,color,96*unit),
    ));
  }

  Widget bar() {
    final u = unit;
    final field = context.night ? const Color(0xff2e2e2e) : Colors.white;
    return Row(crossAxisAlignment:CrossAxisAlignment.end, children:[
      control(voice ? '键盘输入' : '语音输入', voice ? 'keyboard' : 'voice',
          () => toggle(_Panel.voice), 140*u),
      SizedBox(width:10*u),
      Expanded(child: Padding(padding:const EdgeInsets.symmetric(vertical:1),
        child: voice ? VoiceButton(onSend:widget.onVoice)
          : TextField(controller:input,focusNode:focus,minLines:1,maxLines:5,
              inputFormatters:[TextInputFormatter.withFunction((old,next)=>next.text.length<=8192?next:old)],
              onTap:(){if(expanded) setState(()=>panel=_Panel.none);},
              textInputAction:TextInputAction.send,onEditingComplete:send,
              keyboardAppearance:Theme.of(context).brightness,
              style:TextStyle(fontSize:17,color:context.ink,height:1.3),
              decoration:InputDecoration(filled:true,fillColor:field,isDense:true,
                contentPadding:const EdgeInsets.symmetric(horizontal:10,vertical:9),
                suffixIconConstraints:BoxConstraints.tightFor(width:106*u,height:38),
                suffixIcon:ValueListenableBuilder<TextEditingValue>(valueListenable:input,
                  builder:(_,value,__)=>value.text.isNotEmpty ? const SizedBox.shrink() :
                    IconButton(tooltip:'切换为按住说话',padding:EdgeInsets.zero,
                      onPressed:()=>toggle(_Panel.voice),
                      icon:glyph('mic',context.night?const Color(0xff969696):context.hint,96*u))),
                border:const OutlineInputBorder(borderSide:BorderSide.none,
                    borderRadius:BorderRadius.all(Radius.circular(5)))),
            ),
      )),
      SizedBox(width:15*u),
      control(panel == _Panel.emoji ? '切回键盘' : '表情',panel == _Panel.emoji ? 'keyboard' : 'emoji',
          ()=>toggle(_Panel.emoji),128*u),
      ValueListenableBuilder<TextEditingValue>(valueListenable:input,builder:(_,value,__) {
        if (voice || value.text.trim().isEmpty) {
          return Padding(padding:EdgeInsets.only(right:7*u),
            child:control('更多功能','more',()=>toggle(_Panel.more),127*u));
        }
        return Padding(padding:const EdgeInsets.only(right:6,bottom:3),child:SizedBox(
          height:36,width:58,child:FilledButton(onPressed:send,
            style:FilledButton.styleFrom(backgroundColor:green,foregroundColor:Colors.white,
              padding:EdgeInsets.zero,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(5))),
            child:const Text('发送'))));
      }),
    ]);
  }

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

  Future<void> chooseCall() async {
    final choice = await showModalBottomSheet<String>(context:context,backgroundColor:context.surface,
      builder:(sheet)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
        for (final (label,key) in const [('视频通话','videoCall'),('语音通话','audioCall'),('取消','cancel')])
          ListTile(title:Center(child:Text(label)),onTap:()=>Navigator.pop(sheet,key)),
      ])));
    if (mounted && choice!=null && choice!='cancel') widget.onTool(choice);
  }

  Widget tools() => _ToolsPanel(onSelect:(key,label) {
    switch(key) {
      case 'packet': widget.onPacket();
      case 'call': chooseCall();
      case 'photo': widget.onTool('image');
      case 'camera':
      case 'video': widget.onTool(key);
      default: notice(context,'${label}暂未开放');
    }
  });

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // Scaffold 已避让键盘，只补齐面板与键盘的高度差。
    final keyboardHeight = widget.keyboardHeight;
    final height = panel == _Panel.more ? math.min(720 * unit, size.height * .42)
        : math.min(260.0, size.height * .34);
    final barColor = context.night ? const Color(0xff232323) : context.toolbar;
    return PopScope<void>(canPop: !expanded,
      onPopInvokedWithResult: (popped, _) { if (!popped && expanded) dismiss(); },
      child: Material(color: panel == _Panel.more && context.night ? const Color(0xff121212) : barColor, child: SafeArea(top: false,
        child: SingleChildScrollView(primary: false, child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          Divider(height: .5, thickness: .5, color: Theme.of(context).dividerColor),
          ColoredBox(color:barColor,child:Padding(padding:const EdgeInsets.symmetric(vertical: 6),child:bar())),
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
