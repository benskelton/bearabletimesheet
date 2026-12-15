import 'dart:async';

import 'package:bearabletimesheet/screens/shell.dart';

/// Admin and Platform screens are deferred; the VM wants them loaded first.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  await preloadDeferredScreens();
  await testMain();
}
