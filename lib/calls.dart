import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:permission_handler/permission_handler.dart';
import 'capture_access.dart';
import 'call_candidates.dart';

typedef _Send = Future<void> Function(String peer, Map<String, dynamic> data);

// 只交换已知阶段码，不透传平台异常、SDP 或设备信息。
const _stages = {
  'permissions':'核对设备权限', 'init':'初始化通话引擎', 'display':'初始化视频画面',
  'audio':'启动通话麦克风', 'video':'启动相机与麦克风', 'preview':'显示本机预览',
  'peer':'创建点对点连接', 'tracks':'添加本机媒体轨道', 'accept':'等待主叫协商',
  'offer':'生成通话邀请描述', 'answer':'生成通话应答', 'local':'设置本机媒体描述',
  'remote':'设置对端媒体描述', 'reply':'等待对方应答', 'ice':'连接局域网媒体',
};

String _errorCode(Object error) {
  if (error is PlatformException) return error.code;
  // flutter_webrtc 在部分平台把 PlatformException 转抛为字符串。
  if (error is String) {
    final method = RegExp(r'^(?:Unable to (?:RTCPeerConnection::)?)([a-zA-Z]+)').firstMatch(error);
    final category = RegExp(r'NotAllowedError|NotReadableError|NotFoundError|OverconstrainedError|InvalidStateError|permission denied|requires audio or video constraints',caseSensitive:false).firstMatch(error);
    return '${method?[1] ?? 'WebRTC'}: ${category?[0] ?? '原生调用失败'}';
  }
  return error.runtimeType.toString();
}

/// 邀请与 SDP/ICE 通过已有的设备直连通道传递，不接入公共信令或穿透服务。
class Calls {
  Calls({required this.navigator, required this.send, required this.nameOf, CaptureAccess? access})
      : access = access ?? captureAccess;
  final CaptureAccess access;
  bool _preparing = false;

  final GlobalKey<NavigatorState> navigator;
  final _Send send;
  final String Function(String peer) nameOf;
  _Session? _active;
  bool _disposed = false;
  final _finished = <(String, String)>{};

  bool get busy => _preparing || _active != null;

  void _notice(String message, {String? diagnostic}) {
    final context = navigator.currentContext;
    if (_disposed || context == null || !context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), duration: Duration(seconds: diagnostic == null ? 2 : 8),
        action: diagnostic == null ? null : SnackBarAction(label:'复制诊断',onPressed:(){
          Clipboard.setData(ClipboardData(text:diagnostic));
        })),
    );
  }

  _Session _show(String peer, String id, bool video, bool incoming) {
    // 根 ScaffoldMessenger 会把上一页的提示带到新路由，遮挡底部接听/挂断按钮。
    final messenger = ScaffoldMessenger.maybeOf(navigator.currentContext!);
    messenger?.clearSnackBars();
    messenger?.removeCurrentSnackBar();
    final session = _Session(this, peer, id, video, incoming);
    _active = session;
    session.route = MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _CallPage(session),
    );
    navigator.currentState!.push(session.route).whenComplete(() {
      if (!session.ended) session.finish();
    });
    session.timeout = Timer(const Duration(seconds: 45), () {
      session.finish(reason: '无人接听');
    });
    return session;
  }

  Future<void> dial(String peer, {required bool video}) async {
    if (_disposed || navigator.currentState == null || peer.isEmpty) return;
    if (busy) {
      _notice('已有通话进行中');
      return;
    }
    // 主叫授权不占用对端的响铃和信令超时时间，接听前不启动采集。
    _preparing = true;
    try {
      if (!await access.ensure(Permission.microphone)) {
        _notice('未授予麦克风权限');
        return;
      }
      if (_disposed) return;
      if (video && !await access.ensure(Permission.camera)) {
        _notice('未授予相机权限');
        return;
      }
    } catch (_) {
      _notice('无法读取系统授权状态，请重试');
      return;
    } finally {
      _preparing = false;
    }
    if (_disposed || navigator.currentState == null) return;
    final random = Random.secure();
    final id = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final call = _show(peer, id, video, false);
    await call.guard(() => call.emit('invite', {'video': video}));
  }

  Future<void> receive(String peer, Map<String, dynamic> data) async {
    final id = data['id'];
    final op = data['op'];
    if (_disposed || peer.isEmpty || id is! String || id.isEmpty || id.length > 96 || op is! String) return;
    final call = _active;
    if (op == 'invite') {
      final video = data['video'];
      if (video is! bool || _finished.contains((peer, id))) return;
      if (call?.peer == peer && call?.id == id) return;
      if (busy || navigator.currentState == null) {
        await _bestEffort(() => send(peer, {'op': 'busy', 'id': id}));
        return;
      }
      _show(peer, id, video, true);
      return;
    }
    if (call == null || call.peer != peer || call.id != id) return;
    switch (op) {
      case 'decline':
      case 'busy':
      case 'end':
        final remoteFailed = op == 'end' && data['failed'] == true;
        final remoteStage = _stages[data['stage']];
        if (remoteFailed && remoteStage != null) call._error = '对端：$remoteStage';
        call.finish(notify: false, failed: remoteFailed, reason: switch (op) {
          'busy' => '对方正在通话中',
          'decline' => '对方已拒绝',
          'end' when remoteFailed && remoteStage != null => '对端失败：$remoteStage',
          _ => remoteFailed ? '对端连接失败，请查看对端诊断' : '对方已挂断',
        });
      case 'accept':
        // 接听回执仅表示收到，不等待权限、设备初始化及下一轮信令。
        if (!call.incoming && !call.accepted) unawaited(call.connect());
      case 'offer':
      case 'answer':
      case 'ice':
        // 不把网络 ACK 和对端的 SDP 计算、反向发送绑定成嵌套等待。
        if (call.accepted) unawaited(call.guard(() => call.signal(op, data)));
    }
  }

  void dispose() {
    _disposed = true;
    _active?.finish();
  }
}

