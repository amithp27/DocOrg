import 'dart:typed_data';
import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';
import 'package:vault_crypto/experimental_packed_device_enrollment.dart';
import 'package:vault_crypto/experimental_storage_compatibility.dart';
import 'experimental_packed_layout_test.dart' show PackedTestSodium,packedId;

Uint8List wrapper()=>Uint8List(100)..setRange(0,8,[68,83,76,82,79,79,84,1])..setRange(8,24,packedId(1))..setRange(24,40,packedId(3));
Uint8List reference(SodiumSumo sodium,SecureKey root,Uint8List plain){
  final aad=Uint8List.fromList([68,83,69,82,2,1,1,...packedId(1),...packedId(2),...packedId(3),...wrapper(),...List.generate(24,(i)=>i)]);
  final key=sodium.crypto.kdf.deriveFromKey(masterKey:root,context:'DSENRL01',subkeyId:BigInt.zero,subkeyLen:32);
  try{return Uint8List.fromList([...aad,...sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(message:plain,nonce:Uint8List.sublistView(aad,155,179),key:key,additionalData:aad)]);}finally{key.dispose();}
}
Uint8List plain()=>Uint8List(28)..setRange(0,16,packedId(4))..[23]=1..[25]=2..[27]=2;
void main(){
  late SodiumSumo sodium;late SecureKey root;
  setUpAll(()async{sodium=await SodiumSumoInit.init();});setUp(()=>root=sodium.secureCopy(Uint8List.fromList(List.generate(32,(i)=>i))));tearDown(()=>root.dispose());
  Uint8List seal({SodiumSumo? sdk,void Function()? active})=>ExperimentalPackedDeviceEnrollment.seal(sodium:sdk??sodium,rootKey:root,
      vaultId:packedId(1),enrollmentId:packedId(2),keyId:packedId(3),storeId:packedId(4),wrappedRoot:wrapper(),createdAtUtc:DateTime.fromMillisecondsSinceEpoch(1,isUtc:true),checkActive:active??(){});
  ExperimentalPackedEnrolledStore open(Uint8List b,{SodiumSumo? sdk,int vault=1,int locator=2,int keyId=3,int store=4,SecureKey? key})=>ExperimentalPackedDeviceEnrollment.open(sodium:sdk??sodium,rootKey:key??root,
      encoded:b,expectedVaultId:packedId(vault),expectedEnrollmentId:packedId(locator),expectedKeyId:packedId(keyId),expectedStoreId:packedId(store),checkActive:(){});
  test('DSERv2 deterministic independent wire preserves223/bootstrap/wrapper/AAD offsets',(){
    final sdk=PackedTestSodium(sodium),encoded=seal(sdk:sdk);expect(encoded,reference(sodium,root,plain()));expect(encoded.length,223);
    expect(encoded.sublist(0,7),[68,83,69,82,2,1,1]);expect(encoded.sublist(55,155),wrapper());expect(encoded.sublist(155,179),List.generate(24,(i)=>i));
    expect(sdk.kdf.contexts,['DSENRL01']);expect(sdk.aead.message,everyElement(0));
    final boot=ExperimentalPackedDeviceEnrollment.inspect(encoded);boot.wrappedRoot[0]=0;expect(boot.wrappedRoot,wrapper());
    final opened=open(encoded);expect(opened.storeId,packedId(4));expect(opened.createdAtUtc.millisecondsSinceEpoch,1);opened.storeId[0]=99;expect(opened.storeId,packedId(4));
  });
  test('legacy reader refuses v2 public bootstrap before unwrap; explicit packed refuses v1',(){
    final encoded=seal();expect(()=>ExperimentalDeviceEnrollment.inspect(encoded),throwsA(isA<ExperimentalUnsupportedStorageFormat>()));
    final legacy=ExperimentalDeviceEnrollment.seal(sodium:sodium,rootKey:root,vaultId:packedId(1),enrollmentId:packedId(2),keyId:packedId(3),storeId:packedId(4),wrappedRoot:wrapper(),createdAtUtc:DateTime.utc(2026));
    final sdk=PackedTestSodium(sodium);expect(()=>open(legacy,sdk:sdk),throwsFormatException);expect(sdk.kdf.keys,isEmpty);
  });
  test('wrong expected binding/root, ciphertext/AAD substitutions and malformed/future refuse',(){
    final encoded=seal();
    for(final args in [(9,2,3,4),(1,9,3,4),(1,2,9,4),(1,2,3,9)]){expect(()=>open(encoded,vault:args.$1,locator:args.$2,keyId:args.$3,store:args.$4),throwsA(anything));}
    final wrong=sodium.secureCopy(Uint8List(32));try{expect(()=>open(encoded,key:wrong),throwsA(anything));}finally{wrong.dispose();}
    for(final at in [4,5,6,7,23,39,55,95,155,179,222]){final bad=Uint8List.fromList(encoded)..[at]^=1;expect(()=>open(bad),throwsA(anything));}
    for(final b in [Uint8List(0),Uint8List(222),Uint8List(224),Uint8List.fromList(encoded)..[4]=3]){expect(()=>open(b),throwsA(anything));}
  });
  test('authenticated body must bind schema2/minReader2 and bounded JS-safe time, no extension',(){
    for(final mutate in <void Function(Uint8List)>[(b)=>b[25]=1,(b)=>b[27]=1,(b)=>b[16]=32,(b)=>b[15]=9]){
      final b=plain();mutate(b);expect(()=>open(reference(sodium,root,b)),throwsFormatException);
    }
    expect(()=>open(reference(sodium,root,Uint8List(29))),throwsFormatException);
  });
  test('derived key cleanup failures withhold output, wipe temps and retry exact handle only',(){
    final sdk=PackedTestSodium(sodium)..kdf.failClose=true;
    ExperimentalPackedEnrollmentCleanupRequired? failure;
    try{seal(sdk:sdk);}on ExperimentalPackedEnrollmentCleanupRequired catch(e){failure=e;}
    expect(failure,isNotNull);expect(sdk.aead.message,everyElement(0));sdk.kdf.keys.single.failClose=false;failure!.retryClose();failure!.retryClose();expect(sdk.kdf.keys.single.closes,2);expect(root.length,32);
    final encoded=seal(),reader=PackedTestSodium(sodium)..kdf.failClose=true;
    try{open(encoded,sdk:reader);}on ExperimentalPackedEnrollmentCleanupRequired catch(e){expect(reader.aead.decrypted,everyElement(0));reader.kdf.keys.single.failClose=false;e.retryClose();}
    expect(reader.kdf.keys.single.closes,2);
  });
  test('revocation after derivation releases owned key and returns no record',(){
    final sdk=PackedTestSodium(sodium);var checks=0;
    expect(()=>seal(sdk:sdk,active:(){if(++checks==3)throw StateError('revoked');}),throwsStateError);
    expect(sdk.kdf.keys.single.closes,1);expect(root.length,32);
  });
}
