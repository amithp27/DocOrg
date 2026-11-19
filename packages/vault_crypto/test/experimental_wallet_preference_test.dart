import 'dart:async';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as crypto;
import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_preference.dart';
import 'package:vault_crypto/experimental_wallet_selection.dart';
import 'experimental_verified_stream_replay_test.dart' show FaultKey;

Uint8List id(int n)=>Uint8List(16)..[15]=n;
String hex(Uint8List b)=>b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
Uint8List head(int nonce)=>Uint8List(129)..setRange(0,5,[68,83,87,72,2])..setRange(5,21,id(1))..[128]=nonce;
ExperimentalWalletSelectionTarget target()=>ExperimentalWalletSelectionTarget(locator:id(2),vaultId:id(1),storeId:id(3),enrollmentSha256:Uint8List(32)..[31]=4);
final class Store implements ExperimentalSyntheticCiphertextStore {
  @override String fixtureId=hex(id(3));
  Uint8List? current=head(1);int closes=0,cancels=0;
  @override void Function()? onRevoked;
  @override Future<Uint8List?> readHead() async=>current==null?null:Uint8List.fromList(current!);
  @override Future<void> close() async{closes++;}
  @override Future<void> cancel() async{cancels++;}
  @override dynamic noSuchMethod(Invocation i)=>throw StateError('Preference must not mutate target ciphertext');
}
final class KdfFault implements Kdf {
  KdfFault(this.inner);final Kdf inner;final keys=<FaultKey>[];bool failClose=true;
  @override SecureKey deriveFromKey({required SecureKey masterKey,required String context,required BigInt subkeyId,required int subkeyLen}){
    expect(context,'DSSELC01');final k=FaultKey(inner.deriveFromKey(masterKey:masterKey,context:context,subkeyId:subkeyId,subkeyLen:subkeyLen))..failClose=failClose;keys.add(k);return k;
  }
  @override dynamic noSuchMethod(Invocation i)=>throw StateError('Unexpected KDF API');
}
final class AuthFault implements Auth {
  AuthFault(this.inner);final Auth inner;
  SecureKey actual(SecureKey k)=>k is FaultKey?k.delegate:k;
  @override int get bytes=>inner.bytes;
  @override int get keyBytes=>inner.keyBytes;
  @override Uint8List call({required Uint8List message,required SecureKey key})=>inner(message:message,key:actual(key));
  @override bool verify({required Uint8List tag,required Uint8List message,required SecureKey key})=>inner.verify(tag:tag,message:message,key:actual(key));
  @override SecureKey keygen()=>inner.keygen();
}
final class CryptoFault implements CryptoSumo {
  CryptoFault(this.kdf,this.auth);@override final Kdf kdf;@override final Auth auth;
  @override dynamic noSuchMethod(Invocation i)=>throw StateError('Unexpected crypto API');
}
final class SodiumFault implements SodiumSumo {
  SodiumFault(this.inner,this.crypto);final SodiumSumo inner;@override final CryptoSumo crypto;
  @override bool memcmp(Uint8List a,Uint8List b)=>inner.memcmp(a,b);
  @override dynamic noSuchMethod(Invocation i)=>throw StateError('Unexpected Sodium API');
}
final class Verifier implements ExperimentalWalletPreferenceVerifier {
  Verifier(this.action,{this.onClose});
  final Future<void> Function(Uint8List) action;
  final Future<void> Function()? onClose;
  Future<void>? actual;int revokes=0,closes=0;bool joinVerify=true;
  @override Future<void> verify(Uint8List expected){actual=Future<void>.sync(()=>action(expected));return actual!;}
  @override void revoke(){revokes++;}
  @override Future<void> close() async {
    closes++;if(onClose!=null)await onClose!();
    if(joinVerify){try{await actual;}catch(_){} }
  }
}
/// Actual Sodium derived keys, deliberately failing their real disposal through
/// FaultKey. This verifier retains exact handles before any await and owns retry;
/// its StateError type is NOT the service's key-ownership mechanism.
final class DerivedVerifier implements ExperimentalWalletPreferenceVerifier {
  DerivedVerifier(this.sodium,this.root,{this.gate});
  final SodiumSumo sodium;final SecureKey root;final Future<void>? gate;
  final keys=<FaultKey>[];final entered=Completer<void>();Future<void>? actual;int revokes=0,closes=0;
  @override Future<void> verify(Uint8List expected){actual=_verify();return actual!;}
  Future<void> _verify() async {
    final key=FaultKey(sodium.crypto.kdf.deriveFromKey(masterKey:root,context:'DSPHED01',subkeyId:BigInt.zero,subkeyLen:32))..failClose=true;
    keys.add(key);entered.complete(); // Own BEFORE async full verification/cleanup failure.
    if(gate!=null)await gate;
    key.dispose();keys.remove(key);
  }
  @override void revoke(){revokes++;}
  @override Future<void> close() async {
    closes++;try{await actual;}catch(_){} // Failed verification still leaves owned keys.
    for(final key in keys.toList()){key.dispose();keys.remove(key);}
  }
}
void main(){
  late SodiumSumo sodium;late SecureKey root;late Store store;
  late List<String> events;Uint8List? journal,proposed,expected;
  late List<ExperimentalWalletPreference> owners;
  late List<DerivedVerifier> derivedOwners;
  Future<void> Function()? verifierClose;
  Future<void> Function(Uint8List)? verify;
  Future<void> Function(Uint8List?,Uint8List)? publish;
  Future<Uint8List?> Function()? readJournal,readHead;
  Future<void> Function()? closeMetadata;
  bool current=true;int ids=0,writes=0;
  final releases=<void Function()>[];
  Completer<T> held<T>(T value){final g=Completer<T>();releases.add((){if(!g.isCompleted)g.complete(value);});return g;}
  setUpAll(()async{sodium=await SodiumSumoInit.init();});
  setUp((){root=sodium.secureCopy(Uint8List.fromList(List.generate(32,(i)=>i)));store=Store();events=[];owners=[];journal=null;proposed=null;expected=null;
    verify=null;publish=null;readJournal=null;readHead=null;closeMetadata=null;verifierClose=null;derivedOwners=[];current=true;ids=0;writes=0;releases.clear();});
  tearDown(()async{for(final release in releases)release();closeMetadata=null;verifierClose=null;for(final v in derivedOwners){for(final key in v.keys)key.failClose=false;}for(final owner in owners){await owner.close();}expect(store.closes,0);expect(store.cancels,0);expect(root.length,32);root.dispose();});
  ExperimentalWalletPreference owner({ExperimentalWalletSelectionKind kind=ExperimentalWalletSelectionKind.restore,SodiumSumo? sdk,ExperimentalWalletPreferenceVerifier? verifier}){
    final exactVerifier=verifier??Verifier((b)async{events.add('verify');if(verify!=null)await verify!(b);},onClose:()async{events.add('verifierClose');if(verifierClose!=null)await verifierClose!();});
    final o=ExperimentalWalletPreference(sodium:sdk??sodium,rootKey:root,target:target(),targetStore:store,kind:kind,
      verifier:exactVerifier,
      readCurrentHead:()async{events.add('head');return readHead!=null?await readHead!():await store.readHead();},
      readSelection:()async{events.add('read');return readJournal!=null?await readJournal!():journal==null?null:Uint8List.fromList(journal!);},
      publishSelection:(before,next)async{writes++;events.add('publish');expected=before==null?null:Uint8List.fromList(before);proposed=Uint8List.fromList(next);
        if(publish!=null){await publish!(before,next);}else{journal=Uint8List.fromList(next);}},
      closeMetadataCallbacks:()async{events.add('metadataClose');if(closeMetadata!=null)await closeMetadata!();},
      checkCurrent:(){if(!current)throw StateError('Session changed');},nextOperationId:()=>id(30+ ++ids),
      now:()=>DateTime.utc(2026),controlTimeout:const Duration(milliseconds:25));owners.add(o);return o;
  }
  Future<ExperimentalWalletPreferenceResult> run(ExperimentalWalletPreference o)=>o.run(registerOwner:(exact){expect(identical(o,exact),isTrue);events.add('registered');});
  Uint8List old({SecureKey? key})=>ExperimentalWalletSelection.seal(sodium:sodium,rootKey:key??root,record:ExperimentalWalletSelectionRecord(
      operationId:id(9),predecessorSha256:Uint8List(32),target:ExperimentalWalletSelectionTarget(locator:id(7),vaultId:id(8),storeId:id(6),enrollmentSha256:Uint8List(32)..[31]=5),
      kind:ExperimentalWalletSelectionKind.create,createdAtUtc:DateTime.utc(2025)),checkActive:(){});
  test('CREATE verified empty genesis writes once, exact CAS and explicit metadata-only release',()async{
    final o=owner(kind:ExperimentalWalletSelectionKind.create);final result=await run(o);
    expect(events.first,'registered');expect(events.indexOf('verify'),lessThan(events.indexOf('publish')));expect(writes,1);expect(expected,isNull);expect(o.isReleased,isFalse);
    final opened=ExperimentalWalletSelection.open(sodium:sodium,rootKey:root,encoded:result.selection,expectedTarget:target(),checkActive:(){});
    expect(opened.record.kind,ExperimentalWalletSelectionKind.create);expect(opened.record.guards,isEmpty);expect(opened.record.isGenesis,isTrue);
    await o.close();expect(o.isReleased,isTrue);expect(events.last,'metadataClose');
  });
  test('RESTORE unrelated old MAC is syntax only, SHA predecessor bound, no false continuity guards',()async{
    final unrelated=sodium.secureCopy(Uint8List(32)..[0]=99);try{journal=old(key:unrelated);}finally{unrelated.dispose();}
    final before=Uint8List.fromList(journal!),o=owner();final result=await run(o);
    expect(expected,before);final parsed=ExperimentalWalletSelection.open(sodium:sodium,rootKey:root,encoded:result.selection,expectedTarget:target(),checkActive:(){});
    expect(parsed.record.kind,ExperimentalWalletSelectionKind.restore);expect(parsed.record.guards,isEmpty);
    expect(parsed.record.predecessorSha256,crypto.sha256.convert(before).bytes);expect(writes,1);
  });
  test('CREATE with previous selection refuses; migration kind and foreign target namespace reject',()async{
    journal=old();await expectLater(run(owner(kind:ExperimentalWalletSelectionKind.create)),throwsStateError);expect(writes,0);
    expect(()=>owner(kind:ExperimentalWalletSelectionKind.migrate),throwsArgumentError);
    store.fixtureId=hex(id(99));expect(()=>owner(),throwsArgumentError);store.fixtureId=hex(id(3));
  });
  test('malformed/future old journal refuses before full verification or publication',()async{
    for(final b in [Uint8List(1715),old()..[4]=2,old()..[8]=99]){
      journal=b;final o=owner();await expectLater(run(o),throwsFormatException);await o.close();
    }expect(writes,0);expect(events.where((e)=>e=='verify'),isEmpty);
  });
  test('missing target, incomplete closure and foreign authenticated callback binding refuse',()async{
    store.current=null;await expectLater(run(owner()),throwsFormatException);store.current=head(1);
    for(final message in ['missing history ancestor','wrong frozen enrollment/store']){verify=(b)async{throw FormatException(message);};await expectLater(run(owner()),throwsFormatException);}
    expect(writes,0);
  });
  test('changed Session authority during trusted verification cannot admit publication',()async{
    verify=(b)async{current=false;};final o=owner();await expectLater(run(o),throwsStateError);expect(writes,0);current=true;
  });
  test('head changes before CAS prevents publication; no fabricated preferred state',()async{
    verify=(b)async{expect(b,head(1));store.current=head(2);};final o=owner();await expectLater(run(o),throwsStateError);expect(writes,0);expect(o.checkpoint.publishedKnown,isFalse);
  });
  test('known publication with changed post-CAS head is explicit uncertainty, not uncommitted',()async{
    publish=(before,next)async{journal=Uint8List.fromList(next);store.current=head(2);};final o=owner();
    await expectLater(run(o),throwsA(isA<ExperimentalWalletPreferenceNeedsReconciliation>()));expect(writes,1);expect(o.checkpoint.publishedKnown,isTrue);
    expect(o.checkpoint.expectedHead,head(1));expect(o.checkpoint.observedSelection,proposed);
  });
  test('lost publication ACK reconciles exact proposed via ordered actual journal without retry',()async{
    final lost=held<void>(null);publish=(before,next)async{journal=Uint8List.fromList(next);await lost.future;};final o=owner();
    final result=await run(o);expect(result.selection,journal);expect(writes,1);expect(o.checkpoint.publishedKnown,isTrue);
    await o.close();expect(o.isReleased,isTrue);lost.completeError(StateError('late old codec'));
    await Future<void>.delayed(Duration.zero);expect(writes,1);
  });
  test('exact old means explicit read-only reconciliation; other canonical head is conflict',()async{
    journal=old();publish=(b,n)async{throw StateError('CAS refused or ACK lost');};final o=owner();
    await expectLater(run(o),throwsA(isA<ExperimentalWalletPreferenceNeedsReconciliation>()));expect(o.phase,ExperimentalWalletPreferencePhase.reconciliationRequired);
    await expectLater(o.reconcile(),throwsA(isA<ExperimentalWalletPreferenceNeedsReconciliation>()));expect(writes,1);
    journal=Uint8List.fromList(proposed!);expect((await o.reconcile()).selection,proposed);expect(writes,1);
    final conflict=owner();publish=(b,n)async{journal=old()..[35]=88;};
    await expectLater(run(conflict),throwsA(isA<ExperimentalWalletPreferenceNeedsReconciliation>()));expect(conflict.phase,ExperimentalWalletPreferencePhase.conflict);
  });
  test('lost publication and ordered readback remain owned until actual metadata join proof',()async{
    var reads=0;final lostPublish=held<void>(null),lostRead=held<Uint8List?>(null),lostClose=held<void>(null);
    readJournal=()async{if(++reads==1)return null;return lostRead.future;};
    publish=(b,n)=>lostPublish.future;closeMetadata=()=>lostClose.future;final o=owner();
    await expectLater(run(o),throwsA(isA<ExperimentalWalletPreferenceNeedsReconciliation>()));expect(writes,1);expect(o.checkpoint.publishedKnown,isFalse);
    expect(o.checkpoint.unjoinedCallbacks,containsAll(['publishSelection','orderedSelectionReadback']));
    await expectLater(o.close(),throwsA(isA<ExperimentalWalletPreferenceCleanupRequired>()));expect(o.isReleased,isFalse);
    closeMetadata=null;await o.close();expect(o.isReleased,isTrue);expect(writes,1);
  });
  test('live full verification has no short timeout; cancelled cleanup attempt is bounded and retryable',()async{
    final gate=held<void>(null),entered=Completer<void>();verify=(b)async{entered.complete();await gate.future;};final o=owner();
    final running=expectLater(run(o),throwsStateError);await entered.future;
    await Future<void>.delayed(const Duration(milliseconds:60));expect(o.phase,ExperimentalWalletPreferencePhase.verifyingTarget);
    await expectLater(o.cancel(),throwsA(isA<ExperimentalWalletPreferenceCleanupRequired>()));await running;expect(o.isReleased,isFalse);
    gate.complete();await Future<void>.delayed(Duration.zero);await o.close();expect(o.isReleased,isTrue);expect(writes,0);
  });
  test('actual derived verifier key disposal failure is retained after ordinary verification error',()async{
    final verifier=DerivedVerifier(sodium,root);derivedOwners.add(verifier);final o=owner(verifier:verifier);
    await expectLater(run(o),throwsStateError);expect(verifier.keys.length,1);expect(writes,0);
    await expectLater(o.close(),throwsA(isA<ExperimentalWalletPreferenceCleanupRequired>()));expect(o.isReleased,isFalse);
    expect(events.where((e)=>e=='metadataClose'),isEmpty);expect(root.length,32);
    verifier.keys.single.failClose=false;await o.close();expect(verifier.keys,isEmpty);expect(o.isReleased,isTrue);expect(verifier.revokes,1);
  });
  test('late actual verifier key disposal failure after cancel cannot be released by metadata ACK',()async{
    final gate=held<void>(null),verifier=DerivedVerifier(sodium,root,gate:gate.future);derivedOwners.add(verifier);final o=owner(verifier:verifier);
    final running=expectLater(run(o),throwsStateError);
    await verifier.entered.future.timeout(const Duration(seconds:1));
    await expectLater(o.cancel(),throwsA(isA<ExperimentalWalletPreferenceCleanupRequired>()));await running;
    expect(o.isReleased,isFalse);expect(verifier.keys.length,1);gate.complete();await Future<void>.delayed(Duration.zero);
    await expectLater(o.close(),throwsA(isA<ExperimentalWalletPreferenceCleanupRequired>()));expect(o.isReleased,isFalse);expect(verifier.keys.length,1);
    expect(events.where((e)=>e=='metadataClose'),isEmpty);expect(root.length,32);
    verifier.keys.single.failClose=false;await o.close();expect(o.isReleased,isTrue);expect(verifier.keys,isEmpty);
  });
  test('failed exact verifier close retries even when verify settled normally',()async{
    var closes=0;verifierClose=()async{if(++closes==1)throw StateError('retained verifier IO');};final o=owner();await run(o);
    await expectLater(o.close(),throwsA(isA<ExperimentalWalletPreferenceCleanupRequired>()));expect(o.isReleased,isFalse);
    expect(events.where((e)=>e=='metadataClose'),isEmpty);await o.close();expect(o.isReleased,isTrue);expect(closes,2);
  });
  test('verifier close ACK alone cannot join a permanently lost original verify callback',()async{
    final gate=held<void>(null),entered=Completer<void>();
    final verifier=Verifier((b)async{entered.complete();await gate.future;})..joinVerify=false;
    final o=owner(verifier:verifier);final running=expectLater(run(o),throwsStateError);await entered.future;
    await expectLater(o.cancel(),throwsA(isA<ExperimentalWalletPreferenceCleanupRequired>()));await running;
    expect(verifier.closes,1);expect(o.isReleased,isFalse);expect(events.where((e)=>e=='metadataClose'),isEmpty);
    gate.complete();await Future<void>.delayed(Duration.zero);await o.close();expect(o.isReleased,isTrue);
  });
  test('metadata cleanup failure retains owner, retry exact ACK releases without borrowed root disposal',()async{
    var closes=0;closeMetadata=()async{if(++closes==1)throw StateError('retained descriptor');};final o=owner();await run(o);
    await expectLater(o.close(),throwsA(isA<ExperimentalWalletPreferenceCleanupRequired>()));expect(o.isReleased,isFalse);await o.close();expect(closes,2);expect(o.isReleased,isTrue);
  });
  test('failed derived MAC-key close is retained and cannot publish/replace root',()async{
    final kdf=KdfFault(sodium.crypto.kdf),sdk=SodiumFault(sodium,CryptoFault(kdf,AuthFault(sodium.crypto.auth)));final o=owner(sdk:sdk);
    await expectLater(run(o),throwsA(isA<ExperimentalWalletSelectionCleanupRequired>()));expect(writes,0);
    await expectLater(o.close(),throwsA(isA<ExperimentalWalletPreferenceCleanupRequired>()));expect(o.isReleased,isFalse);
    kdf.keys.single.failClose=false;await o.close();expect(o.isReleased,isTrue);expect(root.length,32);
  });
  test('lost metadata ACK retains cleanup owner until retry proof; lost head remains UNKNOWN',()async{
    final lost=held<void>(null);closeMetadata=()=>lost.future;final o=owner();await run(o);
    await expectLater(o.close(),throwsA(isA<ExperimentalWalletPreferenceCleanupRequired>()));expect(o.isReleased,isFalse);closeMetadata=null;await o.close();expect(o.isReleased,isTrue);
    lost.completeError(StateError('late metadata failure'));await Future<void>.delayed(Duration.zero);
    final headGate=held<Uint8List?>(head(1));readHead=()=>headGate.future;final unknown=owner();
    await expectLater(run(unknown),throwsA(isA<TimeoutException>()));await expectLater(unknown.close(),throwsA(isA<ExperimentalWalletPreferenceCleanupRequired>()));expect(unknown.isReleased,isFalse);
    headGate.complete(head(1));await Future<void>.delayed(Duration.zero);await unknown.close();expect(unknown.isReleased,isTrue);
  });
}
