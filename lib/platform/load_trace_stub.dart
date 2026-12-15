/// VM and tests: tracing is a no-op so unit tests stay silent.
void initLoadTrace([Uri? uri]) {}

bool get loadTraceEnabled => false;

void loadTrace(String phase, [String detail = '']) {}

void loadTraceOnce(String phase, [String detail = '']) {}

void loadTraceSummary() {}
