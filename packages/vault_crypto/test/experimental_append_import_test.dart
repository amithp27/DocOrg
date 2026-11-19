import 'dart:typed_data';
import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'experimental_paged_append_test.dart' show AppendStore,Lease;
import 'experimental_paged_document_import_test.dart' show ImportFaultSodium;
import 'support/paged_snapshot_fixture.dart';
import 'support/enrollment_memory_port.dart';
import 'support/paged_enrollment_fixture.dart';

/// Fresh adapter handle per opening; no actual native ownership claim.
final class ImportLease implements ExperimentalAppendLease {
  bool live=true;
  @override void checkCurrent(){if(!live)throw StateError('Test lease revoked');}
}
final class LeasedStore implements ExperimentalSyntheticCiphertextStore,ExperimentalAppendLeaseStore {
  LeasedStore(this.inner);
  final ExperimentalSyntheticCiphertextStore inner;
  final lease=ImportLease();
  final reads=<String,int>{};
  bool failClose=false;
  int closes=0,admissions=0;
  @override ExperimentalAppendLease get appendLease=>lease;
  @override Future<void> requireAppendLease(ExperimentalAppendLease exact,Uint8List expected) async {
    admissions++;lease.checkCurrent();final actual=await inner.readHead();lease.checkCurrent();
    if(!identical(exact,lease) || actual==null || pagedHex(actual)!=pagedHex(expected))throw StateError('Test exact head/lease');
  }
  @override String get fixtureId=>inner.fixtureId;
  @override void Function()? get onRevoked=>inner.onRevoked;
  @override set onRevoked(void Function()? callback)=>inner.onRevoked=callback;
  @override Stream<Uint8List> readObject(Uint8List id) async* {lease.checkCurrent();final key=pagedHex(id);reads[key]=(reads[key]??0)+1;yield* inner.readObject(id);}
  @override Future<Uint8List?> readHead()=>inner.readHead();
  @override Future<void> installObject(Uint8List id,Stream<Uint8List> bytes)=>inner.installObject(id,bytes);
  @override Future<void> commitHead(Uint8List? old,Uint8List next)=>inner.commitHead(old,next);
  @override Future<void> cancel() async {lease.live=false;await inner.cancel();}
  @override Future<void> close() async {lease.live=false;closes++;if(failClose)throw StateError('Test retained store close');await inner.close();}
}
final class LeasePort implements ExperimentalEnrollmentRootPort {
  LeasePort(this.inner);final MemoryPort inner;final stores=<LeasedStore>[];
  @override String? get enrollmentId=>inner.enrollmentId;
  @override Uint8List? get storeId=>inner.storeId;
  @override Future<ExperimentalSyntheticCiphertextStore> openStore({required bool create}) async {
    final result=LeasedStore(await inner.openStore(create:create));stores.add(result);return result;
  }
  @override Future<Uint8List> wrap(Uint8List root,Uint8List vault)=>inner.wrap(root,vault);
  @override Future<Uint8List> unwrap(Uint8List bytes,Uint8List vault)=>inner.unwrap(bytes,vault);
  @override Future<void> publishEnrollment(Uint8List bytes)=>inner.publishEnrollment(bytes);
  @override Future<Uint8List> loadEnrollment(String locator)=>inner.loadEnrollment(locator);
  @override Future<void> cancel()=>inner.cancel();
  @override Future<void> close()=>inner.close();
}

