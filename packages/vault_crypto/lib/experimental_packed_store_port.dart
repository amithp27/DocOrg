/// Explicit packed-store transport seam. Default-off platform adapters provide
/// ciphertext IO only; Core retains DSER2/layout/head/closure authentication.
library;

import 'dart:typed_data';

import 'experimental_packed_layout.dart';
import 'experimental_synthetic_store_probe.dart';

final class ExperimentalUntrustedPackedControls {
  ExperimentalUntrustedPackedControls({
    required Uint8List? head,
    required Uint8List? layout,
  }) : _head = head == null ? null : Uint8List.fromList(head),
       _layout = layout == null ? null : Uint8List.fromList(layout) {
    if (_head != null && (_head.isEmpty || _head.length > 65536) ||
        _layout != null && (_layout.isEmpty || _layout.length > 65536))
      throw ArgumentError('Packed control transport bounds');
  }
  final Uint8List? _head, _layout;
  Uint8List? get head => _head == null ? null : Uint8List.fromList(_head);
  Uint8List? get layout => _layout == null ? null : Uint8List.fromList(_layout);
}

abstract interface class ExperimentalPackedStoreOpening {
  /// Register/retain this exact opening before awaiting any control IO. On any
  /// lost reply, close THIS owner before admitting a replacement opening.
  Future<ExperimentalUntrustedPackedControls> openControls();

  /// Core first authenticates actual DSER2/layout and actual head/ancestry/closure.
  /// A layout receipt authenticates metadata, not wallet closure or native packs.
  Future<ExperimentalSyntheticCiphertextStore> admit({
    required ExperimentalAuthenticatedPackedLayout authenticated,
    required Uint8List exactLayout,
    required Uint8List exactHead,
  });
  Future<void> close();
}

abstract interface class ExperimentalPackedStorePort {
  /// Existing directories only. Fresh target mode uses the exact authenticated
  /// UNPUBLISHED reservation after Core has joined its old migration/creation
  /// target lease. It never creates a namespace or transfers another lease.
  ExperimentalPackedStoreOpening allocate({
    required String enrollment,
    required Uint8List storeId,
    bool freshUnpublishedTarget = false,
  });
}
