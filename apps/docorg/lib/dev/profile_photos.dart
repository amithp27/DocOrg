import '../l10n/interface_text.dart';

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_original_document_copy.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';
import 'package:vault_core/experimental_document_draft.dart';

/// Small portraits are ordinary encrypted image documents, tagged to one person.
/// No plaintext photo path, extra household format or inline catalog image bytes.
const profilePhotoType = 'DocSafe profile portrait';
bool isReservedPortraitType(String name) => {
  profilePhotoType.toLowerCase(),
  'profile photo',
}.contains(name.trim().toLowerCase());
bool isProfilePortrait(ExperimentalStoredDocument doc) =>
    doc.kind == ExperimentalDocumentKind.custom &&
    doc.personIds.length == 1 &&
    (doc.customTypeName == profilePhotoType ||
        (doc.customTypeName == 'Profile photo' &&
            doc.fileCount == 1 &&
            doc.metadataFor(doc.payloadIds.single)?.sourceName ==
                'Profile photo.png'));

Future<void> waitForProfilePortraits(
  ExperimentalWalletController wallet,
) async {
  final repo = _repositories[wallet];
  if (repo != null) {
    var tail = repo.tail;
    while (true) {
      await tail;
      if (identical(tail, repo.tail)) break;
      tail = repo.tail;
    }
  }
  await wallet.waitForIdle();
}

const maxPortraitBytes = 64 * 1024;
final _repositories = Expando<_PortraitRepository>();

void clearProfilePortraits(ExperimentalWalletController wallet) {
  final repository = _repositories[wallet];
  if (repository == null) return;
  for (final pending in repository.cache.values.toList()) {
    unawaited(
      pending.then((bytes) {
        bytes?.fillRange(0, bytes.length, 0);
      }),
    );
  }
  repository.cache.clear();
  _repositories[wallet] = null;
}

class _PortraitRepository {
  _PortraitRepository(this.wallet);
  final ExperimentalWalletController wallet;
  final cache = <String, Future<Uint8List?>>{};
  final personKeys = <String, String>{};
  void retire(String? key) {
    if (key == null) return;
    final bytes = cache.remove(key);
    if (bytes != null) {
      unawaited(
        bytes.then((data) {
          data?.fillRange(0, data.length, 0);
        }),
      );
    }
  }

  Future<void> tail = Future.value();
  Future<Uint8List?> load(String person) {
    final candidates =
        wallet.reviewedListing?.documents
            .where(
              (d) =>
                  isProfilePortrait(d) &&
                  d.personIds.length == 1 &&
                  d.personIds.contains(person) &&
                  d.fileCount == 1,
            )
            .toList() ??
        [];
    candidates.sort((a, b) {
      final t = b.createdAtUtc.compareTo(a.createdAtUtc);
      return t != 0
          ? t
          : b.documentId.toString().compareTo(a.documentId.toString());
    });
    if (candidates.isEmpty) {
      retire(personKeys.remove(person));
      return Future.value();
    }
    final doc = candidates.first;
    final key = '${doc.documentId}:${doc.payloadIds.single}';
    if (personKeys[person] != key) retire(personKeys[person]);
    personKeys[person] = key;
    return cache.putIfAbsent(key, () {
      final result = Completer<Uint8List?>();
      tail = tail.then((_) async {
        final target = _PortraitTarget();
        try {
          await wallet.waitForIdle();
          final listing = wallet.reviewedListing!;
          if (!listing.documents.any(
            (d) =>
                d.documentId.toString() == doc.documentId.toString() &&
                d.payloadIds.single.toString() ==
                    doc.payloadIds.single.toString(),
          )) {
            result.complete();
            cache.remove(key);
            return;
          }
          await wallet.copyOriginalDocument(
            documentId: doc.documentId,
            payloadId: doc.payloadIds.single,
            reviewedHead: listing.head,
            action: wallet.beginAction(),
            target: target,
          );
          result.complete(Uint8List.fromList(target.data!));
        } catch (_) {
          result.complete();
          cache.remove(key);
        } finally {
          target.clear();
        }
      });
      return result.future;
    });
  }
}

class _PortraitTarget implements ExperimentalOriginalDocumentTarget {
  final builder = BytesBuilder(copy: true);
  Uint8List? data;
  int expected = 0, count = 0;
  @override
  Future<void> begin(int bytes) async {
    if (bytes < 1 || bytes > maxPortraitBytes) {
      throw StateError('Portrait bounds');
    }
    expected = bytes;
  }

  @override
  Future<void> append(Uint8List bytes) async {
    if (count + bytes.length > expected) throw StateError('Portrait bounds');
    builder.add(bytes);
    count += bytes.length;
  }

  @override
  Future<void> finishWrites() async {
    if (count != expected) throw StateError('Incomplete portrait');
    data = builder.takeBytes();
  }

  @override
  Future<void> readback(Future<void> Function(Uint8List) consume) async {
    await consume(Uint8List.fromList(data!));
  }

  @override
  Future<void> interrupt() async {
    clear();
  }

  @override
  Future<void> close() async {}
  void clear() {
    data?.fillRange(0, data!.length, 0);
    final pending = builder.takeBytes();
    pending.fillRange(0, pending.length, 0);
  }
}

/// A face and a micro-caption share one accessible, minimum-size selection target.
class DocSafePerson extends StatefulWidget {
  const DocSafePerson({
    super.key,
    required this.wallet,
    required this.personId,
    required this.name,
    this.selected = false,
    this.onTap,
    this.size = 48,
    this.nameColor,
    this.showName = true,
    this.semanticLabel,
  });
  final ExperimentalWalletController wallet;
  final String personId, name;
  final String? semanticLabel;
  final bool selected;
  final VoidCallback? onTap;
  final double size;
  final Color? nameColor;
  final bool showName;
  @override
  State<DocSafePerson> createState() => _PersonState();
}

