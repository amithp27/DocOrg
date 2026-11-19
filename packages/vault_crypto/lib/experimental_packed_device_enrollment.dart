/// Explicit packed-reader enrollment candidate. DSER v2 keeps the legacy 223-byte
/// bootstrap/wrapper offsets but authenticated schema/minReader become 2/2.
/// Existing DSER v1 readers refuse the public header BEFORE unwrap. This codec
/// does not activate a reader, publish enrollment, upgrade data or delete v1.
library;
import 'dart:typed_data';
import 'package:sodium/sodium_sumo.dart';
import 'experimental_storage_compatibility.dart';

Uint8List _id(Uint8List b){if(b.length!=16 || b.every((v)=>v==0))throw ArgumentError('Packed enrollment identity');return Uint8List.fromList(b);}
final class ExperimentalPackedEnrollmentBootstrap {
  ExperimentalPackedEnrollmentBootstrap._(this._bytes);
  final Uint8List _bytes;
  Uint8List get vaultId=>Uint8List.fromList(_bytes.sublist(7,23));
  Uint8List get enrollmentId=>Uint8List.fromList(_bytes.sublist(23,39));
  Uint8List get keyId=>Uint8List.fromList(_bytes.sublist(39,55));
  Uint8List get wrappedRoot=>Uint8List.fromList(_bytes.sublist(55,155));
}
final class ExperimentalPackedEnrolledStore {
  ExperimentalPackedEnrolledStore._(this._store,this.createdAtUtc);
  final Uint8List _store;
  final DateTime createdAtUtc;
  Uint8List get storeId=>Uint8List.fromList(_store);
}
final class ExperimentalPackedEnrollmentCleanupRequired implements Exception {
  ExperimentalPackedEnrollmentCleanupRequired._(this._key,this.cause,this.cleanupError);
  SecureKey? _key;final Object? cause;final Object cleanupError;
  void retryClose(){final key=_key;if(key!=null){key.dispose();_key=null;}}
  @override String toString()=>'Packed enrollment derived-key cleanup required';
}
final class ExperimentalPackedDeviceEnrollment {
  ExperimentalPackedDeviceEnrollment._();
  static const encodedBytes=223,aadBytes=179;
  // SAME enrollment purpose/context, version-separated full AAD: DSER/v2/1/1.
  // Header7 +vault16+locator16+key16+wrapper100+nonce24 =179 AAD. Encrypted28
  // store16/timeMillisecondsU64BE8/schemaU16BE2/minReaderU16BE2 +tag16 =44.
  static const kdfContext='DSENRL01';
  static const _header=[68,83,69,82,2,1,1],_wrapper=[68,83,76,82,79,79,84,1];
  static const _word=4294967296,_maximumTimeMs=253402300799999;
  static ExperimentalPackedEnrollmentBootstrap inspect(Uint8List encoded){
    rejectExperimentalFutureStorageHeader(bytes:encoded,magic:const[68,83,69,82],maximumVersion:2,component:ExperimentalStorageComponent.enrollment);
    if(encoded.length!=223)throw const FormatException('Packed enrollment bounds');
    for(var i=0;i<7;i++){
      if(i>=4 && encoded[i]>_header[i])throw const ExperimentalUnsupportedStorageFormat(ExperimentalStorageComponent.enrollment);
      if(encoded[i]!=_header[i])throw const FormatException('Explicit packed enrollment v2 required');
    }
    final copy=Uint8List.fromList(encoded);
    for(final at in [7,23,39]){if(copy.sublist(at,at+16).every((v)=>v==0))throw const FormatException('Packed enrollment zero identity');}
    final result=ExperimentalPackedEnrollmentBootstrap._(copy);
    _validateWrapper(result.wrappedRoot,result.vaultId,result.keyId);return result;
  }
  static void _validateWrapper(Uint8List wrapper,Uint8List vault,Uint8List key){
    rejectExperimentalFutureStorageHeader(bytes:wrapper,magic:const[68,83,76,82,79,79,84],maximumVersion:1,component:ExperimentalStorageComponent.localRoot);
    if(wrapper.length!=100)throw const FormatException('Packed wrapped-root bounds');
    for(var i=0;i<8;i++){if(wrapper[i]!=_wrapper[i])throw const FormatException('Packed wrapped-root version');}
    for(var i=0;i<16;i++){if(wrapper[8+i]!=vault[i] || wrapper[24+i]!=key[i])throw const FormatException('Packed wrapped-root binding');}
  }
  static void _withKey({required SodiumSumo sodium,required SecureKey rootKey,
      required void Function() checkActive,required void Function(SecureKey) use}){
    if(rootKey.length!=32)throw ArgumentError('Packed enrollment root bounds');
    SecureKey? key;Object? failure;StackTrace? stack;
    try{checkActive();key=sodium.crypto.kdf.deriveFromKey(masterKey:rootKey,context:kdfContext,subkeyId:BigInt.zero,subkeyLen:32);checkActive();use(key);checkActive();}
    catch(e,s){failure=e;stack=s;}
    if(key!=null){try{key.dispose();}catch(e){throw ExperimentalPackedEnrollmentCleanupRequired._(key,failure,e);}}
    if(failure!=null)Error.throwWithStackTrace(failure,stack!);
  }
  static Uint8List seal({required SodiumSumo sodium,required SecureKey rootKey,
      required Uint8List vaultId,required Uint8List enrollmentId,required Uint8List keyId,
      required Uint8List storeId,required Uint8List wrappedRoot,required DateTime createdAtUtc,
      required void Function() checkActive}){
    final vault=_id(vaultId),locator=_id(enrollmentId),keyIdCopy=_id(keyId),store=_id(storeId);
    _validateWrapper(wrappedRoot,vault,keyIdCopy);
    if(!createdAtUtc.isUtc || createdAtUtc.millisecondsSinceEpoch<0 || createdAtUtc.millisecondsSinceEpoch>_maximumTimeMs)throw ArgumentError('Packed enrollment timestamp');
    Uint8List? plain,cipher,nonce;
    try{
      checkActive();nonce=sodium.randombytes.buf(24);if(nonce!.length!=24)throw const FormatException('Packed enrollment nonce');
      final aad=Uint8List.fromList([..._header,...vault,...locator,...keyIdCopy,...wrappedRoot,...nonce!]);
      plain=Uint8List(28)..setRange(0,16,store);
      final time=createdAtUtc.millisecondsSinceEpoch;
      ByteData.sublistView(plain!)..setUint32(16,time~/_word,Endian.big)..setUint32(20,time%_word,Endian.big)
        ..setUint16(24,2,Endian.big)..setUint16(26,2,Endian.big);
      _withKey(sodium:sodium,rootKey:rootKey,checkActive:checkActive,use:(key){cipher=sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(message:plain!,nonce:nonce!,key:key,additionalData:aad);});
      if(cipher!.length!=44)throw const FormatException('Packed enrollment ciphertext');
      checkActive();return Uint8List.fromList([...aad,...cipher!]);
    }finally{plain?.fillRange(0,plain!.length,0);cipher?.fillRange(0,cipher!.length,0);nonce?.fillRange(0,nonce!.length,0);}
  }
  static ExperimentalPackedEnrolledStore open({required SodiumSumo sodium,required SecureKey rootKey,
      required Uint8List encoded,required Uint8List expectedVaultId,required Uint8List expectedEnrollmentId,
      required Uint8List expectedKeyId,required Uint8List expectedStoreId,required void Function() checkActive}){
    final vault=_id(expectedVaultId),locator=_id(expectedEnrollmentId),keyId=_id(expectedKeyId),store=_id(expectedStoreId);
    final bootstrap=inspect(encoded),bytes=bootstrap._bytes;Uint8List? plain;
    try{
      if(!sodium.memcmp(vault,bootstrap.vaultId) || !sodium.memcmp(locator,bootstrap.enrollmentId) || !sodium.memcmp(keyId,bootstrap.keyId))throw const FormatException('Packed enrollment expected binding');
      _withKey(sodium:sodium,rootKey:rootKey,checkActive:checkActive,use:(key){plain=sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(cipherText:Uint8List.sublistView(bytes,179),nonce:Uint8List.sublistView(bytes,155,179),key:key,additionalData:Uint8List.sublistView(bytes,0,179));});
      final b=plain!;if(b.length!=28)throw const FormatException('Packed enrollment plaintext');
      final d=ByteData.sublistView(b),hi=d.getUint32(16,Endian.big),lo=d.getUint32(20,Endian.big);
      if(hi>_maximumTimeMs~/_word || hi==_maximumTimeMs~/_word && lo>_maximumTimeMs%_word ||
          d.getUint16(24,Endian.big)!=2 || d.getUint16(26,Endian.big)!=2 || !sodium.memcmp(store,Uint8List.sublistView(b,0,16)))throw const FormatException('Packed store/schema/minReader/time binding');
      checkActive();return ExperimentalPackedEnrolledStore._(store,DateTime.fromMillisecondsSinceEpoch(hi*_word+lo,isUtc:true));
    }finally{plain?.fillRange(0,plain!.length,0);bytes.fillRange(0,bytes.length,0);}
  }
}