Future<void> _bestEffort(Future<void> Function() operation) async {
  try {
    await operation().timeout(const Duration(seconds: 4));
  } catch (_) {
    // 任一原生资源已经关闭，也应继续回收其他资源。
  }
}

Future<void> _stop(rtc.MediaStream stream) async {
  for (final track in stream.getTracks()) {
    await _bestEffort(track.stop);
  }
  await _bestEffort(stream.dispose);
}

class _Session extends ChangeNotifier {
  _Session(this.owner, this.peer, this.id, this.video, this.incoming);

  final Calls owner;
  final String peer;
  final String id;
  final bool video;
  final bool incoming;
  late final MaterialPageRoute<void> route;
  Timer? timeout;
  Timer? _clock;
  Timer? _disconnect;
  final _elapsed = Stopwatch();
  bool accepted = false;
  bool ended = false;
  bool muted = false;
  bool front = true;
  bool switching = false;
  bool _hasRemote = false;
  bool _settingRemote = false;
  String _stage = '发送邀请';
  String _iceStateName = '未开始';
  String _error = '';
  late final _outbound = CallCandidates<rtc.RTCIceCandidate>((candidate) => emit('ice', {
    'candidate': candidate.candidate, 'mid': candidate.sdpMid, 'line': candidate.sdpMLineIndex,
  }));
  late final _inbound = CallCandidates<rtc.RTCIceCandidate>((candidate) =>
      _pc!.addCandidate(candidate).timeout(const Duration(seconds: 3)));

  void _progress(String stage) {
    if (ended || _elapsed.isRunning) return;
    _stage = stage;
    notifyListeners();
  }

  String get diagnostic => '${Platform.operatingSystem} · ${incoming ? '被叫' : '主叫'} · ${video ? '视频' : '语音'}'
      '\n阶段：$_stage · $_error\nICE：$_iceStateName'
      '\n本机候选：${_outbound.delivered}/${_outbound.total}，失败 ${_outbound.failed}'
      '\n远端候选：${_inbound.delivered}/${_inbound.total}，失败 ${_inbound.failed}';
  rtc.RTCPeerConnection? _pc;
  rtc.MediaStream? _media;
  rtc.MediaStream? _camera;
  rtc.RTCRtpSender? _videoSender;
  rtc.RTCVideoRenderer? preview;
  rtc.RTCVideoRenderer? remote;

  String get status {
    if (_elapsed.isRunning) {
      final seconds = _elapsed.elapsed.inSeconds;
      return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
    }
    if (accepted) return '$_stage…';
    final kind = video ? '视频' : '语音';
    return incoming ? '邀请你进行$kind通话' : '等待对方接听$kind通话…';
  }

  Future<void> emit(String op, [Map<String, dynamic> extras = const {}]) async {
    if (!ended) {
      await owner.send(peer, {'op': op, 'id': id, ...extras}).timeout(const Duration(seconds: 10));
    }
  }

