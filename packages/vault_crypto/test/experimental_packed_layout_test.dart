import 'dart:typed_data';
import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_packed_layout.dart';
import 'experimental_verified_stream_replay_test.dart' show FaultKey;

Uint8List packedId(int n)=>Uint8List(16)..[15]=n;
Uint8List packedHead()=>Uint8List(129)..setRange(0,5,[68,83,87,72,2])..setRange(5,21,packedId(1));
ExperimentalPackDescriptor descriptor(int n,{int? length,int store=2})=>ExperimentalPackDescriptor(
    storeId:packedId(store),generation:packedId(n),length:length??132,sha256:Uint8List(32)..fillRange(0,32,42));
ExperimentalPackedLayoutRecord record({int count=1})=>ExperimentalPackedLayoutRecord(vaultId:packedId(1),storeId:packedId(2),
    generation:packedId(3),baseLogicalHead:packedHead(),predecessorSha256:Uint8List(32),packs:List.generate(count,(i)=>descriptor(i+10)));
final class _Random implements Randombytes {
  @override Uint8List buf(int size)=>Uint8List.fromList(List.generate(size,(i)=>i));
  @override dynamic noSuchMethod(Invocation i)=>throw StateError('Unexpected randomness API');
}
final class PackedTestKdf implements Kdf {
  PackedTestKdf(this.inner);final Kdf inner;final keys=<FaultKey>[];final contexts=<String>[];bool failClose=false;
  @override SecureKey deriveFromKey({required SecureKey masterKey,required String context,required BigInt subkeyId,required int subkeyLen}){
    expect(subkeyId,BigInt.zero);expect(subkeyLen,32);contexts.add(context);
    final key=FaultKey(inner.deriveFromKey(masterKey:masterKey,context:context,subkeyId:subkeyId,subkeyLen:subkeyLen))..failClose=failClose;keys.add(key);return key;
  }
  @override dynamic noSuchMethod(Invocation i)=>throw StateError('Unexpected KDF API');
}
final class PackedTestAead implements Aead {
  PackedTestAead(this.inner);final Aead inner;Uint8List? message,decrypted;
  SecureKey real(SecureKey k)=>k is FaultKey?k.delegate:k;
  @override Uint8List encrypt({required Uint8List message,required Uint8List nonce,required SecureKey key,Uint8List? additionalData}){
    this.message=message;return inner.encrypt(message:message,nonce:nonce,key:real(key),additionalData:additionalData);
  }
  @override Uint8List decrypt({required Uint8List cipherText,required Uint8List nonce,required SecureKey key,Uint8List? additionalData})=>
      decrypted=inner.decrypt(cipherText:cipherText,nonce:nonce,key:real(key),additionalData:additionalData);
  @override dynamic noSuchMethod(Invocation i)=>throw StateError('Unexpected AEAD API');
}
final class _Crypto implements CryptoSumo {
  _Crypto(this.kdf,this.aeadXChaCha20Poly1305IETF);
  @override final Kdf kdf;
  @override final Aead aeadXChaCha20Poly1305IETF;
  @override dynamic noSuchMethod(Invocation i)=>throw StateError('Unexpected crypto API');
}
final class PackedTestSodium implements SodiumSumo {
  PackedTestSodium(this.inner){kdf=PackedTestKdf(inner.crypto.kdf);aead=PackedTestAead(inner.crypto.aeadXChaCha20Poly1305IETF);crypto=_Crypto(kdf,aead);}
  final SodiumSumo inner;late final PackedTestKdf kdf;late final PackedTestAead aead;
  @override late final CryptoSumo crypto;
  @override Randombytes get randombytes=>_Random();
  @override bool memcmp(Uint8List a,Uint8List b)=>inner.memcmp(a,b);
  @override dynamic noSuchMethod(Invocation i)=>throw StateError('Unexpected Sodium API');
}
/// Independent framing reference, deliberately bypassing production codec. It
/// creates authenticated malformed bodies and a deterministic full-wire vector.
Uint8List referenceEnvelope(SodiumSumo sodium,SecureKey root,Uint8List plain){
  final aad=Uint8List(84)..setRange(0,8,[68,83,80,76,1,1,1,0])..setRange(8,24,packedId(1))
    ..setRange(24,40,packedId(2))..setRange(40,56,packedId(3))..setRange(56,80,List.generate(24,(i)=>i));
  ByteData.sublistView(aad).setUint32(80,plain.length+16,Endian.big);
  final key=sodium.crypto.kdf.deriveFromKey(masterKey:root,context:'DSPACK01',subkeyId:BigInt.zero,subkeyLen:32);
  try{return Uint8List.fromList([...aad,...sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(message:plain,nonce:Uint8List.sublistView(aad,56,80),key:key,additionalData:aad)]);}
  finally{key.dispose();}
}
Uint8List vectorPlain({int count=1}){
  final b=Uint8List(162+72*count)..setRange(0,129,packedHead())..[161]=count;
  for(var i=0;i<count;i++){final at=162+72*i;b.setRange(at,at+16,packedId(2));b.setRange(at+16,at+32,packedId(i+10));
    ByteData.sublistView(b).setUint32(at+36,132,Endian.big);b.fillRange(at+40,at+72,42);}return b;
}
void main(){
  late SodiumSumo sodium;late SecureKey root;
  setUpAll(()async{sodium=await SodiumSumoInit.init();});
  setUp(()=>root=sodium.secureCopy(Uint8List.fromList(List.generate(32,(i)=>i))));tearDown(()=>root.dispose());
  Uint8List seal(ExperimentalPackedLayoutRecord r,{SodiumSumo? sdk,void Function()? active})=>ExperimentalPackedLayout.seal(sodium:sdk??sodium,rootKey:root,record:r,checkActive:active??(){});
  ExperimentalAuthenticatedPackedLayout open(Uint8List b,{SodiumSumo? sdk,int vault=1,int store=2,int generation=3,SecureKey? key})=>ExperimentalPackedLayout.open(
      sodium:sdk??sodium,rootKey:key??root,encoded:b,expectedVaultId:packedId(vault),expectedStoreId:packedId(store),expectedGeneration:packedId(generation),checkActive:(){});
  test('authenticated receipt binds copied exact encoded bytes only',(){
    final encoded=seal(record()),saved=Uint8List.fromList(encoded),receipt=open(encoded);
    expect(receipt.bindsEncoded(saved),isTrue);
    encoded[encoded.length-1]^=1;expect(receipt.bindsEncoded(encoded),isFalse);
    expect(receipt.bindsEncoded(saved),isTrue);expect(receipt.bindsEncoded(Uint8List.sublistView(saved,1)),isFalse);
    final foreign=seal(record(count:2));expect(open(foreign).bindsEncoded(saved),isFalse);
  });
  test('deterministic independent framing vector and immutable authenticated metadata',(){
    final sdk=PackedTestSodium(sodium),encoded=seal(record(),sdk:sdk),expected=referenceEnvelope(sodium,root,vectorPlain());
    expect(encoded,expected);expect(encoded.length,334);expect(encoded.sublist(0,8),[68,83,80,76,1,1,1,0]);
    expect(sdk.kdf.contexts,['DSPACK01']);expect(sdk.aead.message,everyElement(0));
    final opened=open(encoded);expect(opened.record.baseLogicalHead,packedHead());expect(opened.record.packs.single.length,132);
    opened.record.packs.single.sha256[0]=0;expect(opened.record.packs.single.sha256[0],42);
    opened.record.baseLogicalHead[0]=0;expect(opened.record.baseLogicalHead[0],68);expect(root.length,32);
  });
  test('all expected binding and wrong-root substitutions refuse without partial results',(){
    final encoded=seal(record());for(final args in [(9,2,3),(1,9,3),(1,2,9)]){expect(()=>open(encoded,vault:args.$1,store:args.$2,generation:args.$3),throwsFormatException);}
    final rebound=Uint8List.fromList(encoded)..[55]=9;
    expect(()=>open(rebound,generation:9),throwsA(anything)); // Even matching substituted expected ID cannot bypass AAD.
    final wrong=sodium.secureCopy(Uint8List(32));try{expect(()=>open(encoded,key:wrong),throwsA(anything));}finally{wrong.dispose();}
    for(final at in [8,24,40,56,84,213,286,encoded.length-1]){final bad=Uint8List.fromList(encoded)..[at]^=1;expect(()=>open(bad),throwsA(anything));}
  });
  test('unknown, short, trailing, oversized and noncanonical ciphertext lengths reject before KDF',(){
    final raw=seal(record()),sdk=PackedTestSodium(sodium);
    for(final b in [Uint8List(0),Uint8List(333),Uint8List(65537),Uint8List.fromList([...raw,0]),Uint8List.fromList(raw)..[4]=2,Uint8List.fromList(raw)..[7]=1,Uint8List.fromList(raw)..[83]=251]){
      expect(()=>open(b,sdk:sdk),throwsFormatException);
    }expect(sdk.kdf.keys,isEmpty);
  });
  test('authenticated malformed body rejects counts, store, digest, base and uint64 overflow',(){
    for(final mutate in <void Function(Uint8List)>[(b)=>b[161]=0,(b)=>b[161]=17,(b)=>b[20]=9,(b)=>b[177]=9,
      (b)=>b.fillRange(202,234,0),(b)=>b[194]=32,(b)=>b[201]=0]){
      final body=vectorPlain();mutate(body);expect(()=>open(referenceEnvelope(sodium,root,body)),throwsFormatException);
    }
    final reordered=vectorPlain(count:2)..setRange(178,194,packedId(11))..setRange(250,266,packedId(10));
    expect(()=>open(referenceEnvelope(sodium,root,reordered)),throwsFormatException);
    final duplicate=vectorPlain(count:2)..setRange(250,266,packedId(10));expect(()=>open(referenceEnvelope(sodium,root,duplicate)),throwsFormatException);
  });
  test('one through sixteen packs, native empty132 and max8GiB plus framing limits',(){
    expect(ExperimentalPackedLayout.maximumPackBytes,44+8*1024*1024*1024+100000*64+88);
    final maximum=ExperimentalPackedLayout.maximumPackBytes;
    expect(descriptor(1,length:maximum).length,maximum);
    final maxRecord=ExperimentalPackedLayoutRecord(vaultId:packedId(1),storeId:packedId(2),generation:packedId(3),baseLogicalHead:packedHead(),predecessorSha256:Uint8List(32),packs:[descriptor(1,length:maximum)]);
    expect(open(seal(maxRecord)).record.packs.single.length,maximum);
    for(final n in [0,131,maximum+1,9007199254740991]){expect(()=>descriptor(1,length:n),throwsArgumentError);}
    for(final n in [1,16]){final b=seal(record(count:n));expect(b.length,262+72*n);expect(open(b).record.packs.length,n);}
    expect(()=>record(count:0),throwsArgumentError);expect(()=>record(count:17),throwsArgumentError);
    expect(()=>ExperimentalPackedLayoutRecord(vaultId:packedId(1),storeId:packedId(2),generation:packedId(3),baseLogicalHead:packedHead(),predecessorSha256:Uint8List(32),packs:[descriptor(11),descriptor(10)]),throwsArgumentError);
  });
  test('failed key closes withhold seal/open results, wipe owned plaintext, and retry exact key only',(){
    final sdk=PackedTestSodium(sodium)..kdf.failClose=true;
    ExperimentalPackedLayoutCleanupRequired? failure;
    try{seal(record(),sdk:sdk);}on ExperimentalPackedLayoutCleanupRequired catch(e){failure=e;}
    expect(failure,isNotNull);expect(sdk.aead.message,everyElement(0));expect(root.length,32);
    sdk.kdf.keys.single.failClose=false;failure!.retryClose();failure.retryClose();expect(sdk.kdf.keys.single.closes,2);
    final encoded=seal(record()),reader=PackedTestSodium(sodium)..kdf.failClose=true;
    try{open(encoded,sdk:reader);}on ExperimentalPackedLayoutCleanupRequired catch(e){expect(reader.aead.decrypted,everyElement(0));reader.kdf.keys.single.failClose=false;e.retryClose();}
    expect(reader.kdf.keys.single.closes,2);
  });
  test('revocation after derivation disposes key and withholds ciphertext',(){
    final sdk=PackedTestSodium(sodium);var calls=0;
    expect(()=>seal(record(),sdk:sdk,active:(){if(++calls==3)throw StateError('revoked');}),throwsStateError);
    expect(sdk.kdf.keys.single.closes,1);expect(sdk.aead.message,isNull);expect(root.length,32);
  });
}
