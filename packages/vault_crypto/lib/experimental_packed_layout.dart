/// Encrypted physical-layout metadata candidate, NOT compaction, publication or
/// anti-rollback proof. CAS must preserve the SAME complete inventory/logical head
/// in old/new representations. Ordinary head2 appends may advance after the base;
/// readers MUST verify base ancestry on reopen, not treat this base as current.
/// Activation also requires authenticated DSER v2 old-reader refusal, native CAS,
/// Core closure/read integration and separate safe retirement. None occurs here.
library;
import 'dart:typed_data';
import 'package:sodium/sodium_sumo.dart';

Uint8List _fixed(Uint8List b,int n,{bool zero=false}) {
  if(b.length!=n || !zero && b.every((v)=>v==0)) throw ArgumentError('Packed identity/digest bounds');
  return Uint8List.fromList(b);
}
int _order(Uint8List a,Uint8List b) {
  for(var i=0;i<a.length;i++){final n=a[i].compareTo(b[i]);if(n!=0)return n;}return 0;
}
const _word=4294967296;
void _u64(Uint8List b,int at,int n){final d=ByteData.sublistView(b);d.setUint32(at,n~/_word,Endian.big);d.setUint32(at+4,n%_word,Endian.big);}
int _read64(Uint8List b,int at,int max){
  final d=ByteData.sublistView(b),hi=d.getUint32(at,Endian.big),lo=d.getUint32(at+4,Endian.big);
  if(hi>max~/_word || hi==max~/_word && lo>max%_word)throw const FormatException('Packed uint64 bounds');
  return hi*_word+lo;
}

