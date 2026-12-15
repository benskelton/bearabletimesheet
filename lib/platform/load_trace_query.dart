/// `?trace=1` enables, `?trace=0` disables, anything else leaves storage as-is.
const loadTraceStorageKey = 'bearable.trace';

enum LoadTraceQuery { enable, disable, unchanged }

LoadTraceQuery parseLoadTraceQuery(String? raw) {
  switch (raw?.trim()) {
    case '1':
      return LoadTraceQuery.enable;
    case '0':
      return LoadTraceQuery.disable;
    default:
      return LoadTraceQuery.unchanged;
  }
}
