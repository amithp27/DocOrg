import '../l10n/interface_text.dart';

// Generated-wallet private viewer candidate. No global image cache, external
// application, plaintext path or fallback. Native originals/frames are bounded.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'private_document_view_adapter.dart';
import '../main.dart' show DocSafeIconAction, muted;

class ExperimentalPrivateDocumentPage extends StatefulWidget {
  const ExperimentalPrivateDocumentPage({
    super.key,
    required this.wallet,
    this.workflowLocking = false,
    required this.revision,
    required this.scope,
    required this.documentId,
    required this.payloadId,
    required this.reviewedHead,
    required this.createView,
  });
  final bool workflowLocking;
  final ExperimentalWalletController wallet;
  final ValueNotifier<int> revision;
  final ExperimentalWalletAction scope;
  final Uint8List documentId, payloadId, reviewedHead;
  final ExperimentalPrivateDocumentView Function() createView;
  @override
  State<ExperimentalPrivateDocumentPage> createState() =>
      _PrivateDocumentState();
}

class _PrivateDocumentState extends State<ExperimentalPrivateDocumentPage>
    with WidgetsBindingObserver {
  ExperimentalPrivateDocumentView? sink;
  ExperimentalDocumentViewLease? lease;
  ui.Image? image;
  bool revoked = false, loading = true, disposing = false;
  String? error;
  int page = 0, pages = 1, request = 0;
  bool get current =>
      !revoked &&
      widget.wallet.isCurrentAction(widget.scope) &&
      listEquals(widget.wallet.reviewedListing?.head, widget.reviewedHead);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.revision.addListener(changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !disposing) {
        final state = WidgetsBinding.instance.lifecycleState;
        if (widget.workflowLocking &&
            state != null &&
            state != AppLifecycleState.resumed) {
          didChangeAppLifecycleState(state);
        } else {
          unawaited(open());
        }
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    if (widget.workflowLocking) {
      conceal();
      unawaited(widget.wallet.lock().catchError((Object _) {}));
    }
    // Entry-only authentication: app switching keeps this session and view.
    // Route disposal and actual key/session revocation still release the view.
  }

  void conceal() {
    if (revoked) return;
    revoked = true;
    request++;
    image?.dispose();
    image = null;
    sink?.revoke();
    lease?.revoke();
    if (mounted && !disposing) setState(() => loading = false);
  }

  void changed() {
    if (!current) conceal();
  }

  Future<void> open() async {
    try {
      if (!current) throw StateError('View context revoked');
      final staging = widget.createView();
      sink = staging;
      staging.onRevoked = conceal;
      final opened = await widget.wallet.stagePrivateDocument(
        documentId: widget.documentId,
        payloadId: widget.payloadId,
        reviewedHead: widget.reviewedHead,
        action: widget.scope,
        createQuarantine: () => staging,
      );
      lease = opened;
      if (!mounted || !current) {
        await opened.close();
        return;
      }
      await render(0);
    } catch (_) {
      try {
        await lease?.close();
        await sink?.discard();
      } catch (_) {
        /* Session retains failed native cleanup; no fallback. */
      }
      if (mounted && !revoked) {
        setState(() {
          loading = false;
          error = 'This file cannot be viewed privately yet. The original is unchanged.';
        });
      }
    }
  }

  Future<void> render(int selected) async {
    if (!current || selected < 0 || selected >= pages && selected != 0) return;
    final ticket = ++request;
    image?.dispose();
    image = null;
    setState(() => loading = true);
    ExperimentalPrivateFrame? frame;
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? decoded;
    var phase = 0;
    try {
      lease!.checkActive();
      phase = 1;
      frame = await sink!.render(kind: 'auto', page: selected);
      if (!mounted || !current || ticket != request) {
        throw StateError('Late private frame');
      }
      phase = 2;
      buffer = await ui.ImmutableBuffer.fromUint8List(frame.rgba);
      phase = 3;
      descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: frame.width,
        height: frame.height,
        rowBytes: frame.width * 4,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      phase = 4;
      codec = await descriptor.instantiateCodec();
      phase = 5;
      decoded = (await codec.getNextFrame()).image;
      if (!mounted || !current || ticket != request) {
        throw StateError('Late private image');
      }
      phase = 6;
      lease!.checkActive();
      setState(() {
        image = decoded;
        decoded = null;
        page = frame!.page;
        pages = frame.pages;
        loading = false;
        error = null;
      });
    } catch (failure) {
      if (kDebugMode) {
        // Fixed phase/type only: never document bytes, identifiers or messages.
        debugPrint(
          'DOCSAFE_PRIVATE_VIEW_FAILURE phase=$phase type=${failure.runtimeType}',
        );
      }
      if (mounted && current && ticket == request) {
        setState(() {
          loading = false;
          error = 'Private viewing is unavailable. Return and try again.';
        });
      }
    } finally {
      decoded?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
      frame?.dispose();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    disposing = true;
    widget.revision.removeListener(changed);
    conceal();
    sink?.onRevoked = null;
    unawaited(() async {
      try {
        await lease?.close();
        await sink?.discard();
      } catch (_) {
        /* Native/session owner retains uncertain cleanup. */
      }
    }());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const DocSafeText('View')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: revoked
                  ? const DocSafeText('View closed. Return to your wallet.')
                  : error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: DocSafeText(
                        error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: muted),
                      ),
                    )
                  : loading
                  ? const CircularProgressIndicator()
                  : Semantics(
                      label: interfaceMessage(
                        context,
                        'Private document preview',
                      ),
                      image: true,
                      child: InteractiveViewer(
                        child: RawImage(image: image, fit: BoxFit.contain),
                      ),
                    ),
            ),
          ),
          if (!revoked && pages > 1)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 24,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DocSafeIconAction(
                    icon: Icons.chevron_left_rounded,
                    label: 'Previous',
                    tooltip: 'Previous page',
                    onPressed: loading || page == 0
                        ? null
                        : () => render(page - 1),
                  ),
                  Text('${page + 1} / $pages'),
                  DocSafeIconAction(
                    icon: Icons.chevron_right_rounded,
                    label: 'Next',
                    tooltip: 'Next page',
                    onPressed: loading || page + 1 == pages
                        ? null
                        : () => render(page + 1),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}