/// SHA256 is over the EXACT native pack bytes, including framing. Computing and
/// independently verifying that digest/closure is the caller's responsibility.
final class ExperimentalPackDescriptor {
  ExperimentalPackDescriptor({required Uint8List storeId,required Uint8List generation,
      required this.length,required Uint8List sha256})
      : _store=_fixed(storeId,16),_generation=_fixed(generation,16),_sha=_fixed(sha256,32) {
    if(length<ExperimentalPackedLayout.minimumPackBytes || length>ExperimentalPackedLayout.maximumPackBytes ||
        length>ExperimentalPackedLayout.maximumExactInteger)throw ArgumentError('Pack length bounds');
  }
  final Uint8List _store,_generation,_sha;
  final int length;
  Uint8List get storeId=>Uint8List.fromList(_store);
  Uint8List get generation=>Uint8List.fromList(_generation);
  Uint8List get sha256=>Uint8List.fromList(_sha);
}
final class ExperimentalPackedLayoutRecord {
  ExperimentalPackedLayoutRecord({required Uint8List vaultId,required Uint8List storeId,
      required Uint8List generation,required Uint8List baseLogicalHead,
      required Uint8List predecessorSha256,required Iterable<ExperimentalPackDescriptor> packs})
      : _vault=_fixed(vaultId,16),_store=_fixed(storeId,16),_generation=_fixed(generation,16),
        _base=_fixed(baseLogicalHead,129),_previous=_fixed(predecessorSha256,32,zero:true),
        packs=List.unmodifiable(packs.take(17)) {
    if(this.packs.isEmpty || this.packs.length>16 ||
        _base[0]!=68 || _base[1]!=83 || _base[2]!=87 || _base[3]!=72 ||
        (_base[4]!=1 && _base[4]!=2) || _order(Uint8List.sublistView(_base,5,21),_vault)!=0) {
      throw ArgumentError('Packed base/head/count binding');
    }
    ExperimentalPackDescriptor? prior;
    for(final pack in this.packs){
      if(_order(pack._store,_store)!=0 || prior!=null && _order(prior._generation,pack._generation)>=0) {
        throw ArgumentError('Packed store/generation ordering');
      }
      prior=pack;
    }
  }
  final Uint8List _vault,_store,_generation,_base,_previous;
  final List<ExperimentalPackDescriptor> packs;
  Uint8List get vaultId=>Uint8List.fromList(_vault);
  Uint8List get storeId=>Uint8List.fromList(_store);
  Uint8List get generation=>Uint8List.fromList(_generation);
  Uint8List get baseLogicalHead=>Uint8List.fromList(_base);
  Uint8List get predecessorSha256=>Uint8List.fromList(_previous);
}
/// AEAD-authenticated metadata only. Not proof that any pack exists, its SHA256
/// matches, closure is complete, base is ancestral, or publication/retirement ran.
final class ExperimentalAuthenticatedPackedLayout {
  ExperimentalAuthenticatedPackedLayout._(this.record,Uint8List encoded)
      : _encoded=Uint8List.fromList(encoded);
  final ExperimentalPackedLayoutRecord record;
  final Uint8List _encoded;
  /// Exact opaque-byte binding, produced ONLY after codec.open authenticated
  /// these bytes. Does not verify pack existence, ancestry or wallet closure.
  bool bindsEncoded(Uint8List encoded) {
    if(encoded.length!=_encoded.length)return false;
    var different=0;for(var i=0;i<encoded.length;i++){different|=encoded[i]^_encoded[i];}
    return different==0;
  }
}
final class ExperimentalUnsupportedPackedLayout extends FormatException {
  const ExperimentalUnsupportedPackedLayout():super('Unsupported packed layout; preserve all representations');
}
/// Failed derived-key close retains the exact handle, never borrowed R0. The
/// seal/open result is withheld even when encryption/authentication succeeded.
final class ExperimentalPackedLayoutCleanupRequired implements Exception {
  ExperimentalPackedLayoutCleanupRequired._(this._key,this.cause,this.cleanupError);
  SecureKey? _key;
  final Object? cause;
  final Object cleanupError;
  void retryClose(){final key=_key;if(key!=null){key.dispose();_key=null;}}
  @override String toString()=>'Packed layout derived-key cleanup required';
}
final class ExperimentalPackedLayout {
  ExperimentalPackedLayout._();
  static const kdfContext='DSPACK01';
  static const aadBytes=84, maximumEncodedBytes=65536, maximumPacks=16;
  static const minimumPackBytes=132;
  static const maximumPackBytes=44+8*1024*1024*1024+100000*64+88;
  static const maximumExactInteger=9007199254740991;
  // DSPL/v1/suite1/purpose1/reserved0. AAD84: magic8,vault16,store16,
  // layoutGeneration16,nonce24,ciphertextLength u32BE (incl16-byte tag).
  // Plain: baseHead129,predecessorSHA25632,count1, N*{store16,gen16,u64BE,SHA32}.
  // Canonical total=84+162+72*N+16 = 334..1414. No fields/extensions/EOF slack.
  static const _header=[68,83,80,76,1,1,1,0];
  static void _withKey({required SodiumSumo sodium,required SecureKey rootKey,
      required void Function() checkActive,required void Function(SecureKey) use}) {
    if(rootKey.length!=32)throw ArgumentError('Packed root bounds');
    SecureKey? key;Object? failure;StackTrace? stack;
    try {
      checkActive();key=sodium.crypto.kdf.deriveFromKey(masterKey:rootKey,context:kdfContext,subkeyId:BigInt.zero,subkeyLen:32);
      checkActive();use(key);checkActive();
    }catch(e,s){failure=e;stack=s;}
    if(key!=null){try{key.dispose();}catch(e){throw ExperimentalPackedLayoutCleanupRequired._(key,failure,e);}}
    if(failure!=null)Error.throwWithStackTrace(failure,stack!);
  }
  static Uint8List _plain(ExperimentalPackedLayoutRecord r) {
    final b=Uint8List(162+72*r.packs.length)..setRange(0,129,r._base)..setRange(129,161,r._previous)..[161]=r.packs.length;
    for(var i=0;i<r.packs.length;i++){final at=162+72*i,p=r.packs[i];b.setRange(at,at+16,p._store);b.setRange(at+16,at+32,p._generation);_u64(b,at+32,p.length);b.setRange(at+40,at+72,p._sha);}return b;
  }
  static void _headerCheck(Uint8List bytes) {
    if(bytes.length<334 || bytes.length>maximumEncodedBytes)throw const FormatException('Packed envelope bounds');
    for(var i=0;i<8;i++){if(bytes[i]!=_header[i])throw const ExperimentalUnsupportedPackedLayout();}
    final length=ByteData.sublistView(bytes).getUint32(80,Endian.big);
    if(length<250 || length>1330 || (length-178)%72!=0 || bytes.length!=aadBytes+length)throw const FormatException('Packed ciphertext length/EOF');
  }
  static Uint8List seal({required SodiumSumo sodium,required SecureKey rootKey,
      required ExperimentalPackedLayoutRecord record,required void Function() checkActive}) {
    Uint8List? plain,cipher,nonce;
    try {
      checkActive();plain=_plain(record);nonce=sodium.randombytes.buf(24);
      if(nonce.length!=24)throw const FormatException('Packed nonce bounds');
      final aad=Uint8List(aadBytes)..setRange(0,8,_header)..setRange(8,24,record._vault)
        ..setRange(24,40,record._store)..setRange(40,56,record._generation)..setRange(56,80,nonce);
      ByteData.sublistView(aad).setUint32(80,plain.length+16,Endian.big);
      _withKey(sodium:sodium,rootKey:rootKey,checkActive:checkActive,use:(key){
        cipher=sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(message:plain!,nonce:nonce!,key:key,additionalData:aad);
      });
      if(cipher!.length!=plain.length+16)throw const FormatException('Packed ciphertext bounds');
      checkActive();return Uint8List.fromList([...aad,...cipher!]);
    } finally {plain?.fillRange(0,plain.length,0);cipher?.fillRange(0,cipher!.length,0);nonce?.fillRange(0,nonce.length,0);}
  }
  static ExperimentalAuthenticatedPackedLayout open({required SodiumSumo sodium,required SecureKey rootKey,
      required Uint8List encoded,required Uint8List expectedVaultId,required Uint8List expectedStoreId,
      required Uint8List expectedGeneration,required void Function() checkActive}) {
    final vault=_fixed(expectedVaultId,16),store=_fixed(expectedStoreId,16),generation=_fixed(expectedGeneration,16);
    _headerCheck(encoded);final bytes=Uint8List.fromList(encoded);Uint8List? plain;
    try {
      if(!sodium.memcmp(vault,Uint8List.sublistView(bytes,8,24)) || !sodium.memcmp(store,Uint8List.sublistView(bytes,24,40)) ||
          !sodium.memcmp(generation,Uint8List.sublistView(bytes,40,56)))throw const FormatException('Packed expected binding');
      _withKey(sodium:sodium,rootKey:rootKey,checkActive:checkActive,use:(key){
        plain=sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(cipherText:Uint8List.sublistView(bytes,84),
            nonce:Uint8List.sublistView(bytes,56,80),key:key,additionalData:Uint8List.sublistView(bytes,0,84));
      });
      final b=plain!;
      if(b.length<234 || b.length>1314 || b[161]<1 || b[161]>16 || b.length!=162+72*b[161])throw const FormatException('Packed body bounds/EOF');
      final packs=<ExperimentalPackDescriptor>[];
      try {
        for(var i=0;i<b[161];i++){final at=162+72*i;packs.add(ExperimentalPackDescriptor(storeId:Uint8List.sublistView(b,at,at+16),
          generation:Uint8List.sublistView(b,at+16,at+32),length:_read64(b,at+32,maximumPackBytes),sha256:Uint8List.sublistView(b,at+40,at+72)));}
        final record=ExperimentalPackedLayoutRecord(vaultId:vault,storeId:store,generation:generation,
            baseLogicalHead:Uint8List.sublistView(b,0,129),predecessorSha256:Uint8List.sublistView(b,129,161),packs:packs);
        checkActive();return ExperimentalAuthenticatedPackedLayout._(record,bytes);
      }on ArgumentError{throw const FormatException('Packed authenticated body invalid');}
    } finally {plain?.fillRange(0,plain!.length,0);bytes.fillRange(0,bytes.length,0);}
  }
}
