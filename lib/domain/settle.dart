/// Waits for every future to finish, even after one fails.
///
/// Returns the first error (in list order), or null when all succeeded.
Future<Object?> settleAll(Iterable<Future<void>> futures) async {
  final errors = await Future.wait(
    futures.map((f) async {
      try {
        await f;
        return null;
      } catch (e) {
        return e;
      }
    }),
  );
  for (final e in errors) {
    if (e != null) return e;
  }
  return null;
}
