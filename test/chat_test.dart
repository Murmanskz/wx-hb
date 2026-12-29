import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_chat/main.dart' as app;

void main() {
  Future<void> enterChat(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    app.main();
    await tester.pumpAndSettle();
    expect(find.text('小明'), findsOneWidget, reason: '应显示演示会话');
    await tester.tap(find.text('小明'));
    await tester.pumpAndSettle();
  }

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
