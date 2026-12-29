part of 'media.dart';

class MediaBubble extends StatelessWidget {
  const MediaBubble({super.key, required this.path, required this.kind,
      this.seconds = 0, required this.mine});
  final String path;
  final String kind;
  final int seconds;
  final bool mine;

  void _view(BuildContext context) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (!File(path).existsSync()) {
      _notify(context, '文件已失效，请重新发送');
      return;
    }
    final isVideo = kind == 'video';
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white,
        leading: const CloseButton(color: Colors.white)),
      body: SafeArea(child: Center(child: isVideo
          ? _Playable(path: path, video: true)
          : InteractiveViewer(minScale: 1, maxScale: 5,
              child: Image.file(File(path), fit: BoxFit.contain, cacheWidth: 2048,
                errorBuilder: (_, __, ___) => const Text('无法读取图片', style: TextStyle(color: Colors.white))))),
      ),
    )));
  }

  @override
  Widget build(BuildContext context) {
    if (kind == 'voice') {
      return _Playable(key: ValueKey(path), path: path, seconds: seconds, mine: mine);
    }
    final isVideo = kind == 'video';
    return Semantics(button: true, label: isVideo ? '播放视频' : '查看大图', child: GestureDetector(
      onTap: () => _view(context),
      child: ClipRRect(borderRadius: BorderRadius.circular(6), child: isVideo
          ? Container(alignment: Alignment.center, width: 168, height: 106,
              color: const Color(0xff292929), child: const Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.play_circle_outline, color: Colors.white, size: 39),
                Text('视频', style: TextStyle(color: Colors.white70, fontSize: 12)),
              ]))
          : ConstrainedBox(constraints: const BoxConstraints(maxWidth: 168, maxHeight: 208),
              child: Image.file(File(path), cacheWidth: 420, fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Padding(padding: EdgeInsets.all(12),
                    child: Icon(Icons.broken_image_outlined))))),
    ));
  }
}

class _Playable extends StatefulWidget {
  const _Playable({super.key, required this.path, this.mine = false, this.video = false, this.seconds = 0});
  final String path;
  final bool mine;
  final bool video;
  final int seconds;
  @override
  State<_Playable> createState() => _PlayableState();
}

class _PlayableState extends State<_Playable> with WidgetsBindingObserver {
  static _PlayableState? _active;
  VideoPlayerController? _controller;
  bool _loading = false;
  bool _failed = false;
  int _generation = 0;

  static Future<void> stopActive() async {
    final current = _active;
    if (current != null) await current._release();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.video) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _toggle();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _active == this) {
      if (widget.video && !_loading) {
        _controller?.pause();
      } else {
        _release();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release(refresh: false);
    super.dispose();
  }

  Future<void> _release({bool refresh = true}) async {
    _generation++;
    if (_active == this) _active = null;
    final previous = _controller;
    _controller = null;
    _loading = false;
    if (mounted && refresh) setState(() {});
    try {
      await previous?.dispose();
    } catch (_) {
      // 播放器在初始化失败后也需要尝试释放。
    }
  }

  Future<void> _toggle() async {
    if (_loading) return;
    if (!File(widget.path).existsSync()) {
      _notify(context, '文件已失效，请重新发送');
      if (widget.video) setState(() => _failed = true);
      return;
    }
    final existing = _controller;
    final generation = ++_generation;
    try {
      if (existing != null && existing.value.isInitialized && !existing.value.hasError) {
        if (existing.value.isPlaying) {
          await existing.pause();
        } else {
          await existing.play();
        }
        return;
      }
      setState(() {
        _loading = true;
        _failed = false;
      });
      final previous = _active;
      _active = this;
      if (previous != null && previous != this) await previous._release();
      if (existing != null) {
        _controller = null;
        await existing.dispose();
      }
      if (!mounted || generation != _generation) return;
      final controller = _controller = VideoPlayerController.file(File(widget.path));
      await controller.initialize().timeout(const Duration(seconds: 12));
      if (!mounted || generation != _generation) return;
      await controller.play();
    } catch (_) {
      if (!mounted || generation != _generation) return;
      _failed = true;
      _notify(context, '播放失败，请检查文件格式');
      await _release();
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  Widget _voice(VideoPlayerValue? value) {
    final color = widget.mine ? const Color(0xff101810) : context.ink;
    final playing = value?.isPlaying == true;
    final seconds = widget.seconds.clamp(1, 60);
    final frame = ((value?.position.inMilliseconds ?? 0) ~/ 300) % 3;
    final icon = playing ? [Icons.volume_mute, Icons.volume_down, Icons.volume_up][frame] : Icons.volume_up;
    return Semantics(label: playing ? '暂停语音' : '播放语音', button: true, child: Material(
      color: widget.mine ? context.outgoing : context.field,
      borderRadius: BorderRadius.circular(6), clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: _toggle, child: Container(
        height: 42, width: 86.0 + 1.9 * seconds, padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(textDirection: widget.mine ? TextDirection.rtl : TextDirection.ltr,children: [
          if (_loading) SizedBox.square(dimension: 18, child: CircularProgressIndicator(color: color, strokeWidth: 2))
          else Transform.flip(flipX: widget.mine, child: Icon(icon, color: color, size: 22)),
          const SizedBox(width: 6),
          Flexible(child: FittedBox(child: Text('$seconds″', style: TextStyle(color: color, fontSize: 16)))),
        ]),
      )),
    ));
  }

  String _time(Duration time) => '${time.inMinutes}:${time.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  Widget _video(VideoPlayerController? player, VideoPlayerValue? value) {
    if (_failed || value?.hasError == true) {
      return TextButton(onPressed: _toggle, child: const Text('播放失败，点击重试', style: TextStyle(color: Colors.white)));
    }
    if (value == null || !value.isInitialized || player == null) {
      return _loading ? const CircularProgressIndicator(color: Colors.white)
          : IconButton(onPressed: _toggle, icon: const Icon(Icons.play_arrow, color: Colors.white));
    }
    return Column(children: [
      Expanded(child: GestureDetector(onTap: _toggle, behavior: HitTestBehavior.opaque,
        child: Center(child: AspectRatio(aspectRatio: value.aspectRatio, child: VideoPlayer(player))))),
      Row(children: [
        IconButton(onPressed: _toggle, tooltip: value.isPlaying ? '暂停' : '播放',
            icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow, color: Colors.white)),
        Expanded(child: VideoProgressIndicator(player, allowScrubbing: true,
          padding: const EdgeInsets.symmetric(vertical: 20),
          colors: const VideoProgressColors(playedColor: green, bufferedColor: Colors.white38,
              backgroundColor: Colors.white24))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text('${_time(value.position)} / ${_time(value.duration)}',
              style: const TextStyle(color: Colors.white, fontSize: 12))),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final player = _controller;
    if (_loading || player == null) return widget.video ? _video(null, null) : _voice(null);
    return ValueListenableBuilder<VideoPlayerValue>(valueListenable: player, builder: (_, value, __) =>
        widget.video ? _video(player, value) : _voice(value));
  }
}