class _PersonState extends State<DocSafePerson> {
  ui.Image? image;
  String? identity;
  int request = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    load();
  }

  @override
  void didUpdateWidget(DocSafePerson old) {
    super.didUpdateWidget(old);
    if (old.personId != widget.personId || old.wallet != widget.wallet) {
      image?.dispose();
      image = null;
    }
    load();
  }

  void load() {
    final signature =
        '${widget.personId}:${widget.wallet.reviewedListing?.head}';
    if (signature == identity) return;
    identity = signature;
    final ticket = ++request;
    final repo = _repositories[widget.wallet] ??= _PortraitRepository(
      widget.wallet,
    );
    // Do not change controller state from within a widget build.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || ticket != request) return;
      final bytes = await repo.load(widget.personId);
      if (!mounted || ticket != request) return;
      if (bytes == null) {
        if (image != null) {
          setState(() {
            image?.dispose();
            image = null;
          });
        }
        return;
      }
      ui.Codec? codec;
      try {
        codec = await ui.instantiateImageCodec(
          bytes,
          targetWidth: 128,
          targetHeight: 128,
        );
        final frame = await codec.getNextFrame();
        if (!mounted || ticket != request) {
          frame.image.dispose();
          return;
        }
        setState(() {
          image?.dispose();
          image = frame.image;
        });
      } catch (_) {
        /* Initials remain usable if a portrait cannot be decoded. */
      } finally {
        codec?.dispose();
      }
    });
  }

  @override
  void dispose() {
    request++;
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    excludeSemantics: true,
    label: widget.semanticLabel ?? widget.name,
    selected: widget.selected,
    button: widget.onTap != null,
    onTap: widget.onTap,
    child: Tooltip(
      message: widget.name,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: SizedBox(
            width: 72,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: widget.size + 8,
                  height: widget.size + 8,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      width: 2,
                      color: widget.selected
                          ? Theme.of(context).colorScheme.primary
                          : Colors.transparent,
                    ),
                  ),
                  child: ClipOval(
                    child: ColoredBox(
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      child: image == null
                          ? Center(
                              child: Text(
                                widget.name.trim().isEmpty
                                    ? '?'
                                    : widget.name
                                          .trim()
                                          .characters
                                          .first
                                          .toUpperCase(),
                                style: TextStyle(
                                  fontSize: widget.size * .45,
                                  fontWeight: FontWeight.w600,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                            )
                          : RawImage(image: image, fit: BoxFit.cover),
                    ),
                  ),
                ),
                if (widget.showName) const SizedBox(height: 4),
                if (widget.showName)
                  Text(
                    widget.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      height: 1.15,
                      color: widget.nameColor,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Enlarges the saved encrypted portrait in memory; never exports an original.
class DocSafePortraitPreview extends StatefulWidget {
  const DocSafePortraitPreview({
    super.key,
    required this.wallet,
    required this.personId,
    required this.name,
    required this.revision,
    required this.action,
    required this.reviewedHead,
  });
  final ExperimentalWalletController wallet;
  final String personId, name;
  final ValueNotifier<int> revision;
  final ExperimentalWalletAction action;
  final Uint8List reviewedHead;
  @override
  State<DocSafePortraitPreview> createState() => _PortraitPreviewState();
}

class _PortraitPreviewState extends State<DocSafePortraitPreview> {
  late final Uint8List head;
  ui.Image? image;
  bool failed = false;
  bool get current =>
      widget.wallet.isCurrentAction(widget.action) &&
      listEquals(head, widget.wallet.reviewedListing?.head);
  @override
  void initState() {
    super.initState();
    head = Uint8List.fromList(widget.reviewedHead);
    WidgetsBinding.instance.addPostFrameCallback((_) => load());
  }

  Future<void> load() async {
    Uint8List? owned;
    ui.Codec? codec;
    try {
      if (!mounted || !current) return;
      final repo = _repositories[widget.wallet] ??= _PortraitRepository(
        widget.wallet,
      );
      final bytes = await repo.load(widget.personId);
      if (!mounted || !current) return;
      if (bytes == null) throw StateError('Portrait unavailable');
      owned = Uint8List.fromList(bytes);
      codec = await ui.instantiateImageCodec(
        owned,
        targetWidth: 512,
        targetHeight: 512,
        allowUpscaling: false,
      );
      final frame = await codec.getNextFrame();
      if (!mounted || !current) {
        frame.image.dispose();
        return;
      }
      setState(() => image = frame.image);
    } catch (_) {
      if (mounted && current) setState(() => failed = true);
    } finally {
      codec?.dispose();
      if (owned != null) owned.fillRange(0, owned.length, 0);
    }
  }

  @override
  void dispose() {
    image?.dispose();
    head.fillRange(0, head.length, 0);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: widget.revision,
    builder: (context, _, child) {
      if (!current) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && ModalRoute.of(context)?.isCurrent == true) {
            Navigator.pop(context);
          }
        });
        return const SizedBox.shrink();
      }
      return Dialog(
        insetPadding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 480,
            maxHeight: MediaQuery.sizeOf(context).height * .8,
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: interfaceMessage(context, 'Close photo preview'),
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: failed
                        ? const Center(
                            child: DocSafeText('Photo preview unavailable'),
                          )
                        : image == null
                        ? const Center(child: CircularProgressIndicator())
                        : InteractiveViewer(
                            minScale: 1,
                            maxScale: 3,
                            child: RawImage(
                              key: const ValueKey('profilePhotoPreview'),
                              image: image,
                              fit: BoxFit.contain,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
