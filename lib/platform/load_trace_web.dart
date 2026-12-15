import 'dart:js_interop';

import 'package:bearabletimesheet/platform/load_trace_query.dart';
import 'package:web/web.dart' as web;

/// On when `?trace=1` was seen (or `bearable.trace` is already `1`).
var loadTraceEnabled = false;

final _marks = <String, int>{};
final _once = <String>{};

void initLoadTrace([Uri? uri]) {
  final parsed = parseLoadTraceQuery(
    (uri ?? Uri.base).queryParameters['trace'],
  );
  try {
    final storage = web.window.localStorage;
    switch (parsed) {
      case LoadTraceQuery.enable:
        storage.setItem(loadTraceStorageKey, '1');
        loadTraceEnabled = true;
      case LoadTraceQuery.disable:
        storage.removeItem(loadTraceStorageKey);
        loadTraceEnabled = false;
      case LoadTraceQuery.unchanged:
        loadTraceEnabled = storage.getItem(loadTraceStorageKey) == '1';
    }
  } catch (_) {
    loadTraceEnabled = parsed == LoadTraceQuery.enable;
  }
}

int _elapsedMs() {
  try {
    return web.window.performance.now().round();
  } catch (_) {
    return 0;
  }
}

void loadTrace(String phase, [String detail = '']) {
  if (!loadTraceEnabled) return;
  final ms = _elapsedMs();
  _marks.putIfAbsent(phase, () => ms);
  _emit(ms, phase, detail);
}

void loadTraceOnce(String phase, [String detail = '']) {
  if (!loadTraceEnabled) return;
  if (!_once.add(phase)) return;
  loadTrace(phase, detail);
}

void loadTraceSummary() {
  if (!loadTraceEnabled) return;
  if (!_once.add('summary')) return;
  final detail = [for (final e in _marks.entries) '${e.key}=${e.value}']
      .join(' ');
  _emit(_elapsedMs(), 'summary', detail);
}

void _emit(int ms, String phase, String detail) {
  final line = detail.isEmpty
      ? '[bt-trace] $ms $phase'
      : '[bt-trace] $ms $phase $detail';
  try {
    web.console.info(line.toJS);
  } catch (_) {}
}
