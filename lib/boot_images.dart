import 'dart:async';

import 'package:bearabletimesheet/platform/boot_signal.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The default bear, as [BearMark] draws it (decoded at 32px, never smoothed).
const kBearLogoAsset = 'assets/logo.png';
const int kBearLogoPixels = 32;

/// The official Google G on the sign-in button.
const kGoogleGAsset = 'assets/brand/google_g.png';

ImageProvider bearLogoImage() => const ResizeImage(
  AssetImage(kBearLogoAsset),
  width: kBearLogoPixels,
  height: kBearLogoPixels,
);

/// Decodes the images the sign-in screen opens with, under the same cache
/// keys its widgets use, so Flutter's first frame already has them and the
/// bear and the G do not pop in a frame late. Never fails: a missing image
/// just completes.
Future<void> warmBootImages(double devicePixelRatio) async {
  final config = ImageConfiguration(
    devicePixelRatio: devicePixelRatio,
    bundle: rootBundle,
  );
  Future<void> warm(ImageProvider provider) {
    final done = Completer<void>();
    final stream = provider.resolve(config);
    late final ImageStreamListener listener;
    void finish() {
      if (!done.isCompleted) done.complete();
      stream.removeListener(listener);
    }

    listener = ImageStreamListener(
      (_, _) => finish(),
      onError: (_, _) => finish(),
    );
    stream.addListener(listener);
    return done.future;
  }

  await Future.wait([
    warm(bearLogoImage()),
    warm(const AssetImage(kGoogleGAsset)),
  ]);
}

/// Holds Flutter's first frame (and so the HTML placeholder's exit) until
/// [warmBootImages] is done, for at most [cap].
void holdFirstFrameForBootImages(
  WidgetsBinding binding, {
  Duration cap = const Duration(milliseconds: 1200),
}) {
  binding.deferFirstFrame();
  final dpr = binding.platformDispatcher.implicitView?.devicePixelRatio ?? 1;
  unawaited(
    warmBootImages(dpr)
        .timeout(cap, onTimeout: () {})
        .whenComplete(binding.allowFirstFrame),
  );
}

var _announced = false;
final _firstScreen = Completer<void>();

/// Completes once the first real screen is on the glass (a frame after
/// [announceFirstScreen]), or after [cap] if no screen announces itself.
Future<void> firstScreenShown({Duration cap = const Duration(seconds: 4)}) =>
    _firstScreen.future.timeout(cap, onTimeout: () {});

/// Called by the first real screens (sign-in, the loading scene). Flutter's
/// own first frame can be an empty router frame, so the HTML placeholder
/// waits for this instead: it fires once, a frame after that screen paints.
void announceFirstScreen() {
  if (_announced) return;
  _announced = true;
  SchedulerBinding.instance.addPostFrameCallback((_) {
    unawaited(
      SchedulerBinding.instance.endOfFrame.then((_) {
        dispatchBootReady();
        if (!_firstScreen.isCompleted) _firstScreen.complete();
      }),
    );
    SchedulerBinding.instance.scheduleFrame();
  });
}