  Future<void> guard(Future<void> Function() action) async {
    if (ended) return;
    try {
      await action();
    } catch (error) {
      _error = _errorCode(error);
      if (!ended) finish(reason: '通话失败：$_stage', failed:true);
    }
  }

  void finish({bool notify = true, String? reason, bool failed = false}) {
    if (ended) return;
    ended = true;
    _inbound.close();
    _outbound.close();
    timeout?.cancel();
    _clock?.cancel();
    _disconnect?.cancel();
    if (owner._active == this) owner._active = null;
    owner._finished.add((peer, id));
    if (owner._finished.length > 80) owner._finished.remove(owner._finished.first);
    if (notify) {
      final op = incoming && !accepted ? 'decline' : 'end';
      final code = _stages.keys.where((key) => _stages[key] == _stage).firstOrNull;
      unawaited(_bestEffort(() => owner.send(peer, {'op': op, 'id': id,
        if (failed) 'failed':true, if (failed && code != null) 'stage':code})));
    }
    final media = _media;
    final camera = _camera;
    final pc = _pc;
    if (media != null) unawaited(_stop(media));
    if (camera != null) unawaited(_stop(camera));
    if (pc != null) {
      unawaited(_bestEffort(pc.close).then((_) => _bestEffort(pc.dispose)));
    }
    scheduleMicrotask(() {
      if (route.isActive) route.navigator?.removeRoute(route);
      if (reason != null && !owner.busy) owner._notice(reason,diagnostic:failed ? diagnostic : null);
    });
    unawaited(route.completed.then((_) async {
      for (final view in [preview, remote]) {
        if (view != null) await _bestEffort(view.dispose);
      }
      dispose();
    }));
  }

  Future<rtc.RTCVideoRenderer?> _renderer() async {
    final renderer = rtc.RTCVideoRenderer();
    await renderer.initialize();
    if (!ended) return renderer;
    await _bestEffort(renderer.dispose);
    return null;
  }

  // 被叫只有在用户点接听后才调用；主叫在收到对方接受后才打开设备。
  Future<void> connect() async {
    if (accepted || ended || !route.isCurrent) return;
    accepted = true;
    _progress('核对设备权限');
    timeout?.cancel();
    timeout = Timer(const Duration(seconds: 45), () => finish(reason: '连接超时：$_stage', failed:true));
    try {
      if (!await owner.access.ensure(Permission.microphone, ask: incoming)) {
        finish(reason: '未授予麦克风权限',failed:true);
        return;
      }
      if (ended) return;
      if (video && !await owner.access.ensure(Permission.camera, ask: incoming)) {
        finish(reason: '未授予相机权限',failed:true);
        return;
      }
    } catch (error) {
      _error = _errorCode(error);
      if (!ended) finish(reason: '无法读取系统授权状态，请重试',failed:true);
      return;
    }
    if (ended || !route.isCurrent) return;
    await guard(() async {
      _progress('初始化通话引擎');
      await rtc.WebRTC.initialize();
      if (ended) return;
      if (video) {
        _progress('初始化视频画面');
        preview = await _renderer();
        if (ended) return;
        remote = await _renderer();
        if (ended) return;
      }
      final rtc.MediaStream stream;
      _progress(video ? '启动相机与麦克风' : '启动通话麦克风');
      try {
        stream = await rtc.navigator.mediaDevices.getUserMedia({
          'audio': true,
          'video': video ? {'facingMode': 'user', 'width': 640, 'height': 480, 'frameRate': 24} : false,
        });
      } catch (error) {
        _error = _errorCode(error);
        if (!ended) finish(reason: video ? '已授权，但无法启动相机或麦克风' : '已授权，但无法启动麦克风',failed:true);
        return;
      }
      if (ended) {
        await _stop(stream);
        return;
      }
      _media = stream;
      if (stream.getAudioTracks().isEmpty || (video && stream.getVideoTracks().isEmpty)) {
        finish(reason:stream.getAudioTracks().isEmpty ? '通话引擎未返回音轨' : '通话引擎未返回视频轨',failed:true);
        return;
      }
      if (video) {
        _progress('显示本机预览');
        await preview!.setSrcObject(stream: stream);
        if (ended) return;
      }
      notifyListeners();
      _progress('创建点对点连接');
      final pc = await rtc.createPeerConnection({
        'iceServers': <Map<String, dynamic>>[],
        'sdpSemantics': 'unified-plan',
      });
      if (ended) {
        await _bestEffort(pc.close);
        await _bestEffort(pc.dispose);
        return;
      }
      _pc = pc;
      pc.onIceCandidate = (candidate) {
        if (candidate.candidate?.isNotEmpty != true) return;
        _outbound.add(candidate);
      };
      pc.onTrack = (event) {
        if (event.streams.isNotEmpty && event.track.kind == 'video') {
          _showRemote(event.streams.first);
        }
      };
      pc.onAddStream = _showRemote;
      pc.onIceConnectionState = _iceState;
      pc.onConnectionState = (state) {
        if (state == rtc.RTCPeerConnectionState.RTCPeerConnectionStateConnected) _connected();
        if (state == rtc.RTCPeerConnectionState.RTCPeerConnectionStateFailed) finish(reason: '通话连接失败：$_stage',failed:true);
      };
      _progress('添加本机媒体轨道');
      for (final track in stream.getTracks()) {
        if (ended) return;
        final sender = await pc.addTrack(track, stream);
        if (track.kind == 'video') _videoSender = sender;
      }
      if (ended) return;
      if (incoming) {
        _progress('等待主叫协商');
        await emit('accept');
      } else {
        _progress('生成通话邀请描述');
        await _sendDescription('offer', await pc.createOffer());
      }
    });
  }

