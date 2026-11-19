/// Portable CREATE/RESTORE preferred-wallet publication owner. No migration,
/// enrollment creation, root/store release, startup routing or anti-rollback.
library;
import 'dart:async';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as crypto;
import 'package:sodium/sodium_sumo.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_selection.dart';

enum ExperimentalWalletPreferencePhase { idle, readingPrevious, verifyingTarget, publishing,
  complete, reconciliationRequired, conflict, failed, cancelled, cleanupRequired }
Uint8List? _copy(Uint8List? b)=>b==null?null:Uint8List.fromList(b);
bool _same(Uint8List? a,Uint8List? b){if(a==null||b==null)return a==null&&b==null;if(a.length!=b.length)return false;for(var i=0;i<a.length;i++){if(a[i]!=b[i])return false;}return true;}
String _hex(Uint8List b)=>b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();

/// Public safe facts only. Published-known differs from successful completion:
/// a changed target head after CAS remains explicit uncertainty, not uncommitted.
final class ExperimentalWalletPreferenceCheckpoint {
  ExperimentalWalletPreferenceCheckpoint._(this.phase,this.publishedKnown,this.causeType,
      Uint8List? before,Uint8List? after,Uint8List? proposed,Uint8List? head,
      this.unjoinedCallbacks,this.lateErrorTypes)
      : _before=_copy(before),_after=_copy(after),_proposed=_copy(proposed),_head=_copy(head);
  final ExperimentalWalletPreferencePhase phase;
  final bool publishedKnown;
  final String? causeType;
  final Uint8List? _before,_after,_proposed,_head;
  Uint8List? get previousSelection=>_copy(_before);
  Uint8List? get observedSelection=>_copy(_after);
  Uint8List? get proposedSelection=>_copy(_proposed);
  Uint8List? get expectedHead=>_copy(_head);
  final List<String> unjoinedCallbacks,lateErrorTypes;
}
final class ExperimentalWalletPreferenceResult {
  ExperimentalWalletPreferenceResult._(Uint8List selection,Uint8List head)
      : _selection=Uint8List.fromList(selection),_head=Uint8List.fromList(head);
  final Uint8List _selection,_head;
  Uint8List get selection=>Uint8List.fromList(_selection);
  Uint8List get verifiedHead=>Uint8List.fromList(_head);
}
final class ExperimentalWalletPreferenceNeedsReconciliation implements Exception {
  ExperimentalWalletPreferenceNeedsReconciliation(this.checkpoint);
  final ExperimentalWalletPreferenceCheckpoint checkpoint;
  @override String toString()=>'Preferred-wallet outcome requires explicit reconciliation';
}
final class ExperimentalWalletPreferenceCleanupRequired implements Exception {
  ExperimentalWalletPreferenceCleanupRequired(this.owner);
  final ExperimentalWalletPreference owner;
  Future<void> retryClose()=>owner.close();
  @override String toString()=>'Preferred-wallet cleanup remains owned; borrowed root must stay retained';
}
/// Preallocated NO-IO owner of complete-target authentication. Implementations
/// retain ALL crypto/IO/failed-close capabilities, including failures delivered
/// after revoke. Neither callback settlement nor an error's type releases keys.
/// verify authenticates the exact enrollment/store/head and full wallet/history;
/// CREATE additionally requires empty genesis. revoke is synchronous; close ACK
/// proves every owned key/IO resource joined. Never close borrowed R0/store/ports.
abstract interface class ExperimentalWalletPreferenceVerifier {
  Future<void> verify(Uint8List expectedHead);
  void revoke();
  Future<void> close();
}
final class _Attempt {
  _Attempt(this.name,this.domain);final String name,domain;
  bool settled=false,joined=false;
  final _done=Completer<void>();
  Future<void> get done=>_done.future;
}

