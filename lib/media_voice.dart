part of 'media.dart';

Future<void> startVoiceCapture(Future<void> Function(RecordConfig) start,
    bool Function() stillHeld) async {
  try {
    await start(const RecordConfig(encoder: AudioEncoder.aacLc,
        sampleRate: 44100, bitRate: 64000, numChannels: 1,
        androidConfig: AndroidRecordConfig(manageBluetooth: false)));
  } on PlatformException catch (error) {
    if (!stillHeld() || error.code.toLowerCase().contains('permission')) rethrow;
    // Android 改用系统 MediaRecorder，两个平台均切换到备用 AAC 配置。
    await start(const RecordConfig(encoder: AudioEncoder.aacLc,
        sampleRate: 48000, bitRate: 128000, numChannels: 2,
        androidConfig: AndroidRecordConfig(useLegacy: true, manageBluetooth: false,
            audioSource: AndroidAudioSource.mic)));
  }
}

Future<void> prepareVoice(BuildContext context) async {
  try {
    final allowed = await captureAccess.ensure(Permission.microphone);
    if (!allowed && context.mounted) _notify(context, '请在应用设置中允许使用麦克风');
  } catch (_) {
    if (context.mounted) _notify(context, '无法查询麦克风权限，请切回键盘后重试');
  }
}

int voiceDuration(int elapsedMs, {required bool cancelled}) {
  if (cancelled || elapsedMs < 1000) return 0;
  return math.min(60, (elapsedMs / 1000).round());
}

class VoiceButton extends StatefulWidget {
  const VoiceButton({super.key, required this.onSend});
  final void Function(String path, int seconds) onSend;

  @override
  State<VoiceButton> createState() => _VoiceButtonState();
}

class _VoiceButtonState extends State<VoiceButton> with WidgetsBindingObserver {
  final _clock = Stopwatch();
  Timer? _ticker;
  OverlayEntry? _overlay;
  Completer<void>? _released;
  bool _cancel = false;
  bool _aborted = false;
  bool _recording = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _end(abort: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _end(abort: true);
    super.dispose();
  }

  void _end({bool abort = false}) {
    if (abort) _aborted = true;
    final pending = _released;
    if (pending == null || pending.isCompleted) return;
    _ticker?.cancel();
    _clock.stop();
    _overlay?.remove();
    _overlay?.dispose();
    _overlay = null;
    pending.complete();
  }

  void _move(LongPressMoveUpdateDetails details) {
    final cancel = details.offsetFromOrigin.dy < -56;
    if (cancel == _cancel || _released?.isCompleted != false) return;
    setState(() => _cancel = cancel);
    _overlay?.markNeedsBuild();
  }