  void _showRemote(rtc.MediaStream stream) {
    if (ended || !video || stream.getVideoTracks().isEmpty) return;
    unawaited(guard(() async {
      await remote!.setSrcObject(stream: stream);
      if (!ended) notifyListeners();
    }));
  }

  void _connected() {
    if (ended) return;
    _disconnect?.cancel();
    _disconnect = null;
    if (_elapsed.isRunning) return;
    timeout?.cancel();
    _elapsed.start();
    notifyListeners();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => notifyListeners());
  }

  void _iceState(rtc.RTCIceConnectionState state) {
    if (ended) return;
    _iceStateName = state.name;
    switch (state) {
      case rtc.RTCIceConnectionState.RTCIceConnectionStateConnected:
      case rtc.RTCIceConnectionState.RTCIceConnectionStateCompleted:
        _connected();
      case rtc.RTCIceConnectionState.RTCIceConnectionStateDisconnected:
        _disconnect ??= Timer(const Duration(seconds: 10), () => finish(reason: '通话已断开',failed:true));
      case rtc.RTCIceConnectionState.RTCIceConnectionStateFailed:
      case rtc.RTCIceConnectionState.RTCIceConnectionStateClosed:
        finish(reason: '无法建立局域网媒体连接',failed:true);
      default:
        break;
    }
  }

  Future<void> _sendDescription(String type, rtc.RTCSessionDescription description) async {
    if (ended) return;
    if (description.sdp?.isNotEmpty != true) throw const FormatException('空媒体描述');
    _progress('设置本机媒体描述');
    await _pc!.setLocalDescription(description);
    if (ended) return;
    _progress(type == 'offer' ? '等待对方应答' : '连接局域网媒体');
    await emit(type, {'sdp': description.sdp});
    _outbound.ready();
  }

  Future<void> signal(String op, Map<String, dynamic> data) async {
    final pc = _pc;
    if (ended) return;
    if (op == 'ice') {
      final candidate = data['candidate'];
      final mid = data['mid'];
      final line = data['line'];
      if (candidate is! String || candidate.isEmpty || candidate.length > 4096 ||
          (mid != null && mid is! String) || (line != null && line is! int)) return;
      _inbound.add(rtc.RTCIceCandidate(candidate, mid as String?, line as int?));
      return;
    }
    if (pc == null) return;
    final sdp = data['sdp'];
    if (_settingRemote || _hasRemote || op != (incoming ? 'offer' : 'answer') ||
        sdp is! String || sdp.isEmpty || sdp.length > 131072) return;
    _settingRemote = true;
    _progress('设置对端媒体描述');
    await pc.setRemoteDescription(rtc.RTCSessionDescription(sdp, op));
    if (ended) return;
    _hasRemote = true;
    _inbound.ready();
    if (incoming && !ended) {
      _progress('生成通话应答');
      await _sendDescription('answer', await pc.createAnswer());
    } else {
      _progress('连接局域网媒体');
    }
  }

  void mute() {
    if (ended || _media == null) return;
    muted = !muted;
    for (final track in _media!.getAudioTracks()) {
      track.enabled = !muted;
    }
    notifyListeners();
  }

  // OHOS 端原生 switchCamera 只是桩方法。重新采集指定镜头并替换现有
  // 视频发送轨，不重建对等连接，也不影响原来的麦克风和静音状态。
  Future<void> _captureCamera(bool useFront) async {
    final stream = await rtc.navigator.mediaDevices.getUserMedia({
      'audio': false,
      'video': {'facingMode': useFront ? 'user' : 'environment',
        'width': 640, 'height': 480, 'frameRate': 24},
    });
    try {
      if (ended) return;
      await _videoSender!.replaceTrack(stream.getVideoTracks().first);
      if (ended) return;
      await preview!.setSrcObject(stream: stream);
      if (ended) return;
      _camera = stream;
      front = useFront;
    } finally {
      if (_camera != stream) await _stop(stream);
    }
  }

  Future<void> swapCamera() async {
    if (switching || ended || !video || _videoSender == null) return;
    switching = true;
    try {
      if (Platform.isAndroid) {
        front = await rtc.Helper.switchCamera(_media!.getVideoTracks().first);
      } else {
        final previous = _camera;
        if (previous == null) {
          await _media!.getVideoTracks().first.stop();
        } else {
          _camera = null;
          await _stop(previous);
        }
        if (ended) return;
        try {
          await _captureCamera(!front);
        } catch (_) {
          if (ended) return;
          await _captureCamera(front);
          if (!ended) owner._notice('切换失败，已恢复原镜头');
        }
      }
      if (!ended) notifyListeners();
    } catch (_) {
      if (!ended) owner._notice('无法切换摄像头');
    } finally {
      switching = false;
    }
  }
}

