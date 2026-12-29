import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lan_chat/media.dart';

void main() {
  test('录音启动失败才切换配置，松手后不重试', () async {
    final rates = <int>[];
    final engines = <bool>[];
    await startVoiceCapture((config) async {
      rates.add(config.sampleRate);
      engines.add(config.androidConfig.useLegacy);
      expect(config.androidConfig.manageBluetooth, isFalse);
      if (rates.length == 1) throw PlatformException(code:'start_failed');
    }, () => true);
    expect(rates, [44100, 48000]);
    expect(engines, [false, true]);
    rates.clear();
    var held = true;
    await expectLater(startVoiceCapture((config) async {
      rates.add(config.sampleRate);
      held = false;
      throw PlatformException(code:'start_failed');
    }, () => held), throwsA(isA<PlatformException>()));
    expect(rates, [44100]);
  });

  test('文件类型忽略大小写，但拒绝伪装后缀、空媒体和超过 16 MiB 的内容', () {
    expect(mediaIssue('video', '/tmp/周末.MP4', 16777216), isNull);
    expect(mediaIssue('camera', '/tmp/照片.jpg', 18), isNull);
    expect(mediaIssue('image', '/tmp/photo.jpg.exe', 200), isNotNull);
    expect(mediaIssue('image', '/tmp/photo.jpg', 0), isNotNull);
    expect(mediaIssue('video', '/tmp/片段.mp4', 16777217), isNotNull);
    expect(mediaIssue('image', '/tmp/语音.m4a', 10), isNotNull);
  });

  test('录音不足一秒、手指上滑取消不发送，时长上限为 60 秒', () {
    expect(voiceDuration(999, cancelled: false), 0);
    expect(voiceDuration(1000, cancelled: false), 1);
    expect(voiceDuration(2300, cancelled: true), 0);
    expect(voiceDuration(60200, cancelled: false), 60);
  });

  testWidgets('头像按中心裁剪为正方形 PNG，压缩后不超过 256 KiB', (tester) async {
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawColor(Colors.green, ui.BlendMode.src);
      final picture = recorder.endRecording();
      final original = await picture.toImage(800, 300);
      final data = await original.toByteData(format: ui.ImageByteFormat.png);
      original.dispose();
      picture.dispose();
      final Uint8List bytes = await avatarPng(data!.buffer.asUint8List());
      expect(bytes.length, lessThanOrEqualTo(262144));
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 224);
      expect(frame.image.height, 224);
      frame.image.dispose();
      codec.dispose();
    });
  });

  testWidgets('短按语音按钮不会触发录音或发送', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: VoiceButton(
      onSend: (_, __) => fail('短按不应产生文件'),
    ))));
    await tester.tap(find.text('按住说话'));
    await tester.pumpAndSettle();
    expect(find.text('按住说话'), findsOneWidget);
  });

  testWidgets('语音气泡显示秒数，文件丢失时不创建播放器', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MediaBubble(
      path: '${Directory.systemTemp.path}/lan-chat-missing/voice.m4a',
      kind: 'voice', seconds: 8, mine: true,
    ))));
    expect(find.text('8″'), findsOneWidget);
    await tester.tap(find.text('8″'));
    await tester.pumpAndSettle();
    expect(find.text('文件已失效，请重新发送'), findsOneWidget);
  });
}
