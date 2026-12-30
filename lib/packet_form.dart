import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'appearance.dart';

part 'cover_gallery.dart';

enum Cover {
  classic('默认', Color(0xfff35443), Color(0xffdf4236), Icons.local_florist_outlined),
  fortune('满仓涨停', Color(0xffb6462f), Color(0xff96231b), Icons.paid_outlined),
  wealth('财运到', Color(0xffcd3823), Color(0xff9b251c), Icons.redeem_outlined),
  panda('每天都开心', Color(0xffec9c39), Color(0xffb75429), Icons.favorite_border),
  koi('锦鲤纳福', Color(0xffb94732), Color(0xff963c28), Icons.water),
  stars('星夜', Color(0xff50549b), Color(0xff25234d), Icons.auto_awesome),
  spring('春日', Color(0xffba5268), Color(0xff832b49), Icons.spa_outlined),
  dragon('云龙呈瑞', Color(0xffac302c), Color(0xff791b1b), Icons.auto_awesome, museum:true),
  goldfish('花间有余', Color(0xff62978a), Color(0xff305953), Icons.water, museum:true),
  peacock('锦羽富贵', Color(0xff507661), Color(0xff183e36), Icons.filter_vintage, museum:true),
  egret('芙蓉白鹭', Color(0xff986643), Color(0xff583c2e), Icons.spa_outlined, museum:true),
  wave('乘风破浪', Color(0xff376793), Color(0xff17304c), Icons.waves, museum:true),
  sakura('岚山春信', Color(0xffb77e8f), Color(0xff623853), Icons.local_florist_outlined, museum:true),
  harvest('麦田丰年', Color(0xffb68b40), Color(0xff695024), Icons.grass, museum:true),
  sunflower('向阳而生', Color(0xffc48421), Color(0xff7d4719), Icons.wb_sunny_outlined, museum:true),
  custom('我的封面', Color(0xffdb5543), Color(0xffab3329), Icons.photo_outlined);

  const Cover(this.label, this.top, this.base, this.icon, {this.museum=false});
  final bool museum;
  String get asset => 'assets/covers/$name.${museum ? 'webp' : 'png'}';
  final String label;
  final Color top;
  final Color base;
  final IconData icon;
  Color shade(bool night) => night ? Color.alphaBlend(Colors.black26, top) : top;
}

class Packet {
  Packet({required this.cents, this.greeting = '恭喜发财，大吉大利',
      this.cover = Cover.classic, this.mine = false, this.peerName = '小明', this.customArt});
  final Uint8List? customArt;
  Uint8List? senderAvatar, recipientAvatar;
  DateTime? sentAt;
  String get coverName => cover.label;
  Widget art({BoxFit fit = BoxFit.cover, Alignment alignment = Alignment.center}) =>
      _art(cover,customArt,fit:fit,alignment:alignment);
  String peerName;
  bool demo = true;
  final int cents;
  final String greeting;
  final Cover cover;
  final bool mine;
  final receivedAt = ValueNotifier<DateTime?>(null);
  DateTime? get received => receivedAt.value;
  set received(DateTime? time) => receivedAt.value = time;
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
  final greeting = TextEditingController();
  _Selection selection = (cover:Cover.classic, bytes:null);
  bool confirming = false;

  @override
  void dispose() { greeting.dispose(); super.dispose(); }

  Future<void> selectCover() async {
    FocusScope.of(context).unfocus();
    final result = await Navigator.push<_Selection>(context,PageRouteBuilder<_Selection>(
      transitionDuration:context.duration(280),reverseTransitionDuration:context.duration(200),
      pageBuilder:(_,__,___)=>_Gallery(selection),
      transitionsBuilder:(_,animation,__,child)=>SlideTransition(
        position:Tween(begin:const Offset(0,1),end:Offset.zero).chain(CurveTween(curve:motion)).animate(animation),child:child)));
    if (mounted && result!=null) setState(()=>selection=result);
  }

  Future<void> chooseGreeting() async {
    FocusScope.of(context).unfocus();
    final result = await showModalBottomSheet<String>(context:context,backgroundColor:context.surface,
      builder:(sheet)=>SafeArea(child:ListView(shrinkWrap:true,children:[
        for (final s in const ['恭喜发财，大吉大利','日进斗金，财运亨通','生日快乐，岁岁欢喜','平安顺遂，万事胜意','祝你天天开心 🎉'])
          ListTile(title:Center(child:Text(s)),onTap:()=>Navigator.pop(sheet,s)),
      ])));
    if (mounted && result!=null) greeting.text=result;
  }

