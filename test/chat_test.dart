import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_chat/main.dart' as app;
import 'package:lan_chat/history.dart';

void main() {
  Future<void> enterChat(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app.Launch(loadHistory: () async => History.memory()));
    await tester.pumpAndSettle();
    expect(find.text('小明'), findsOneWidget, reason: '应显示演示会话');
    await tester.tap(find.text('小明'));
    await tester.pumpAndSettle();
  }

  testWidgets('跟随系统切换夜间主题，聊天和红包详情都不出现白底', (tester) async {
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.light;
    await enterChat(tester);
    await tester.enterText(find.byType(TextField), '切换前的草稿');
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(TextField));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(Theme.of(context).scaffoldBackgroundColor.computeLuminance(), lessThan(.1));
    expect(find.text('切换前的草稿'), findsOneWidget);
    await tester.tap(find.text('模拟红包'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开'));
    await tester.pumpAndSettle();
    final surface = tester.element(find.text('8.88')).findAncestorWidgetOfExactType<ColoredBox>();
    expect(surface!.color.computeLuminance(), lessThan(.1));
  });

  testWidgets('手动深色覆盖系统浅色，恢复跟随系统后切回浅色', (tester) async {
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(app.Launch(loadHistory: () async => History.memory()));
    await tester.pumpAndSettle();
    for (final mode in ['深色', '跟随系统']) {
      await tester.tap(find.byTooltip('外观'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(mode));
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(find.text('小明'))).brightness,
          mode == '深色' ? Brightness.dark : Brightness.light);
    }
  });

  testWidgets('表情插入草稿，系统返回先收起面板而不是退出聊天', (tester) async {
    await enterChat(tester);
    await tester.enterText(find.byType(TextField), '收到');
    await tester.tap(find.byTooltip('表情'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('😊'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('😊'), findsNothing);
    expect(find.text('收到😊'), findsOneWidget);
    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('收到😊')).dx, greaterThan(180));
  });

  testWidgets('更多面板切换到表情，点击消息区收起', (tester) async {
    await enterChat(tester);
    await tester.tap(find.byTooltip('更多功能'));
    await tester.pumpAndSettle();
    expect(find.text('红包'), findsOneWidget);
    await tester.tap(find.byTooltip('表情'));
    await tester.pumpAndSettle();
    expect(find.text('红包'), findsNothing);
    expect(find.text('😊'), findsOneWidget);
    await tester.tap(find.text('好嘞，先给你发个小红包'));
    await tester.pumpAndSettle();
    expect(find.text('😊'), findsNothing);
  });

  testWidgets('参考宽度下工具图标为四列两排，滑动可找到视频，通话可选类型', (tester) async {
    await enterChat(tester);
    tester.view.physicalSize = const Size(1316, 2832);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多功能'));
    await tester.pumpAndSettle();
    const labels = ['照片','拍摄','语音通话','位置','红包','礼物','转账','问小微'];
    final panel = find.byKey(const ValueKey('composer-pages'));
    final origin = tester.getTopLeft(panel);
    for (var i = 0; i < labels.length; i++) {
      final tile = find.byKey(ValueKey('tool-${labels[i]}'));
      final point = (tester.getCenter(tile) - origin) * 3;
      expect(point.dx, closeTo([186,500,815,1129][i%4], 1));
      expect(point.dy, closeTo(i < 4 ? 142 : 428, 1));
      expect(tester.getSize(tile).width * 3, closeTo(190, 1));
    }
    await tester.tap(find.text('语音通话'));
    await tester.pumpAndSettle();
    expect(find.text('视频通话'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.drag(panel, const Offset(-350,0));
    await tester.pumpAndSettle();
    expect(find.text('视频').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换语音输入不会清空文字草稿', (tester) async {
    const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
    final messenger = tester.binding.defaultBinaryMessenger;
    var checks = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'checkPermissionStatus') {
        checks++;
        return 1;
      }
      throw StateError('已有权限不应重新请求');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await enterChat(tester);
    await tester.enterText(find.byType(TextField), '等一下');
    await tester.tap(find.byTooltip('语音输入'));
    await tester.pumpAndSettle();
    expect(find.text('按住说话'), findsOneWidget);
    expect(checks, 1);
    await tester.tap(find.byTooltip('键盘输入'));
    await tester.pumpAndSettle();
    expect(find.text('等一下'), findsOneWidget);
  });

  testWidgets('长按消息可以引用，取消引用保留编辑中的内容', (tester) async {
    await enterChat(tester);
    const source = '到哪儿了？大家都在等你呢';
    await tester.longPress(find.text(source));
    await tester.pumpAndSettle();
    expect(find.text('复制'), findsOneWidget);
    await tester.tap(find.text('引用'));
    await tester.pumpAndSettle();
    expect(find.textContaining(source), findsNWidgets(2));
    await tester.enterText(find.byType(TextField), '马上到');
    await tester.tap(find.byTooltip('取消引用'));
    await tester.pumpAndSettle();
    expect(find.textContaining(source), findsOneWidget);
    expect(find.text('马上到'), findsOneWidget);
  });

  testWidgets('小屏键盘避让，退出会话再进入能继续编辑草稿', (tester) async {
    await enterChat(tester);
    tester.view.physicalSize = const Size(960, 1680);
    tester.view.viewInsets = const FakeViewPadding(bottom: 720);
    addTearDown(tester.view.resetViewInsets);
    await tester.enterText(find.byType(TextField), '明天下午');
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(find.byType(TextField)).dy, lessThanOrEqualTo(320));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('[草稿] 明天下午'), findsOneWidget);
    await tester.tap(find.text('小明'));
    await tester.pumpAndSettle();
    expect(find.text('明天下午'), findsOneWidget);
  });

  testWidgets('引用发送后保留来源，下一条不携带旧引用', (tester) async {
    await enterChat(tester);
    await tester.longPress(find.text('快到了，给我留个位置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('引用'));
    await tester.pumpAndSettle();
    for (final reply in ['就在门口', '看到你了']) {
      await tester.enterText(find.byType(TextField), reply);
      await tester.pumpAndSettle();
      await tester.tap(find.text('发送'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('取消引用'), findsNothing);
      expect(find.text('我：快到了，给我留个位置'), findsOneWidget);
    }
  });

  testWidgets('发送后显示右侧气泡并更新会话摘要', (tester) async {
    await enterChat(tester);
    await tester.enterText(find.byType(TextField), '到楼下了');
    await tester.pumpAndSettle();
    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('到楼下了')).dx, greaterThan(180));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('到楼下了'), findsOneWidget);
  });

  testWidgets('关闭未拆的模拟红包不改变领取状态', (tester) async {
    await enterChat(tester);
    await tester.tap(find.text('模拟红包'));
    await tester.pumpAndSettle();
    expect(find.text('开'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('已领取'), findsNothing);
    expect(find.text('模拟红包'), findsOneWidget);
  });

  testWidgets('拆包过程不提前显示金额，已领取后不能再次拆包', (tester) async {
    await enterChat(tester);
    await tester.tap(find.text('模拟红包'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('8.88'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('8.88'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('已领取'));
    await tester.pumpAndSettle();
    expect(find.text('开'), findsNothing);
    expect(find.text('8.88'), findsOneWidget);
  });
}