  Future<void> _start() async {
    if (_released != null) return;
    final release = _released = Completer<void>();
    _aborted = _cancel = false;
    _clock.reset();
    AudioRecorder? recorder;
    File? file;
    bool sent = false;
    var stage = '权限查询';
    try {
      final allowed = await captureAccess.ensure(Permission.microphone, ask: false);
      if (!mounted) return;
      if (!allowed) {
        _notify(context, '麦克风未授权，请切回键盘后重新选择语音输入');
        return;
      }
      if (release.isCompleted) {
        _notify(context, '请重新按住说话');
        return;
      }
      stage = '准备录音文件';
      await _PlayableState.stopActive();
      file = await _temporary('m4a');
      await file.parent.create(recursive: true);
      // 一些系统录音器要求自行创建输出文件，因此只创建父目录。
      if (!mounted || release.isCompleted) return;
      final target = file.path;
      stage = '启动录音';
      bool held() => mounted && !release.isCompleted && ModalRoute.of(context)?.isCurrent == true;
      await startVoiceCapture((config) async {
        final old = recorder;
        if (old != null) {
          recorder = null;
          await old.dispose();
        }
        if (!held()) return;
        final current = recorder = AudioRecorder();
        await current.start(config, path: target);
      }, held);
      final active = recorder;
      if (active == null) return;
      // 权限弹窗、应用退后台或松手可能先于平台异步启动完成。
      if (!held()) {
        await active.cancel();
        return;
      }
      stage = '录音计时';
      _clock.start();
      setState(() => _recording = true);
      _overlay = OverlayEntry(builder: _hud);
      Overlay.of(context).insert(_overlay!);
      _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (_clock.elapsed.inSeconds >= 60 || !mounted || ModalRoute.of(context)?.isCurrent != true) {
          _end(abort: !mounted || ModalRoute.of(context)?.isCurrent != true);
        } else {
          _overlay?.markNeedsBuild();
        }
      });
      await release.future;
      final seconds = voiceDuration(_clock.elapsedMilliseconds, cancelled: _cancel || _aborted);
      if (seconds == 0) {
        await active.cancel();
        if (mounted && !_cancel && !_aborted) _notify(context, '说话时间太短');
        return;
      }
      stage = '停止录音';
      final path = await active.stop();
      stage = '读取录音文件';
      var output = file;
      if (path != null && path.isNotEmpty) {
        final saved = File(path.startsWith('file://') ? Uri.parse(path).toFilePath() : path);
        if (await saved.exists()) output = saved;
      }
      if (!await output.exists() || mediaIssue('voice', output.path, await output.length()) != null) {
        throw const FormatException('录音文件无效');
      }
      if (!mounted || _aborted || ModalRoute.of(context)?.isCurrent != true) return;
      stage = '发送语音';
      widget.onSend(output.path, seconds);
      sent = true;
    } on FormatException {
      if (mounted && !_aborted) _notify(context, '录音未生成有效音频文件，请重新录制');
    } catch (error) {
      final code = error is PlatformException ? error.code : error.runtimeType.toString();
      if (mounted && !_aborted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content:Text('${stage}失败（$code）'),
            duration:const Duration(seconds:6),action:SnackBarAction(label:'复制错误',onPressed:(){
              final reason = error is PlatformException ? error.message ?? '' : '';
              final safe = reason.replaceAll(RegExp(r'/[^\s]+'), '[路径]');
              Clipboard.setData(ClipboardData(text:'${Platform.operatingSystem} · $stage · $code · $safe'));
            })));
      }
    } finally {
      _end();
      try {
        await recorder?.dispose();
      } catch (_) {
        // 平台中断录音时可能已释放录音器。
      }
      if (!sent && file != null) {
        try {
          if (await file.exists()) await file.delete();
        } on FileSystemException {
          // 位于应用缓存目录，系统可在后续回收。
        }
      }
      _released = null;
      if (mounted) setState(() => _recording = false);
    }
  }

  Widget _hud(BuildContext context) {
    final elapsed = _clock.elapsed.inSeconds;
    return IgnorePointer(child: Center(child: Material(
      color: _cancel ? const Color(0xffbd4343) : const Color(0xdd252525),
      borderRadius: BorderRadius.circular(15),
      child: Padding(padding: const EdgeInsets.all(20), child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          Icon(_cancel ? Icons.delete_outline : Icons.mic, size: 46, color: Colors.white),
          Text(elapsed >= 50 ? '还剩 ${60 - elapsed} 秒' : '$elapsed″',
              style: const TextStyle(color: Colors.white, fontSize: 18)),
          const SizedBox(height: 8),
          Text(_cancel ? '松开取消' : '松开发送，上滑取消', style: const TextStyle(color: Colors.white)),
        ],
      )),
    )));
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onLongPressStart: (_) => _start(),
    onLongPressMoveUpdate: _move,
    onLongPressEnd: (_) => _end(),
    onLongPressCancel: () => _end(abort: true),
    child: Container(height: 40, alignment: Alignment.center,
      decoration: BoxDecoration(color: _recording ? Theme.of(context).dividerColor : context.field,
          borderRadius: BorderRadius.circular(5)),
      child: Text(!_recording ? '按住说话' : _cancel ? '松开取消' : '松开发送',
          style: TextStyle(color: context.ink, fontSize: 16, fontWeight: FontWeight.w600))),
  );
}
