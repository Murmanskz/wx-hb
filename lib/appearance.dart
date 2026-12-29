import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const green = Color(0xff07c160);
const motion = Cubic(.22, .72, .16, 1);

extension ChatColors on BuildContext {
  bool get night => Theme.of(this).brightness == Brightness.dark;
  Color get ink => night ? const Color(0xffd9d9d9) : const Color(0xff191919);
  Color get hint => night ? const Color(0xff989898) : const Color(0xff767676);
  Color get surface => night ? const Color(0xff191919) : Colors.white;
  Color get field => night ? const Color(0xff2c2c2c) : Colors.white;
  Color get toolbar => night ? const Color(0xff1e1e1e) : const Color(0xfff7f7f7);
  Color get outgoing => night ? const Color(0xff3eb575) : const Color(0xff95ec69);
  Duration duration(int ms) => MediaQuery.disableAnimationsOf(this)
      ? Duration.zero : Duration(milliseconds: ms);
}

ThemeData chatTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final bar = dark ? const Color(0xff191919) : const Color(0xffededed);
  final ink = dark ? const Color(0xffd9d9d9) : const Color(0xff191919);
  final scheme = ColorScheme.fromSeed(seedColor: green, brightness: brightness)
      .copyWith(primary: dark ? const Color(0xff4cd68a) : const Color(0xff008a47),
          surface: dark ? bar : Colors.white, onSurface: ink);
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? const Color(0xff111111) : bar,
    dividerColor: dark ? Colors.white12 : Colors.black12,
    textSelectionTheme: const TextSelectionThemeData(cursorColor: green,
        selectionColor: Color(0x4507c160), selectionHandleColor: green),
    appBarTheme: AppBarTheme(
      systemOverlayStyle: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent,
              systemNavigationBarColor: dark ? const Color(0xff1e1e1e) : const Color(0xfff7f7f7),
              systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark),
      backgroundColor: bar, foregroundColor: ink, surfaceTintColor: Colors.transparent,
      centerTitle: true, toolbarHeight: 48, scrolledUnderElevation: 0, elevation: 0,
      titleTextStyle: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w600),
    ),
  );
}

class AppearanceButton extends StatelessWidget {
  const AppearanceButton({super.key, this.inChat = false});
  final bool inChat;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: inChat ? '聊天设置' : '外观',
    icon: Icon(inChat ? Icons.more_horiz : Icons.contrast_rounded),
    onPressed: () async {
      FocusManager.instance.primaryFocus?.unfocus();
      final app = context.findAncestorWidgetOfExactType<MaterialApp>()!;
      final choice = await showModalBottomSheet<ThemeMode>(
        context: context, useSafeArea: true, backgroundColor: context.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
        builder: (sheet) => SafeArea(top: false, child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(padding: const EdgeInsets.all(18), child: Text('外观',
                style: TextStyle(color: sheet.hint, fontSize: 14))),
            for (final (mode, label, icon) in const [
              (ThemeMode.system, '跟随系统', Icons.brightness_auto_outlined),
              (ThemeMode.light, '浅色', Icons.light_mode_outlined),
              (ThemeMode.dark, '深色', Icons.dark_mode_outlined),
            ]) ListTile(leading: Icon(icon), title: Text(label),
              trailing: mode == app.themeMode ? const Icon(Icons.check, color: green) : null,
              onTap: () => Navigator.pop(sheet, mode)),
            const Divider(height: 1),
            ListTile(title: const Center(child: Text('取消')), onTap: () => Navigator.pop(sheet)),
          ]),
        )),
      );
      if (context.mounted && choice != null) {
        context.findAncestorStateOfType<_ChatAppState>()!.changeMode(choice);
      }
    },
  );
}

class ChatApp extends StatefulWidget {
  const ChatApp({super.key, required this.home, this.navigatorKey});
  final GlobalKey<NavigatorState>? navigatorKey;
  final Widget home;
  @override
  State<ChatApp> createState() => _ChatAppState();
}

class _ChatAppState extends State<ChatApp> with RestorationMixin {
  final mode = RestorableInt(ThemeMode.system.index);
  @override
  String get restorationId => 'appearance';
  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(mode, 'theme');
  }
  void changeMode(ThemeMode choice) => setState(() => mode.value = choice.index);
  @override
  void dispose() {
    mode.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '邻聊', navigatorKey: widget.navigatorKey, debugShowCheckedModeBanner: false,
    theme: chatTheme(Brightness.light), darkTheme: chatTheme(Brightness.dark),
    themeMode: ThemeMode.values[mode.value], home: widget.home,
    themeAnimationDuration: const Duration(milliseconds: 180),
  );
}
