import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';

import 'appearance.dart';
import 'capture_access.dart';

part 'media_voice.dart';
part 'media_player.dart';

const _maxBytes = 16 * 1024 * 1024;
const _photos = {'jpg', 'jpeg', 'png', 'gif', 'webp'};
const _videos = {'mp4', 'm4v', '3gp', 'mov', 'webm'};

void _notify(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
}

String? mediaIssue(String kind, String path, int size) {
  if (size <= 0) return '文件为空，请重新选择';
  if (size > _maxBytes) return '文件不能超过 16 MiB，请压缩后重试';
  final suffix = path.split('.').last.toLowerCase();
  final supported = switch (kind) {
    'image' || 'camera' => _photos.contains(suffix),
    'voice' => suffix == 'm4a',
    'video' => _videos.contains(suffix),
    'avatar' => true, // 头像会通过系统解码器重新编码为 PNG。
    _ => false,
  };
  return supported ? null : '此格式暂不支持，请选择其他文件';
}

/// 不依赖相册插件的压缩行为，输出仅包含首帧像素，不保留 EXIF。
Future<Uint8List> avatarPng(Uint8List data) async {
  const side = 224;
  final codec = await ui.instantiateImageCodecWithSize(
    await ui.ImmutableBuffer.fromUint8List(data),
    getTargetSize: (width, height) {
      final scale = math.min(1.0, 1024 / math.max(width, height));
      return ui.TargetImageSize(width: math.max(1, (width * scale).round()),
          height: math.max(1, (height * scale).round()));
    },
  );
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final crop = Rect.fromCenter(
        center: Offset(image.width / 2, image.height / 2),
        width: math.min(image.width, image.height).toDouble(),
        height: math.min(image.width, image.height).toDouble(),
      );
      canvas.drawImageRect(image, crop, const Rect.fromLTWH(0, 0, 224, 224),
          Paint()..filterQuality = FilterQuality.medium);
      final picture = recorder.endRecording();
      try {
        final square = await picture.toImage(side, side);
        try {
          final result = await square.toByteData(format: ui.ImageByteFormat.png);
          if (result == null || result.lengthInBytes > 256 * 1024) {
            throw const FormatException('头像无法压缩，请换一张图片');
          }
          return result.buffer.asUint8List(result.offsetInBytes, result.lengthInBytes);
        } finally {
          square.dispose();
        }
      } finally {
        picture.dispose();
      }
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

Future<File> _temporary(String suffix) async {
  final directory = await getTemporaryDirectory();
  final id = DateTime.now().microsecondsSinceEpoch;
  return File('${directory.path}/lan_${id}_${math.Random.secure().nextInt(0x7fffffff)}.$suffix');
}

Future<String?> pickMedia(BuildContext context, String kind) async {
  if (!const {'camera', 'image', 'video', 'avatar'}.contains(kind)) return null;
  try {
    if (kind == 'camera' && !await captureAccess.ensure(Permission.camera)) {
      if (context.mounted) _notify(context, '请在应用设置中允许使用相机');
      return null;
    }
    if (!context.mounted) return null;
    final picker = ImagePicker();
    final XFile? file = kind == 'video'
        ? await picker.pickVideo(source: ImageSource.gallery)
        : await picker.pickImage(
            source: kind == 'camera' ? ImageSource.camera : ImageSource.gallery,
            maxWidth: kind == 'avatar' ? 1024 : null,
            maxHeight: kind == 'avatar' ? 1024 : null,
            requestFullMetadata: false,
          );
    if (file == null || !context.mounted) return null;
    final path = file.path.startsWith('file://') ? Uri.parse(file.path).toFilePath() : file.path;
    final local = File(path).absolute;
    final issue = mediaIssue(kind, local.path, await local.length());
    if (issue != null) {
      if (context.mounted) _notify(context, issue);
      return null;
    }
    if (kind != 'avatar') return local.path;
    final png = await avatarPng(await local.readAsBytes());
    final target = await _temporary('png');
    await target.writeAsBytes(png, flush: true);
    return target.absolute.path;
  } catch (_) {
    if (context.mounted) _notify(context, '无法读取媒体，请检查权限或选择其他本地文件');
    return null;
  }
}
