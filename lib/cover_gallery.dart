part of 'packet_form.dart';

const _vermilion = Color(0xfffd6048);
const _paperRed = Color(0xfff35242);
const maxCoverBytes = 512 * 1024;

typedef _Selection = ({Cover cover, Uint8List? bytes});

Widget _art(Cover cover, Uint8List? bytes, {BoxFit fit = BoxFit.cover,
    Alignment alignment = Alignment.center}) {
  Widget fallback(BuildContext context, Object error, StackTrace? trace) =>
      ColoredBox(color: cover.base, child: Center(child: Icon(cover.icon, color: Colors.amber)));
  if (cover == Cover.classic) return const ColoredBox(color: _paperRed);
  if (cover == Cover.custom) {
    return bytes == null ? const ColoredBox(color: _paperRed) : Image.memory(bytes,
        fit:fit,alignment:alignment,errorBuilder:fallback,cacheWidth:480);
  }
  return Image.asset(cover.asset,fit:fit,alignment:alignment,errorBuilder:fallback);
}

class _Pocket extends CustomPainter {
  const _Pocket();
  @override
  void paint(Canvas canvas,Size size) {
    final w = size.width, h = size.height;
    final edge = Path()..moveTo(0,h*.74)..quadraticBezierTo(w*.5,h*.87,w,h*.74);
    canvas.drawPath(edge,Paint()..style=PaintingStyle.stroke..color=Colors.black12..strokeWidth=w*.009);
    canvas.drawPath(edge..lineTo(w,h)..lineTo(0,h)..close(),Paint()..color=_paperRed);
    canvas.drawCircle(Offset(w*.5,h*.795),w*.158,Paint()..color=const Color(0xfff2d59f));
  }
  @override
  bool shouldRepaint(_Pocket oldDelegate) => false;
}

class _Preview extends StatelessWidget {
  const _Preview(this.selection);
  final _Selection selection;
  @override
  Widget build(BuildContext context) => AspectRatio(aspectRatio: .605,
    child: LayoutBuilder(builder:(context,box) => ClipRRect(
      borderRadius:BorderRadius.circular(box.maxWidth * .024),
      child:Stack(fit:StackFit.expand,children:[
        Positioned.fill(bottom:box.maxHeight*.18,child:_art(selection.cover,selection.bytes)),
        const CustomPaint(painter:_Pocket()),
        Align(alignment:const Alignment(0,.59),child:Text('開',style:TextStyle(
          height:1,fontSize:box.maxWidth*.124,color:const Color(0xffcfad78)))),
      ]),
    )));
}

// 裁掉多余边缘、重新编码静态首帧；不发送原始文件或 EXIF。
Future<Uint8List> _cropCover(XFile source) async {
  if (await source.length() > 16*1024*1024) throw const FormatException('图片超过 16 MiB');
  final buffer = await ui.ImmutableBuffer.fromUint8List(await source.readAsBytes());
  final codec = await ui.instantiateImageCodecWithSize(buffer,getTargetSize:(w,h) {
    final ratio = (1200 / (w > h ? w : h)).clamp(.00001,1.0);
    return ui.TargetImageSize(width: (w * ratio).ceil(), height: (h * ratio).ceil());
  });
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final center = Offset(image.width/2,image.height/2);
      final width = (image.height*.75).clamp(1.0,image.width.toDouble()).toDouble();
      final crop = Rect.fromCenter(center:center,width:width,height:width/.75);
      for (final side in [480, 384, 300]) {
        final height = side*4~/3;
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawImageRect(image,crop,Rect.fromLTWH(0,0,side.toDouble(),height.toDouble()),
            Paint()..filterQuality=FilterQuality.high);
        final picture = recorder.endRecording();
        try {
          final output = await picture.toImage(side,height);
          try {
            final bytes = await output.toByteData(format:ui.ImageByteFormat.png);
            if (bytes != null && bytes.lengthInBytes <= maxCoverBytes) {
              return bytes.buffer.asUint8List(bytes.offsetInBytes,bytes.lengthInBytes);
            }
          } finally { output.dispose(); }
        } finally { picture.dispose(); }
      }
      throw const FormatException('无法生成封面');
    } finally { image.dispose(); }
  } finally { codec.dispose(); }
}