void main(){
  late SodiumSumo sodium;late PagedFixture fixture;late AppendStore store;
  final sessions=<ExperimentalPagedWalletSession>[],owners=<ExperimentalPagedAppendOwner>[];
  setUpAll(() async{sodium=await SodiumSumoInit.init();});
  setUp((){fixture=PagedFixture(sodium);store=AppendStore();});
  tearDown((){for(final owner in owners)owner.close();owners.clear();for(final session in sessions)session.close();sessions.clear();fixture.close();});
  ExperimentalPagedWalletSession session(){final s=fixture.session();sessions.add(s);return s;}
  Future<ExperimentalPagedAppendOwner> seed(ExperimentalPagedWalletSession s,int count) async {
    final docs=await fixture.documents(count),candidate=s.buildSnapshot(documents:docs,createdAtUtc:DateTime.utc(2026),nextObjectId:fixture.nextId,
        household:ExperimentalPrivateHousehold(profile:ExperimentalPrivateProfile(officialName:'Generated'),members:[ExperimentalFamilyMember(id:'family',name:'Fictional')]));
    await fixture.installPayloads(store);await fixture.install(store,candidate);fixture.releaseInputKeys();store.inner.head=candidate.head;
    final owner=await s.seedAppend(store:store,head:candidate.head,checkCurrent:(){});owners.add(owner);return owner;
  }
  Future<ExperimentalImportedDocument> add(ExperimentalPagedAppendOwner? append,{SodiumSumo? sdk,Stream<Uint8List>? source,Set<String> people=const {'self'},Uint8List? head})=>importExperimentalDocument(
      sodium:sdk??sodium,rootKey:fixture.root,vaultId:pagedId(1),store:store,plaintext:source??Stream.value(Uint8List.fromList([7,8,9])),
      sourceDisplayName:'Generated.bin',kind:ExperimentalDocumentKind.custom,customTypeName:'Generated',personIds:people,knownPeople:{'self','family'},
      reviewedHead:head??store.inner.head!,registerKeyRevocation:(_){},append:append);
  Future<void> oracle(ExperimentalPagedWalletSession s,ExperimentalPagedAppendOwner owner) async {
    final full=await s.verifyTraversal(head:owner.head,publishedHead:owner.head,source:store,checkCurrent:(){});
    expect(full.recordCount,owner.recordCount);expect(full.historySnapshots,owner.historySnapshots);
    expect(full.objects.length,owner.retainedObjectCount);
    expect(full.objects.fold<int>(0,(sum,o)=>sum+o.ciphertextBytes),owner.retainedCiphertextBytes);
    for(final object in full.objects){final known=owner.retainedObject(object.objectId)!;expect(known.kind,object.kind);expect(known.digest,object.digest);expect(known.ciphertextBytes,object.ciphertextBytes);}
    expect(full.metadata.household!.personIds,{'self','family'});
  }
  test('actual sequential imports and reupload retain one borrowed owner and match full oracle',() async {
    final s=session(),append=await seed(s,2),original={for(final e in store.inner.objects.entries)e.key:Uint8List.fromList(e.value)};
    for(var i=0;i<3;i++){await add(append,people:i==1?{'family'}:{'self'});s.checkActive();expect(append.isClosed,isFalse);await oracle(s,append);}
    final selected=await append.withDocument(pagedId(1000),(doc)async=>(payload:doc.assets.single.payloadId,created:doc.createdAtUtc,name:doc.name));
    final before=append.head;
    await replaceExperimentalDocumentAsset(sodium:sodium,rootKey:fixture.root,vaultId:pagedId(1),store:store,
        plaintext:Stream.value(Uint8List.fromList([6,5,4])),documentId:pagedId(1000),payloadId:selected.payload,
        reviewedHead:before,registerKeyRevocation:(_){},append:append);
    s.checkActive();await oracle(s,append);expect(append.recordCount,5);expect(append.historySnapshots,5);
    expect(await append.withDocument(pagedId(1000),(doc)async=>(created:doc.createdAtUtc,name:doc.name)),(created:selected.created,name:selected.name));
    for(final entry in original.entries)expect(store.inner.objects[entry.key],entry.value);
  });
  test('after seed, import reads no ancestor root and at most one old leaf payload set',() async {
    final s=session(),append=await seed(s,257),oldRoot=pagedHex(s.openHead(append.head).objectId);
    store.reads.clear();await add(append);
    expect(store.reads[oldRoot],isNull);
    final payloadReads=[for(var i=0;i<257;i++)store.reads[pagedHex(pagedId(100000+i))]??0];
    expect(payloadReads.where((n)=>n>0).length,lessThanOrEqualTo(128));expect(payloadReads.every((n)=>n<=1),isTrue);
    expect(payloadReads.where((n)=>n==0).length,greaterThanOrEqualTo(129));await oracle(s,append);
  });
  test('exact import accounting bounds accept equality and reject excess without allocating fixture data',() async {
    final s=session(),append=await seed(s,1),objects=100000-append.retainedObjectCount,bytes=8*1024*1024*1024-append.retainedCiphertextBytes;
    expect(append.hasImportCapacity(objects:objects,ciphertextBytes:bytes),isTrue);
    expect(append.hasImportCapacity(objects:objects+1,ciphertextBytes:bytes),isFalse);
    expect(append.hasImportCapacity(objects:objects,ciphertextBytes:bytes+1),isFalse);
    expect(()=>append.hasImportCapacity(objects:-1,ciphertextBytes:0),throwsArgumentError);
    expect(()=>append.hasImportCapacity(objects:0,ciphertextBytes:-1),throwsArgumentError);
    expect(store.inner.commits,0);
  });
  test('default public helper retains full verification path and exact history',() async {
    final s=session();await seed(s,3);store.reads.clear();await add(null);
    for(var i=0;i<3;i++)expect(store.reads[pagedHex(pagedId(100000+i))],greaterThan(0));
    final head=store.inner.head!,full=await s.verifyTraversal(head:head,publishedHead:head,source:store,checkCurrent:(){});
    expect(full.recordCount,4);expect(full.historySnapshots,2);
  });
  test('reminder import invalidates append and uses complete metadata-changing path',() async {
    final s=session(),append=await seed(s,1),old=append.head;
    await importExperimentalDocument(sodium:sodium,rootKey:fixture.root,vaultId:pagedId(1),store:store,
        plaintext:Stream.value(Uint8List.fromList([1,2])),sourceDisplayName:'Fictional passport',kind:ExperimentalDocumentKind.passport,
        personIds:{'self'},knownPeople:{'self'},reviewedHead:old,registerKeyRevocation:(_){},append:append,
        reminder:DocumentReminderDraft(date:ReminderDay(2030,1,1)));
    expect(append.isClosed,isTrue);s.checkActive();final head=store.inner.head!;
    final full=await s.verifyTraversal(head:head,publishedHead:head,source:store,checkCurrent:(){});
    expect(full.recordCount,2);expect(full.metadata.household!.profile.preferences!.expiryReminders,hasLength(1));
  });
  test('replacement source and failed import keep exact source and all old bytes',() async {
    final s=session(),append=await seed(s,1),head=append.head,old={for(final e in store.inner.objects.entries)e.key:Uint8List.fromList(e.value)};
    Stream<Uint8List> bad() async* {yield Uint8List.fromList([8]);throw StateError('Test source error');}
    await expectLater(add(append,source:bad()),throwsStateError);expect(append.isClosed,isTrue);expect(store.inner.head,head);
    for(final entry in old.entries)expect(store.inner.objects[entry.key],entry.value);s.checkActive();
  });
  test('stale reviewed head invalidates append before source consumption',() async {
    final s=session(),append=await seed(s,1),stale=Uint8List.fromList(append.head)..[128]=0;var read=false;
    // Ensure disagreement independently of random original last byte.
    stale[128]=append.head[128]^1;
    Stream<Uint8List> source() async* {read=true;yield Uint8List.fromList([1]);}
    await expectLater(add(append,source:source(),head:stale),throwsStateError);expect(read,isFalse);expect(append.isClosed,isTrue);
  });
  test('replaced lease and native cancellation refuse reuse without consuming source',() async {
    for(final reason in ['reopened','cancel']) {
      store=AppendStore();final s=session(),append=await seed(s,1);var read=false;
      if(reason=='reopened')store.lease=Lease();else store.lease.live=false;
      Stream<Uint8List> source() async* {read=true;yield Uint8List.fromList([1]);}
      await expectLater(add(append,source:source()),throwsStateError);expect(read,isFalse);expect(append.isClosed,isTrue);
      fixture.payloads.clear();
    }
  });
  test('synchronous lease revocation during plaintext reading stops publication',() async {
    final s=session(),append=await seed(s,1),old=append.head;
    Stream<Uint8List> source() async* {yield Uint8List.fromList([7]);store.lease.live=false;yield Uint8List.fromList([8]);}
    await expectLater(add(append,source:source()),throwsStateError);expect(append.isClosed,isTrue);expect(store.inner.head,old);expect(store.inner.commits,0);
  });
  test('one-use ticket cannot be reused or borrowed by another owner',() async {
    final s=session(),append=await seed(s,0),ticket=append.reserveImport(nextId:fixture.nextId);
    expect(append.isIdentityAvailable(ticket.documentId),isFalse);expect(append.isIdentityAvailable(ticket.payloadId),isFalse);
    final incoming=(await fixture.documents(1)).single;
    // Different selected ID cannot spend a ticket's reserved-document exception.
    await expectLater(append.mutate(documentId:incoming.documentId,change:(_)=>incoming,allowInsert:true,
        updatedAtUtc:DateTime.utc(2026),nextObjectId:fixture.nextId,importTicket:ticket),throwsStateError);
    expect(append.isClosed,isTrue);expect(store.inner.commits,0);
  });
  test('an exact import allocation is consumed once even before candidate publication',() async {
    final s=session(),append=await seed(s,0),ticket=append.reserveImport(nextId:fixture.nextId),input=(await fixture.documents(1)).single;
    final record=ExperimentalCatalogDocument(documentId:ticket.documentId,name:'Generated ticket',kind:input.kind,
        customTypeName:input.customTypeName,createdAtUtc:input.createdAtUtc,personIds:input.personIds,
        assets:[ExperimentalCatalogAsset(payloadId:ticket.payloadId,ciphertextBytes:input.assets.single.ciphertextBytes,
            digest:input.assets.single.digest,contentKey:fixture.keys.single)]);
    final candidate=await append.mutate(documentId:ticket.documentId,change:(_)=>record,allowInsert:true,
        updatedAtUtc:DateTime.utc(2026),nextObjectId:fixture.nextId,importTicket:ticket);
    expect(candidate.objects,isNotEmpty);expect(append.isIdentityAvailable(ticket.documentId),isFalse);
    await expectLater(append.mutate(documentId:ticket.documentId,change:(_)=>record,allowInsert:true,
        updatedAtUtc:DateTime.utc(2026),nextObjectId:fixture.nextId,importTicket:ticket),throwsStateError);
    expect(store.inner.commits,0);
  });
  test('failed content-key release invalidates append and retains exact retryable import owner',() async {
    final s=session(),append=await seed(s,1),faulty=ImportFaultSodium(sodium),head=append.head;
    Stream<Uint8List> source() async* {for(final key in faulty.keys)key.failClose=true;yield Uint8List.fromList([7]);}
    ExperimentalPagedImportCleanupRequired? held;
    try {await add(append,sdk:faulty,source:source());fail('Expected retained content-key cleanup');}
    on ExperimentalPagedImportCleanupRequired catch(error){held=error;}
    try {
      expect(held,isNotNull);expect(append.isClosed,isTrue);expect(store.inner.head,head);
      for(final key in faulty.keys)key.failClose=false;held!.retryClose();s.checkActive();
    } finally{for(final key in faulty.keys)key.failClose=false;held?.retryClose();}
  });
  test('post-CAS failure reports unknown, invalidates owner and preserves committed candidate',() async {
    final s=session(),append=await seed(s,1),old=append.head;store.inner.failAfterCommit=true;
    await expectLater(add(append),throwsA(isA<ExperimentalCommitOutcomeUnknown>()));
    expect(append.isClosed,isTrue);expect(store.inner.head,isNot(old));expect(store.inner.commits,1);s.checkActive();
  });

  Future<(MemoryPort,LeasePort)> enrollment(int count) async {
    final memory=MemoryPort();await prepareSyntheticDeviceEnrollment(port:memory,registerKeyRevocation:(_){});
    await seedPagedEnrollment(memory,count);return (memory,LeasePort(memory));
  }
  Future<ExperimentalImportedDocument> enrolledAdd(ExperimentalEnrolledWalletSession s,{Uint8List? head})=>s.importDocument(
      plaintext:Stream.value(Uint8List.fromList([7,8])),sourceDisplayName:'Fictional.bin',kind:ExperimentalDocumentKind.custom,
      customTypeName:'Generated',personIds:{'self'},knownPeople:{'self'},reviewedHead:head);
  test('opt-in enrolled imports retain source lease and nonappend mutation invalidates before reseed',() async {
    final (memory,port)=await enrollment(129);
    final s=await ExperimentalEnrolledWalletSession.unlock(port:port,locator:port.enrollmentId!,registerKeyRevocation:(_){},enableAppend:true);
    try {
      final store=port.stores.single;await enrolledAdd(s);final before=await store.readHead();store.reads.clear();
      await enrolledAdd(s);expect(store.reads[pagedHex(pagedId(100000))],isNull);
      final after=await store.readHead();expect(after,isNot(before));
      await s.renameDocument(documentId:pagedId(1000),reviewedHead:after!,name:'Renamed');
      store.reads.clear();await enrolledAdd(s);expect(store.reads[pagedHex(pagedId(100000))],greaterThan(0));
      expect(s.isClosed,isFalse);expect(port.stores,hasLength(1));
    }finally{await s.close();memory.dispose();}
  });
  test('enrolled default and source without capability retain full path',() async {
    for(final opted in [false,true]){
      final (memory,port)=await enrollment(2);
      final s=await ExperimentalEnrolledWalletSession.unlock(port:opted?memory:port,locator:memory.enrollmentId!,registerKeyRevocation:(_){},enableAppend:opted);
      try{await enrolledAdd(s);await enrolledAdd(s);if(!opted)expect(port.stores.single.admissions,0);}
      finally{await s.close();memory.dispose();}
    }
  });
  test('enrolled revocation and failed native close retain exact cleanup owner',() async {
    final (memory,port)=await enrollment(1);void Function()? revoke;
    final s=await ExperimentalEnrolledWalletSession.unlock(port:port,locator:port.enrollmentId!,registerKeyRevocation:(callback)=>revoke=callback,enableAppend:true);
    try {
      await enrolledAdd(s);final store=port.stores.single;store.failClose=true;revoke!();expect(s.isClosed,isTrue);
      await expectLater(enrolledAdd(s),throwsStateError);await expectLater(s.close(),throwsStateError);
      expect(store.closes,1);store.failClose=false;await s.close();expect(store.closes,2);expect(revoke,isNull);
    }finally{for(final store in port.stores)store.failClose=false;await s.close();memory.dispose();}
  });
}
