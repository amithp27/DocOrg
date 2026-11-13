import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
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
  });
  final ExperimentalWalletController wallet;
  final String personId, name;
  final bool selected;
  final VoidCallback? onTap;
  final double size;
  final Color? nameColor;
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
    label: widget.name,
    selected: widget.selected,
    button: widget.onTap != null,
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
                const SizedBox(height: 4),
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