class _Gallery extends StatefulWidget {
  const _Gallery(this.current);
  final _Selection current;
  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  bool search = false, busy = false;
  bool museumOnly = false;
  String query = '';
  late Uint8List? custom = widget.current.bytes;
  final scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    if (custom == null) unawaited(load());
  }
  @override
  void dispose() { scroll.dispose(); super.dispose(); }
  Future<File> local() async => File('${(await getApplicationSupportDirectory()).path}/my_cover.png');
  Future<void> load() async {
    try {
      final file = await local();
      if (await file.exists() && await file.length() <= maxCoverBytes) {
        final bytes = await file.readAsBytes();
        if (mounted && custom == null) setState(() => custom = bytes);
      }
    } catch (_) { /* 没有本地封面时仍可浏览内置素材。 */ }
  }

  Future<void> make() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final photo = await ImagePicker().pickImage(source:ImageSource.gallery,requestFullMetadata:false);
      if (photo == null || !mounted) return;
      final bytes = await _cropCover(photo);
      if (!mounted) return;
      final selection = (cover:Cover.custom,bytes:bytes);
      final use = await showDialog<bool>(context:context,builder:(d) => AlertDialog(
        title:const Text('制作我的封面'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          SizedBox(width:160,child:_Preview(selection)),const SizedBox(height:12),
          const Text('将替换本机自制封面。发送红包时，裁剪后的图片会一同发给对方。',style:TextStyle(fontSize:13)),
        ])),actions:[TextButton(onPressed:()=>Navigator.pop(d),child:const Text('取消')),
          TextButton(onPressed:()=>Navigator.pop(d,true),child:const Text('保存并使用'))]));
      if (use != true || !mounted) return;
      final file = await local();
      final tmp = File('${file.path}.part');
      await tmp.writeAsBytes(bytes,flush:true);
      await tmp.rename(file.path);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context,selection);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('封面制作失败，请选择 16 MiB 内的本地图片')));
    } finally { if (mounted) setState(() => busy = false); }
  }

  Widget action(IconData icon,String text,VoidCallback callback) => Expanded(child:InkWell(
    onTap:busy ? null : callback,child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
      Icon(icon,size:34,color:_vermilion),const SizedBox(height:5),
      Text(text,style:const TextStyle(color:_vermilion,fontSize:14)),
    ])));

  void browse() {
    showModalBottomSheet<Cover>(context:context,useSafeArea:true,backgroundColor:context.surface,
      builder:(sheet)=>SafeArea(child:ListView(shrinkWrap:true,children:[
        const ListTile(title:Text('领取内置封面'),subtitle:Text('本机免费使用，无需联网')),
        for (final c in Cover.values.where((c)=>c!=Cover.custom && c!=Cover.classic))
          ListTile(leading:SizedBox(width:32,child:_Preview((cover:c,bytes:null))),title:Text(c.label),
            trailing:const Text('使用',style:TextStyle(color:_vermilion)),onTap:()=>Navigator.pop(sheet,c)),
      ]))).then((c) {
        if (mounted && c!=null) Navigator.pop<_Selection>(context,(cover:c,bytes:null));
      });
  }

  @override
  Widget build(BuildContext context) {
    final styles = Cover.values.where((c)=>(c!=Cover.custom || custom!=null) &&
        (search || !museumOnly || c.museum) && c.label.contains(query.trim())).toList();
    final unit = (MediaQuery.sizeOf(context).width / 442).clamp(.8,1.2).toDouble();
    return Scaffold(backgroundColor:context.night ? const Color(0xff111111) : const Color(0xffededed),
      appBar:AppBar(backgroundColor:Colors.transparent,leading:const CloseButton(),
        title:search ? TextField(autofocus:true,decoration:const InputDecoration(hintText:'搜索封面',border:InputBorder.none),
          onChanged:(s){ if(scroll.hasClients) scroll.jumpTo(0); setState(()=>query=s); }) : const Text('我的红包封面'),
        actions:[IconButton(tooltip:search?'取消搜索':'搜索封面',icon:Icon(search?Icons.close:Icons.search),
          onPressed:()=>setState(() {search=!search;query='';}))]),
      body:SafeArea(child:CustomScrollView(controller:scroll,keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
        slivers:[
          if (!search) SliverToBoxAdapter(child:Padding(padding:EdgeInsets.all(8*unit),
            child:Material(borderRadius:BorderRadius.circular(8),color:context.surface,clipBehavior:Clip.antiAlias,
              child:SizedBox(height:120*unit,child:Row(children:[
                action(Icons.add_circle_outline,busy?'正在制作…':'制作我的封面',make),
                action(Icons.card_giftcard_outlined,'领封面',browse),
              ]))))),
          if (!search) SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.fromLTRB(12,0,12,8),
            child:Wrap(spacing:8,children:[
              for (final item in [false,true]) ChoiceChip(
                label:Text(item?'馆藏系列':'全部'),selected:museumOnly==item,
                showCheckmark:false,selectedColor:_vermilion,
                labelStyle:TextStyle(color:museumOnly==item?Colors.white:context.ink),
                onSelected:(_)=>setState(()=>museumOnly=item)),
            ]))),
          if (styles.isEmpty) const SliverToBoxAdapter(child:Padding(padding:EdgeInsets.all(40),child:Center(child:Text('没有匹配的封面')))),
          SliverPadding(padding:EdgeInsets.symmetric(horizontal:8*unit,vertical:search?8:0),
            sliver:SliverGrid.builder(gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount:MediaQuery.sizeOf(context).width>680?3:2,crossAxisSpacing:8*unit,mainAxisSpacing:8*unit,
              childAspectRatio:.53),itemCount:styles.length,itemBuilder:(_,index){
                final cover = styles[index];
                final _Selection selection = (cover:cover,bytes:cover==Cover.custom ? custom : null);
                void choose() => Navigator.pop<_Selection>(context,selection);
                return Material(color:context.surface,borderRadius:BorderRadius.circular(8),clipBehavior:Clip.antiAlias,
                  child:InkWell(onTap:choose,child:Column(children:[
                    SizedBox(height:(cover==Cover.fortune?14:32)*unit),
                    Expanded(child:Center(child:_Preview(selection))),
                    SizedBox(height:9*unit),
                    Text(cover.label,maxLines:1,style:TextStyle(color:context.ink,fontSize:14)),
                    SizedBox(height:10*unit),
                    SizedBox(width:92*unit,height:34*unit,child:FilledButton(onPressed:choose,
                      style:FilledButton.styleFrom(backgroundColor:_vermilion,foregroundColor:Colors.white,
                        minimumSize:Size.zero,padding:EdgeInsets.zero,tapTargetSize:MaterialTapTargetSize.shrinkWrap,
                        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(6))),child:const Text('使用'))),
                    SizedBox(height:16*unit),
                  ])));
              })),
        ])));
  }
}
