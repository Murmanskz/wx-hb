import 'dart:collection';

/// 每次通话各有一对队列，SDP 就绪后再顺序发送或应用 ICE 候选。
class CallCandidates<T> {
  CallCandidates(this._deliver);
  final Future<void> Function(T) _deliver;
  final Queue<T> _items = Queue<T>();
  bool _ready = false, _closed = false, _running = false;
  int total = 0, failed = 0, delivered = 0;
  Future<void> _drained = Future<void>.value();
  Future<void> get drained => _drained;

  void add(T value) {
    if (_closed || total >= 128) return;
    total++;
    _items.addLast(value);
    _run();
  }

  void ready() {
    _ready = true;
    _run();
  }

  void _run() {
    if (!_ready || _closed || _running || _items.isEmpty) return;
    _running = true;
    _drained = _flush();
  }

  Future<void> _flush() async {
    try {
      while (!_closed && _items.isNotEmpty) {
        final value = _items.removeFirst();
        try {
          await _deliver(value);
          delivered++;
        } catch (_) {
          // 一个网卡的地址不可用时，其他候选仍有机会连通。
          failed++;
        }
      }
    } finally {
      _running = false;
    }
  }

  void close() {
    _closed = true;
    _items.clear();
  }
}