class _CallPage extends StatefulWidget {
  const _CallPage(this.call);
  final _Session call;

  @override
  State<_CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<_CallPage> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      widget.call.finish(reason: '进入后台，通话已结束');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Widget _button(String label, IconData icon, Color color, VoidCallback onTap) =>
      TextButton(onPressed: onTap, child: Column(mainAxisSize: MainAxisSize.min, children: [
        CircleAvatar(radius: 28, backgroundColor: color, child: Icon(icon, color: Colors.white)),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(color: Colors.white)),
      ]));

  @override
  Widget build(BuildContext context) {
    final call = widget.call;
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) { if (!popped) call.finish(); },
      child: ScaffoldMessenger(child: Scaffold(backgroundColor: const Color(0xff162523), body: ListenableBuilder(
        listenable: call,
        builder: (context, _) {
          if (call.ended) return const SizedBox.shrink();
          final ringing = call.incoming && !call.accepted;
          final showVideo = call.remote?.srcObject != null;
          return Stack(fit: StackFit.expand, children: [
            if (showVideo) rtc.RTCVideoView(call.remote!,
                objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Colors.black54, Colors.transparent, Colors.black54],
            ))),
            SafeArea(child: Column(children: [
              Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Column(
                mainAxisSize: MainAxisSize.min, children: [
                  if (!showVideo) const Icon(Icons.account_circle, color: Colors.white54, size: 90),
                  const SizedBox(height: 16),
                  Text(call.owner.nameOf(call.peer), style: const TextStyle(color: Colors.white, fontSize: 24)),
                  const SizedBox(height: 8),
                  Text(call.status, style: const TextStyle(color: Colors.white70, fontSize: 16)),
                ],
              )))),
              Padding(padding: const EdgeInsets.all(16), child: FittedBox(fit: BoxFit.scaleDown,
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  if (call._media != null) _button(call.muted ? '取消静音' : '静音',
                      call.muted ? Icons.mic_off : Icons.mic, Colors.white24, call.mute),
                  _button(ringing ? '拒绝' : '挂断', Icons.call_end, const Color(0xffe54e4b), () => call.finish()),
                  if (ringing) _button('接听', Icons.call, const Color(0xff07c160), call.connect),
                  if (call.video && call._elapsed.isRunning) _button('切换镜头', Icons.cameraswitch, Colors.white24, call.swapCamera),
                ]),
              )),
            ])),
            if (call.preview?.srcObject != null) Positioned(top: MediaQuery.paddingOf(context).top + 12,
                right: 14, width: 96, height: 130, child: ClipRRect(borderRadius: BorderRadius.circular(8),
                  child: rtc.RTCVideoView(call.preview!, mirror: call.front,
                      objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover))),
          ]);
        },
      ))),
    );
  }
}