/// Register this exact owner BEFORE run's first IO. target MUST be captured by
/// actual Session authentication of its frozen enrollment, never an inspect hint.
/// verifier MUST authenticate the COMPLETE wallet/history and exact
/// enrollment/store under this live borrowed R0 at expectedHead. CREATE additionally
/// requires it prove a new EMPTY GENESIS. This owner does not re-open enrollment
/// with an unowned derived key, and cannot detect a lying trusted verifier.
/// The exact verifier owner is retained from construction, BEFORE any IO.
///
/// RESTORE establishes an explicit new trust anchor/fork: previous selection may
/// use an unrelated R0. Inspect its syntax only; NEVER MAC it under this R0 or carry
/// its unauthenticated guards. Migration lineage belongs to the adoption owner.
///
/// ordered readSelection MUST return the actual journal after SAME-root-port
/// cleanup ACK plus original publication LOCAL BODY settlement; only that proof
/// joins a lost publication callback. closeMetadataCallbacks MUST join ONLY this
/// owner's metadata/control IO, never cancel/close any root/store/port. Session
/// may release borrowed R0 only AFTER isReleased. close is explicit even on success.
final class ExperimentalWalletPreference {
  ExperimentalWalletPreference({required SodiumSumo sodium,required SecureKey rootKey,
      required ExperimentalWalletSelectionTarget target,required this.targetStore,
      required this.verifier,required this.readSelection,required this.publishSelection,
      required this.closeMetadataCallbacks,required this.checkCurrent,required this.nextOperationId,
      required this.kind,Future<Uint8List?> Function()? readCurrentHead,
      this.controlTimeout=const Duration(seconds:6),DateTime Function()? now})
      : _sodium=sodium,_root=rootKey,_target=target,_readHead=readCurrentHead??targetStore.readHead,
        _now=now??(()=>DateTime.now().toUtc()) {
    if(rootKey.length!=32 || kind==ExperimentalWalletSelectionKind.migrate ||
        targetStore.fixtureId!=_hex(target.storeId) || controlTimeout<=Duration.zero)throw ArgumentError('Exact create/restore preference binding required');
  }
  final SodiumSumo _sodium;final SecureKey _root;final ExperimentalWalletSelectionTarget _target;
  final ExperimentalSyntheticCiphertextStore targetStore;
  final Future<Uint8List?> Function() _readHead;
  final ExperimentalWalletPreferenceVerifier verifier;
  final Future<Uint8List?> Function() readSelection;
  final Future<void> Function(Uint8List? expected,Uint8List proposed) publishSelection;
  final Future<void> Function() closeMetadataCallbacks;
  final void Function() checkCurrent;
  final Uint8List Function() nextOperationId;
  final ExperimentalWalletSelectionKind kind;
  final Duration controlTimeout;
  final DateTime Function() _now;
  final _attempts=<_Attempt>[],_lateErrors=<String>[];
  final _keyFailures=<ExperimentalWalletSelectionCleanupRequired>[];
  final _revoked=Completer<void>(),_settled=Completer<void>();
  bool _begun=false,_inactive=false,_released=false,_publicationAttempted=false,_publishedKnown=false,_reconciling=false;
  Future<void>? _closing;
  Completer<void>? _reconciliationDone;
  Uint8List? _before,_after,_proposed,_head;
  Object? _cause;
  ExperimentalWalletPreferencePhase _phase=ExperimentalWalletPreferencePhase.idle;
  ExperimentalWalletPreferencePhase get phase=>_phase;
  bool get isReleased=>_released;
  ExperimentalWalletPreferenceCheckpoint get checkpoint=>ExperimentalWalletPreferenceCheckpoint._(
      _phase,_publishedKnown,_cause?.runtimeType.toString(),_before,_after,_proposed,_head,
      List.unmodifiable(_attempts.where((a)=>!a.settled&&!a.joined).map((a)=>a.name)),List.unmodifiable(_lateErrors));
  void _check(){if(_inactive||_released)throw StateError('Preference owner revoked');checkCurrent();if(_inactive)throw StateError('Preference owner revoked');
    if(targetStore.fixtureId!=_hex(_target.storeId))throw StateError('Target namespace replaced');}
  Future<T> _call<T>(String name,String domain,Future<T> Function() start,{bool bounded=true,bool cancellable=true}) {
    _attempts.removeWhere((a)=>a.settled||a.joined);
    final attempt=_Attempt(name,domain),result=Completer<T>();_attempts.add(attempt);Timer? timer;
    void fail(Object e,StackTrace s){timer?.cancel();if(!result.isCompleted)result.completeError(e,s);}
    // Actual settlement barrier exists BEFORE a reentrant callback can revoke.
    final observed=Future<T>.sync(start).then<void>((value){attempt.settled=true;attempt._done.complete();timer?.cancel();if(!result.isCompleted)result.complete(value);},onError:(Object e,StackTrace s){
      attempt.settled=true;attempt._done.complete();if(result.isCompleted && _lateErrors.length<16)_lateErrors.add(e.runtimeType.toString());fail(e,s);
    });
    observed.ignore(); // Actual/late callback errors have the handler above.
    if(bounded)timer=Timer(controlTimeout,()=>fail(TimeoutException('Preferred-wallet callback outcome unknown'),StackTrace.current));
    if(cancellable)_revoked.future.then((_)=>fail(StateError('Preference cancelled'),StackTrace.current));
    return result.future;
  }
  Future<Uint8List> _currentHead() async {
    final b=await _call('targetHead','head',_readHead);_check();
    if(b==null||b.length!=129 || b[0]!=68||b[1]!=83||b[2]!=87||b[3]!=72 ||
        (b[4]!=1&&b[4]!=2)||!_same(Uint8List.sublistView(b,5,21),_target.vaultId))throw const FormatException('Target head binding');
    return Uint8List.fromList(b);
  }
  Future<Uint8List?> _journal(String name) async {
    final raw=await _call(name,'metadata',readSelection);_check();
    if(raw!=null){if(raw.length!=1716)throw const FormatException('Selection bounds');ExperimentalWalletSelection.inspect(raw);}
    return _copy(raw);
  }
  Future<ExperimentalWalletPreferenceResult> run({required void Function(ExperimentalWalletPreference) registerOwner}) {
    if(_begun||_inactive||_released)throw StateError('Preference owner is one-shot');
    registerOwner(this);_begun=true;
    final result=Completer<ExperimentalWalletPreferenceResult>();
    result.future.ignore(); // Cancellation may precede the caller attaching its await.
    ()async{try{result.complete(await _execute());}catch(e,s){result.completeError(e,s);}finally{_settled.complete();}}();
    return result.future;
  }
  Future<ExperimentalWalletPreferenceResult> _execute() async {
    try {
      _check();_phase=ExperimentalWalletPreferencePhase.readingPrevious;
      _before=await _journal('previousSelection');
      if(kind==ExperimentalWalletSelectionKind.create && _before!=null)throw StateError('CREATE requires no previous selection');
      _head=await _currentHead();_phase=ExperimentalWalletPreferencePhase.verifyingTarget;
      await _call('completeTarget','verification',()=>verifier.verify(Uint8List.fromList(_head!)),bounded:false);_check();
      if(!_same(await _currentHead(),_head))throw StateError('Target head changed before publication');
      final operation=nextOperationId();
      if(_before!=null && _same(operation,Uint8List.sublistView(_before!,20,36)))throw StateError('Selection operation identity reused');
      final previous=_before==null?Uint8List(32):Uint8List.fromList(crypto.sha256.convert(_before!).bytes);
      try {
        _proposed=ExperimentalWalletSelection.seal(sodium:_sodium,rootKey:_root,record:ExperimentalWalletSelectionRecord(
          operationId:operation,predecessorSha256:previous,target:_target,kind:kind,createdAtUtc:_now()),checkActive:_check);
      }on ExperimentalWalletSelectionCleanupRequired catch(e){_keyFailures.add(e);rethrow;}
      _check();_phase=ExperimentalWalletPreferencePhase.publishing;_publicationAttempted=true;
      try{await _call('publishSelection','publication',()=>publishSelection(_copy(_before),Uint8List.fromList(_proposed!)));}
      catch(e){_cause=e;} // Never write again. Ordered actual readback decides outcome.
      _check();return await _observePublication();
    }catch(e){
      _cause=e;
      if(_phase!=ExperimentalWalletPreferencePhase.conflict)_phase=_publicationAttempted?ExperimentalWalletPreferencePhase.reconciliationRequired:
          _inactive?ExperimentalWalletPreferencePhase.cancelled:ExperimentalWalletPreferencePhase.failed;
      if(_publicationAttempted && e is! ExperimentalWalletPreferenceNeedsReconciliation) {
        throw ExperimentalWalletPreferenceNeedsReconciliation(checkpoint);
      }
      rethrow;
    }
  }
  Future<ExperimentalWalletPreferenceResult> _observePublication() async {
    _after=await _journal('orderedSelectionReadback');
    for(final a in _attempts.where((a)=>a.domain=='publication'))a.joined=true;
    if(!_same(_after,_proposed)) {
      _phase=_same(_after,_before)?ExperimentalWalletPreferencePhase.reconciliationRequired:ExperimentalWalletPreferencePhase.conflict;
      throw ExperimentalWalletPreferenceNeedsReconciliation(checkpoint);
    }
    _publishedKnown=true;
    if(!_same(await _currentHead(),_head)){_phase=ExperimentalWalletPreferencePhase.reconciliationRequired;
      _cause=StateError('Target head changed after known publication');
      throw ExperimentalWalletPreferenceNeedsReconciliation(checkpoint);}
    _check();_phase=ExperimentalWalletPreferencePhase.complete;
    return ExperimentalWalletPreferenceResult._(_proposed!,_head!);
  }
  /// Explicit read-only reconciliation of THIS exact attempted CAS. No write,
  /// new operation ID or new wallet allocation is ever performed here.
  Future<ExperimentalWalletPreferenceResult> reconcile() async {
    _check();if(!_publicationAttempted||_proposed==null||_reconciling||!_settled.isCompleted)throw StateError('No settled exact preference attempt');
    _reconciling=true;
    final settled=Completer<void>();_reconciliationDone=settled;
    try{return await _observePublication();}
    catch(e){
      _cause=e;
      if(_phase!=ExperimentalWalletPreferencePhase.conflict)_phase=ExperimentalWalletPreferencePhase.reconciliationRequired;
      if(e is! ExperimentalWalletPreferenceNeedsReconciliation)throw ExperimentalWalletPreferenceNeedsReconciliation(checkpoint);
      rethrow;
    }finally{_reconciling=false;settled.complete();}
  }
  void revoke(){
    if(_inactive||_released)return;_inactive=true;if(!_revoked.isCompleted)_revoked.complete();
    try{verifier.revoke();}catch(e){_cause=e;} // Close still MUST join exact verifier after revoke failure.
  }
  Future<void> cancel(){revoke();return close();}
  Future<void> close() {
    if(_released)return Future.value();revoke();
    final existing=_closing;if(existing!=null)return existing;
    final done=Completer<void>();_closing=done.future;
    _close().then((_) { _closing=null;done.complete(); },onError:(Object e,StackTrace s){_closing=null;_cause=e;_phase=ExperimentalWalletPreferencePhase.cleanupRequired;done.completeError(ExperimentalWalletPreferenceCleanupRequired(this),s);});
    return done.future;
  }
  Future<void> _close() async {
    // Live full verification has no short total timeout. A CLOSE ATTEMPT is
    // bounded/retryable: start exact verifier close before waiting so it can join
    // interrupted IO. Both its ACK AND original verify settlement are mandatory;
    // no metadata ACK/error classification may substitute for either proof.
    final actualVerification=_attempts.where((a)=>a.domain=='verification').map((a)=>a.done).toList();
    final verifierAck=_call('closeVerifier','verifierClose',verifier.close,cancellable:false);
    await Future.wait<void>([verifierAck,...actualVerification],eagerError:true).timeout(controlTimeout);
    for(final a in _attempts.where((a)=>a.domain=='verifierClose'))a.joined=true;
    if(_begun)await _settled.future;
    await _reconciliationDone?.future;
    for(final key in _keyFailures.toList()){key.close();_keyFailures.remove(key);}
    await _call('closeMetadata','metadataClose',closeMetadataCallbacks,cancellable:false);
    // This ACK contract joins only public metadata. It cannot join an unrelated
    // head callback; permanently lost head callbacks stay UNKNOWN/owned.
    for(final a in _attempts.where((a)=>a.domain=='metadata'||a.domain=='publication'||a.domain=='metadataClose'))a.joined=true;
    if(_attempts.any((a)=>!a.settled&&!a.joined))throw StateError('Unjoined preference callback remains unknown');
    _released=true;
  }
}