  Future<void> submit() async {
    final cents = parseAmount(amount);
    if (confirming || cents == null) return;
    confirming = true;
    FocusScope.of(context).unfocus();
    final packet = Packet(cents:cents,mine:!widget.incoming,cover:selection.cover,
      customArt:selection.bytes,peerName:widget.peerName,
      greeting:greeting.text.trim().isEmpty ? '恭喜发财，大吉大利' : greeting.text.trim());
    if (!widget.incoming) {
      final accepted = await showModalBottomSheet<bool>(
        context:context,useSafeArea:true,isScrollControlled:true,enableDrag:false,
        backgroundColor:context.surface,builder:(_)=>_DemoKeypad(packet.amount));
      confirming = false;
      if (!mounted || accepted!=true || ModalRoute.of(context)?.isCurrent!=true) return;
    }
    if (mounted && ModalRoute.of(context)?.isCurrent==true) Navigator.pop(context,packet);
  }

  @override
  Widget build(BuildContext context) {
    final cents=parseAmount(amount);
    final invalid=amount.isNotEmpty && cents==null;
    final unit=(MediaQuery.sizeOf(context).width/442).clamp(.84,1.18).toDouble();
    final bg=context.night ? const Color(0xff111111) : const Color(0xffededed);
    final hint=TextStyle(fontSize:16,color:context.night ? const Color(0xff777777) : const Color(0xff999999));
    Widget tile(Widget child,{double height=56,VoidCallback? tap}) => Material(
      color:context.surface,borderRadius:BorderRadius.circular(5),clipBehavior:Clip.antiAlias,
      child:InkWell(onTap:tap,child:Container(constraints:BoxConstraints(minHeight:height*unit),
        padding:EdgeInsets.symmetric(horizontal:16*unit),alignment:Alignment.centerLeft,child:child)));
    return Scaffold(backgroundColor:bg,appBar:AppBar(backgroundColor:bg,
      title:Text(widget.incoming?'模拟收到红包':'发模拟红包'),leading:const CloseButton(),
      actions:[IconButton(icon:const Icon(Icons.more_horiz),tooltip:'红包说明',onPressed:()=>showDialog<void>(context:context,
        builder:(d)=>AlertDialog(title:const Text('模拟红包'),content:const Text('单聊红包仅对方可领。金额 0.01～200.00 元，不涉及资金。自制封面会随消息发送。'),
          actions:[TextButton(onPressed:()=>Navigator.pop(d),child:const Text('知道了'))]))) ]),
      body:SafeArea(child:ListView(keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
        padding:EdgeInsets.fromLTRB(16*unit,0,16*unit,24),children:[
          Padding(padding:EdgeInsets.fromLTRB(16*unit,0,12,16*unit),child:const Text('普通红包',style:TextStyle(color:Color(0xffbf995f),fontSize:14))),
          tile(Row(children:[
            Container(width:19,height:21,alignment:Alignment.center,decoration:BoxDecoration(color:_paperRed,borderRadius:BorderRadius.circular(3)),
              child:const Icon(Icons.circle,size:7,color:Color(0xffffd495))),const SizedBox(width:9),
            const Text('红包个数',style:TextStyle(fontSize:16)),const Spacer(),Text('1 个',style:TextStyle(fontSize:16,color:context.ink)),
          ])),
          Padding(padding:EdgeInsets.fromLTRB(16*unit,8*unit,12,16*unit),child:Text('${widget.incoming?'来自':'发给'}${widget.peerName} · ${widget.demo?'本机演示':'局域网模拟'}',
            maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:13,color:context.hint))),
          tile(Row(children:[
            Container(width:19,height:21,alignment:Alignment.center,decoration:BoxDecoration(color:const Color(0xffc49c62),borderRadius:BorderRadius.circular(3)),
              child:const Text('普',style:TextStyle(color:Colors.white,fontSize:12))),const SizedBox(width:9),
            const Text('金额',style:TextStyle(fontSize:16)),const SizedBox(width:16),
            Expanded(child:TextField(keyboardType:const TextInputType.numberWithOptions(decimal:true),
              textInputAction:TextInputAction.next,textAlign:TextAlign.end,onChanged:(value)=>setState(()=>amount=value),
              style:TextStyle(fontSize:18,color:context.ink),decoration:InputDecoration(hintText:'¥0.00',hintStyle:hint,
                  border:InputBorder.none,prefixText:amount.isEmpty?null:'¥ '))),
          ])),
          if (invalid) Padding(padding:const EdgeInsets.only(top:6),child:Text('请输入 0.01 至 200.00 元，最多两位小数',
            style:TextStyle(fontSize:12,color:Theme.of(context).colorScheme.error))),
          SizedBox(height:16*unit),
          tile(Row(children:[Expanded(child:TextField(controller:greeting,maxLength:20,
            decoration:InputDecoration(hintText:'恭喜发财，大吉大利',hintStyle:hint,counterText:'',border:InputBorder.none))),
            IconButton(onPressed:chooseGreeting,tooltip:'选择祝福语',icon:Icon(Icons.add_reaction_outlined,color:context.hint,size:24))]),height:64),
          SizedBox(height:16*unit),
          tile(Row(children:[
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              const Text('红包封面',style:TextStyle(fontSize:16)),const SizedBox(height:5),
              Text(selection.cover.label,style:TextStyle(color:context.hint,fontSize:14)),
            ])),
            SizedBox(height:110*unit,child:_Preview(selection)),const SizedBox(width:6),
            Icon(Icons.chevron_right,color:context.hint,size:20),
          ]),height:138,tap:selectCover),
          SizedBox(height:55*unit),
          Center(child:FittedBox(child:Text.rich(TextSpan(children:[
            const TextSpan(text:'¥ ',style:TextStyle(fontSize:34)),TextSpan(text:money(cents??0)),
          ]),style:TextStyle(fontSize:50*unit,height:1.25,fontWeight:FontWeight.w600,color:context.ink)))),
          SizedBox(height:20*unit),
          Center(child:FilledButton(onPressed:cents==null?null:submit,
            style:FilledButton.styleFrom(backgroundColor:_vermilion,disabledBackgroundColor:_vermilion.withValues(alpha:.72),
              disabledForegroundColor:Colors.white70,foregroundColor:Colors.white,minimumSize:Size(184*unit,48*unit),
              shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(8))),
            child:Text(widget.incoming?'生成收到的红包':'塞钱进红包',style:const TextStyle(fontSize:16)))),
          const SizedBox(height:16),Center(child:Text('仅供模拟，不涉及真实资金',style:TextStyle(color:context.hint,fontSize:12))),
        ])));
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
  bool get processing => matches.length == 6;
  bool complete = false;
  Timer? timer;
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void finish() {
    timer = Timer(const Duration(milliseconds: 1050), () {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      setState(() => complete = true);
      timer = Timer(const Duration(milliseconds: 350), () {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context,true);
      });
    });
  }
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
    if (processing) finish();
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
      if (processing) SizedBox(height:242,child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
        if (complete) const Icon(Icons.check_circle,color:green,size:48)
        else const CircularProgressIndicator(color:green,strokeWidth:3),
        const SizedBox(height:18),
        Text(complete?'模拟确认完成':'正在发送模拟红包',style:TextStyle(color:context.ink,fontSize:16)),
        const SizedBox(height:6), Text('仅供模拟，不会扣款',style:TextStyle(color:context.hint,fontSize:12)),
      ])) else ...[
      Padding(padding: const EdgeInsets.symmetric(vertical: 8),child: Text(wrong ? '演示码不正确，请重试' : '仅供模拟，不会扣款',
          style: TextStyle(color: wrong ? Theme.of(context).colorScheme.error : context.hint,fontSize: 13))),
      for (final row in const [[1,2,3],[4,5,6],[7,8,9],[-2,0,-1]])
        Row(children: [for (final digit in row) Expanded(child: SizedBox(height: 52,
          child: digit == -2 ? null : InkWell(onTap: () => press(digit), child: Center(child: digit < 0
              ? const Icon(Icons.backspace_outlined,semanticLabel: '退格')
              : Text('$digit',style: const TextStyle(fontSize: 24))))))]),
      ],
    ],
  )));
}
