import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_chat/main.dart' as app;
import 'package:lan_chat/history.dart';
import 'package:lan_chat/packet.dart';
import 'package:lan_chat/packet_form.dart';

void main() {
  testWidgets('涨停挂饰上下外伸，祝福语覆盖挂饰，领取后布局稳定', (t) async {
    for (final claimed in [false,true]) {
      final packet = Packet(cents:88,cover:Cover.fortune,mine:true);
      if (claimed) packet.received = DateTime.now();
      await t.pumpWidget(MaterialApp(theme:ThemeData.dark(),home:Scaffold(body:Center(
        child:PacketCard(packet:packet,onTap:(){},onTools:null)))));
      final card = t.getRect(find.byType(PacketCard));
      final body = t.getRect(find.byKey(const ValueKey('packet-body')));
      final art = t.getRect(find.byKey(const ValueKey('packet-art-fortune')));
      final text = t.getRect(find.text('恭喜发财，大吉大利'));
      expect(card.size,const Size(234,124));
      expect(body.top-card.top,19);
      expect(body.height,86);
      expect(art.size,const Size(78,124));
      expect(art.right,body.right);
      expect(text.left-body.left,57);
      expect(text.right,greaterThan(art.left));
      expect(t.getRect(find.text('模拟红包')).left-body.left,12);
      expect(t.takeException(),isNull);
    }
  });

  testWidgets('财神缩略图保持原图比例，已领取与大字模式不拉长封面', (t) async {
    for (final scale in [1.0, 1.5]) {
      final packet = Packet(cents: 88, cover: Cover.wealth, mine: true)
        ..received = DateTime.now();
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: PacketCard(packet: packet, onTap: () {}, onTools: null),
      )))));
      final thumb = find.byKey(const ValueKey('packet-art-wealth'));
      final size = t.getSize(thumb);
      expect(size.aspectRatio, closeTo(720 / 960, .001));
      final image = find.descendant(of: thumb, matching: find.byType(Image));
      expect(t.widget<Image>(image).fit, BoxFit.contain);
      final greeting = find.text('恭喜发财，大吉大利');
      expect(t.widget<Text>(greeting).maxLines, scale == 1 ? 1 : 2);
      expect(t.getRect(greeting).right, lessThanOrEqualTo(t.getRect(find.byType(PacketCard)).right));
      expect(t.takeException(), isNull);
    }
  });

  Future<void> tap(WidgetTester t, Finder target) async {
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<void> chat(WidgetTester t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(app.Launch(loadHistory: () async => History.memory()));
    await t.pumpAndSettle();
    await tap(t, find.text('小明'));
  }

  Future<void> compose(WidgetTester t) async {
    await chat(t);
    await tap(t, find.byTooltip('更多功能'));
    await tap(t, find.text('红包'));
    expect(find.text('发模拟红包'), findsOneWidget);
  }

  testWidgets('金额精确到分，无效金额不能进入确认', (t) async {
    await compose(t);
    for (final value in ['0', '0.001', '-1', '200.01', '0.01', '200']) {
      await t.enterText(find.byType(TextField).first, value);
      await t.pumpAndSettle();
      final button = t.widget<FilledButton>(find.widgetWithText(FilledButton, '塞钱进红包'));
      expect(button.onPressed != null, value == '0.01' || value == '200');
    }
  });

  testWidgets('选封面，错误演示码不发送，正确后只生成一条本人红包', (t) async {
    await compose(t);
    await t.enterText(find.byType(TextField).first, '12.3');
    await t.enterText(find.byType(TextField).last, '生日快乐');
    await t.pumpAndSettle();
    await tap(t, find.text('红包封面'));
    expect(find.text('我的红包封面'), findsOneWidget);
    await tap(t, find.byTooltip('搜索封面'));
    await t.enterText(find.byType(TextField), '星夜');
    await t.pumpAndSettle();
    await tap(t, find.text('使用'));
    expect(find.text('星夜'), findsOneWidget);
    await tap(t, find.text('塞钱进红包'));
    for (final digit in '111111'.split('')) {
      await tap(t, find.text(digit));
    }
    expect(find.text('演示码不正确，请重试'), findsOneWidget);
    for (final digit in '12345'.split('')) {
      await tap(t, find.text(digit));
    }
    await t.tap(find.text('6'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 450));
    expect(find.text('正在发送模拟红包'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 650));
    expect(find.text('模拟确认完成'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('packet-art-stars')), findsOneWidget);
    expect(find.text('生日快乐'), findsOneWidget);
    await tap(t, find.text('生日快乐'));
    expect(find.text('12.30'), findsOneWidget);
    expect(find.text('等待对方领取'), findsOneWidget);
    expect(find.text('开'), findsNothing);
  });

  testWidgets('等待中关闭确认面板不会延迟发送或误关编辑页', (t) async {
    await compose(t);
    await t.enterText(find.byType(TextField).first, '1.88');
    await t.pumpAndSettle();
    await tap(t, find.text('塞钱进红包'));
    for (final digit in '123456'.split('')) {
      await t.tap(find.text(digit));
      await t.pump();
    }
    await tap(t, find.byTooltip('取消确认'));
    await t.pump(const Duration(seconds:2));
    expect(find.text('发模拟红包'),findsOneWidget);
    expect(find.text('1.88'),findsWidgets);
  });

  testWidgets('取消确认后保留金额，退出编辑不产生新消息', (t) async {
    await compose(t);
    await t.enterText(find.byType(TextField).first, '6.66');
    await t.pumpAndSettle();
    await tap(t, find.text('塞钱进红包'));
    await tap(t, find.byTooltip('取消确认'));
    expect(find.text('6.66'), findsWidgets);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('模拟红包'), findsOneWidget);
  });

  testWidgets('收到第二个红包后，回放不领取，正常打开只领取该条', (t) async {
    await chat(t);
    await t.longPress(find.text('模拟红包'));
    await t.pumpAndSettle();
    await tap(t, find.text('模拟收到红包'));
    await t.enterText(find.byType(TextField).first, '0.08');
    await t.enterText(find.byType(TextField).last, '春天见');
    await t.pumpAndSettle();
    await tap(t, find.text('红包封面'));
    await tap(t, find.byTooltip('搜索封面'));
    await t.enterText(find.byType(TextField), '春日');
    await t.pumpAndSettle();
    await tap(t, find.text('使用'));
    await tap(t, find.text('生成收到的红包'));
    await t.longPress(find.text('春天见'));
    await t.pumpAndSettle();
    await tap(t, find.text('重播拆包动画'));
    expect(find.text('0.08'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('已领取'), findsNothing);
    await tap(t, find.text('春天见'));
    await t.tap(find.text('开'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 950));
    expect(find.text('0.08'), findsNothing);
    await t.pumpAndSettle();
    expect(find.text('0.08'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('已领取'), findsOneWidget);
    expect(find.byKey(const ValueKey('packet-art-spring')), findsOneWidget);
    await tap(t, find.byTooltip('查看领取详情'));
    expect(find.text('0.08'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap(t, find.text('恭喜发财，大吉大利'));
    expect(find.text('开'), findsOneWidget);
  });

  testWidgets('中途返回不领取，重开后可领取并重置', (t) async {
    await chat(t);
    await tap(t, find.text('模拟红包'));
    await t.tap(find.text('开'));
    await t.pump(const Duration(milliseconds: 120));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('已领取'), findsNothing);
    await tap(t, find.text('模拟红包'));
    await tap(t, find.text('开'));
    expect(find.text('8.88'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.longPress(find.text('已领取'));
    await t.pumpAndSettle();
    await tap(t, find.text('重置此红包'));
    expect(find.text('已领取'), findsNothing);
    await tap(t, find.text('模拟红包'));
    expect(find.text('开'), findsOneWidget);
  });
}
