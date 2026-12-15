import 'package:cloud_firestore/cloud_firestore.dart';

/// Persistence for the production (non-emulator) client.
///
/// Long-polling is left to the SDK default (auto-detect). Forced long-polling
/// did not get Listen through a broken egress proxy, and together with
/// multi-tab persistence it has been implicated in WebChannel target races
/// (assertion ca9, then b815 once the AsyncQueue is dead).
Settings productionFirestoreSettings() => const Settings(
  persistenceEnabled: true,
  webPersistentTabManager: WebPersistentMultipleTabManager(),
);
