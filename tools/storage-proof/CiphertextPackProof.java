import dev.docorg.docorg.storage.ExperimentalCiphertextPack;
import dev.docorg.docorg.storage.ExperimentalCiphertextPack.*;
import dev.docorg.docorg.storage.ExperimentalCiphertextPack.Reader;
import java.io.*;
import java.nio.*;
import java.nio.channels.*;
import java.nio.file.*;
import java.nio.file.attribute.PosixFilePermission;
import java.security.MessageDigest;
import java.util.*;

/** Finite synthetic host proof. No Android/crypto/authenticated-layout admission. */
public final class CiphertextPackProof {
    static final String STORE=id(900001), GEN=id(900002);
    static final Active LIVE=()->{};
    static int assertions;
    interface Checked {void run() throws Exception;}
    static void ok(boolean value,String label){assertions++;if(!value)throw new AssertionError(label);}
    static void denied(Checked action,String label)throws Exception {
        try{action.run();}catch(IOException expected){assertions++;return;}throw new AssertionError("Accepted "+label);
    }
    static String id(int n){return String.format(Locale.ROOT,"%032x",n);}
    static byte[] hash(byte[] value)throws Exception{return MessageDigest.getInstance("SHA-256").digest(value);}
    static byte[] bytes(int n){return new byte[]{(byte)n,(byte)(n>>>8),(byte)(n>>>16)};}
    static byte[] readAll(InputStream input)throws IOException {
        ByteArrayOutputStream out=new ByteArrayOutputStream();byte[] buffer=new byte[4096];int n;
        while((n=input.read(buffer))!=-1){ok(n<=65536,"bounded region read");out.write(buffer,0,n);}return out.toByteArray();
    }
    static Descriptor pack(Path path,Map<String,byte[]> objects)throws Exception {
        Builder builder=new Builder(LIVE);
        try {
            builder.start(path,STORE,GEN);
            for(Map.Entry<String,byte[]> entry:objects.entrySet()) {
                byte[] value=entry.getValue();builder.add(entry.getKey(),value.length,hash(value),()->new ByteArrayInputStream(value));
            }
            return builder.finishCandidate();
        }finally{builder.close();}
    }
    static int tocStart(byte[] pack){return pack.length-88-(int)ByteBuffer.wrap(pack,pack.length-80,8).getLong();}
    static void repair(byte[] pack)throws Exception {
        int footer=pack.length-88,toc=tocStart(pack);
        System.arraycopy(hash(Arrays.copyOfRange(pack,0,toc)),0,pack,footer+16,32);
        System.arraycopy(hash(Arrays.copyOfRange(pack,toc,footer)),0,pack,footer+48,32);
    }
    static void reject(Path root,String label,byte[] bytes)throws Exception {
        Path target=root.resolve(label+".pack");Files.write(target,bytes,StandardOpenOption.CREATE_NEW);
        Reader reader=new Reader(LIVE);try{denied(()->reader.startCandidate(target,STORE,GEN),label);}finally{reader.close();}
    }
    static byte[] copy(byte[] source){return source.clone();}
    static void malformed(Path root,byte[] valid)throws Exception {
        byte[] v=copy(valid);v[0]^=1;reject(root,"header",v);
        v=copy(valid);v[7]=2;reject(root,"version",v);
        v=copy(valid);v[10]^=1;reject(root,"store",v);
        v=copy(valid);v[30]^=1;reject(root,"generation",v);
        v=copy(valid);v[43]=1;reject(root,"reserved",v);
        v=copy(valid);v[44]^=1;reject(root,"content",v);
        v=copy(valid);v[v.length-88]^=1;reject(root,"footer",v);
        v=copy(valid);v[v.length-1]=1;reject(root,"footer-reserved",v);
        reject(root,"truncated",Arrays.copyOf(valid,valid.length-1));
        reject(root,"trailing",Arrays.copyOf(valid,valid.length+1));
        reject(root,"short",new byte[131]);
        int start=tocStart(valid);
        v=copy(valid);System.arraycopy(v,start,v,start+64,16);repair(v);reject(root,"duplicate",v);
        v=copy(valid);byte[] row=Arrays.copyOfRange(v,start,start+64);
        System.arraycopy(v,start+64,v,start,64);System.arraycopy(row,0,v,start+64,64);repair(v);reject(root,"unsorted",v);
        v=copy(valid);Arrays.fill(v,start,start+16,(byte)0);repair(v);reject(root,"zero-id",v);
        v=copy(valid);ByteBuffer.wrap(v).putLong(start+16,Long.MAX_VALUE);repair(v);reject(root,"offset-overflow",v);
        v=copy(valid);ByteBuffer.wrap(v).putLong(start+24,Long.MAX_VALUE);repair(v);reject(root,"length-overflow",v);
        v=copy(valid);ByteBuffer.wrap(v).putLong(start+24,-1);repair(v);reject(root,"negative-length",v);
        v=copy(valid);ByteBuffer.wrap(v).putLong(start+16,45);repair(v);reject(root,"gap",v);
        v=copy(valid);ByteBuffer.wrap(v).putLong(start+16,44);repair(v);reject(root,"overlap",v);
        v=copy(valid);v[start+32]^=1;repair(v);reject(root,"member-digest",v);
        v=copy(valid);ByteBuffer.wrap(v).putInt(v.length-84,100001);reject(root,"count-budget",v);
        v=copy(valid);ByteBuffer.wrap(v).putLong(v.length-80,Long.MAX_VALUE);reject(root,"toc-overflow",v);
        // Hashes recomputed after a payload substitution are structurally valid but
        // cannot pass the descriptor bound to the original authenticated-layout input.
        v=copy(valid);v[44]^=1;
        System.arraycopy(hash(Arrays.copyOfRange(v,44,47)),0,v,start+128+32,32);repair(v);
        Path changed=root.resolve("rehashed.pack");Files.write(changed,v);
        Reader candidate=new Reader(LIVE);try{candidate.startCandidate(changed,STORE,GEN);ok(true,"rehashed candidate structurally valid without authentication");}finally{candidate.close();}
        Reader reader=new Reader(LIVE);Descriptor expected=new Descriptor(STORE,GEN,valid.length,hash(valid));
        try{denied(()->reader.startTrusted(changed,expected),"rehashed untrusted substitution");}finally{reader.close();}
    }
    static final class FlakyChannel implements SeekableByteChannel {
        final SeekableByteChannel inner;int closes;boolean fail=true;
        FlakyChannel(SeekableByteChannel inner){this.inner=inner;}
        public int read(ByteBuffer b)throws IOException{return inner.read(b);}
        public int write(ByteBuffer b)throws IOException{return inner.write(b);}
        public long position()throws IOException{return inner.position();}
        public SeekableByteChannel position(long n)throws IOException{inner.position(n);return this;}
        public long size()throws IOException{return inner.size();}
        public SeekableByteChannel truncate(long n)throws IOException{inner.truncate(n);return this;}
        public boolean isOpen(){return inner.isOpen();}
        public void close()throws IOException{closes++;if(fail){fail=false;throw new IOException("injected channel close");}inner.close();}
    }
    static final class FlakyChannels implements ExperimentalCiphertextPack.Channels {
        FlakyChannel owned;
        public SeekableByteChannel createNew(Path p)throws IOException{return owned=new FlakyChannel(ExperimentalCiphertextPack.FILES.createNew(p));}
        public SeekableByteChannel openRead(Path p)throws IOException{return owned=new FlakyChannel(ExperimentalCiphertextPack.FILES.openRead(p));}
        public void force(SeekableByteChannel c)throws IOException{ExperimentalCiphertextPack.FILES.force(((FlakyChannel)c).inner);}
    }
    static void cleanupProof(Path root,Path valid)throws Exception {
        FlakyChannels channels=new FlakyChannels();Builder builder=new Builder(LIVE,channels);int[] closes={0};
        builder.start(root.resolve("failed-close.pack"),STORE,GEN);
        InputStream source=new ByteArrayInputStream(new byte[]{1}) {
            public void close()throws IOException{closes[0]++;if(closes[0]==1)throw new IOException("injected source close");super.close();}
        };
        denied(()->builder.add(id(1),1,hash(new byte[]{1}),()->source),"source close");
        denied(builder::finishCandidate,"failed builder cannot finish");
        denied(builder::close,"channel close");
        ok(closes[0]==2 && channels.owned.closes==1 && channels.owned.isOpen(),"exact source and failed channel retained");
        builder.close();ok(channels.owned.closes==2 && !channels.owned.isOpen(),"channel retried");
        builder.close();ok(channels.owned.closes==2,"closed channel not repeated");
        ok(Files.size(root.resolve("failed-close.pack"))==45,"failed bytes retained");
        FlakyChannels reads=new FlakyChannels();Reader reader=new Reader(LIVE,reads);reader.startCandidate(valid,STORE,GEN);
        InputStream member=reader.open(id(1));denied(reader::close,"active streams retain owner");
        denied(member::read,"close immediately revokes stream");ok(reads.owned.closes==0,"channel not closed under active stream");
        member.close();denied(reader::close,"reader failed channel close");
        ok(reads.owned.isOpen(),"reader exact failed close retained");reader.close();ok(reads.owned.closes==2,"reader retry");
    }
    static void sourceFailures(Path root)throws Exception {
        for(String kind:Arrays.asList("short","long","digest","nonprogress","readerror")) {
            Builder builder=new Builder(LIVE);Path path=root.resolve("source-"+kind+".pack");int[] closes={0};
            builder.start(path,STORE,GEN);
            byte[] value=kind.equals("short")?new byte[1]:(kind.equals("digest")?new byte[2]:new byte[3]);
            InputStream source=new ByteArrayInputStream(value) {
                public int read(byte[] b,int off,int len){if(kind.equals("nonprogress"))return 0;return super.read(b,off,len);}
                public void close()throws IOException{closes[0]++;super.close();}
            };
            Source opener=()->{if(kind.equals("readerror"))throw new IOException("injected source open");return source;};
            denied(()->builder.add(id(1),2,new byte[32],opener),"source "+kind);
            builder.close();ok(closes[0]==(kind.equals("readerror")?0:1),"failed source ownership "+kind);
            ok(Files.exists(path),"failed pack retained "+kind);
        }
        Builder invalid=new Builder(LIVE);invalid.start(root.resolve("invalid-id.pack"),STORE,GEN);
        denied(()->invalid.add("../escape",0,hash(new byte[0]),()->new ByteArrayInputStream(new byte[0])),"path identity");invalid.close();
        Builder tooLarge=new Builder(LIVE);tooLarge.start(root.resolve("too-large.pack"),STORE,GEN);
        denied(()->tooLarge.add(id(1),ExperimentalCiphertextPack.MAX_OBJECT_BYTES+1,new byte[32],()->{throw new AssertionError("opened over-budget source");}),"object budget");tooLarge.close();
        Builder duplicate=new Builder(LIVE);duplicate.start(root.resolve("source-duplicate.pack"),STORE,GEN);
        duplicate.add(id(1),0,hash(new byte[0]),()->new ByteArrayInputStream(new byte[0]));
        denied(()->duplicate.add(id(1),0,hash(new byte[0]),()->new ByteArrayInputStream(new byte[0])),"duplicate input");duplicate.close();
    }
    public static void main(String[] args)throws Exception {
        Path root=Paths.get(args[0]);Files.createDirectories(root);
        Map<String,byte[]> objects=new LinkedHashMap<>();objects.put(id(3),new byte[]{9,8,7});objects.put(id(2),new byte[0]);
        objects.put(id(1),new byte[]{1,2,3});Path valid=root.resolve("basic.pack");Descriptor descriptor=pack(valid,objects);
        // First member by ID is physically last: TOC canonical order is independent of writes.
        Reader basic=new Reader(LIVE);basic.startTrusted(valid,descriptor);List<Member> members=basic.members();
        ok(members.size()==3 && members.get(0).objectId.equals(id(1)) && members.get(0).offset==47,"unsorted insertion, sorted TOC");
        for(Member member:members){InputStream input=basic.open(member.objectId);try{ok(Arrays.equals(readAll(input),objects.get(member.objectId)),"opaque and empty roundtrip");}finally{input.close();}}
        denied(()->basic.open(id(4)),"unknown member");denied(()->basic.open("../x"),"member traversal");basic.close();
        byte[] original=Files.readAllBytes(valid);
        Builder overwrite=new Builder(LIVE);try{denied(()->overwrite.start(valid,STORE,GEN),"fresh-only target");}finally{overwrite.close();}
        ok(Arrays.equals(original,Files.readAllBytes(valid)),"existing target preserved");
        // Malformed fixture nonempty ID1 region starts47, ID3 starts44.
        malformed(root,original);
        cleanupProof(root,valid);sourceFailures(root);
        Map<String,byte[]> scale=new LinkedHashMap<>();for(int n=10000;n>=1;n--)scale.put(id(n),bytes(n));
        Path scalePath=root.resolve("scale.pack");Descriptor scaleDescriptor=pack(scalePath,scale);
        Reader reader=new Reader(LIVE);reader.startTrusted(scalePath,scaleDescriptor);
        ok(reader.members().size()==10000,"10k complete inventory");
        for(Member member:reader.members()){InputStream input=reader.open(member.objectId);try{ok(Arrays.equals(readAll(input),scale.get(member.objectId)),"10k member");}finally{input.close();}}reader.close();
        Map<String,byte[]> large=new LinkedHashMap<>();byte[] payload=new byte[180000];new Random(7).nextBytes(payload);large.put(id(1),payload);
        Path largePath=root.resolve("large.pack");Descriptor largeDescriptor=pack(largePath,large);
        boolean[] live={true};Reader cancel=new Reader(()->{if(!live[0])throw new IOException("cancelled");});cancel.startTrusted(largePath,largeDescriptor);
        InputStream stream=cancel.open(id(1));byte[] buffer=new byte[300000];ok(stream.read(buffer)==65536,"bounded large read");live[0]=false;
        denied(()->stream.read(buffer),"cancelled read");live[0]=true;denied(()->cancel.open(id(1)),"cancel terminal");stream.close();cancel.close();
        boolean[] builderLive={true};Builder cancelBuilder=new Builder(()->{if(!builderLive[0])throw new IOException("cancelled");});
        Path cancelPath=root.resolve("cancelled.pack");cancelBuilder.start(cancelPath,STORE,GEN);
        denied(()->cancelBuilder.add(id(1),payload.length,hash(payload),()->new ByteArrayInputStream(payload){public int read(byte[] b,int off,int len){int n=super.read(b,off,len);builderLive[0]=false;return n;}}),"builder cancellation during copy");
        cancelBuilder.close();ok(Files.exists(cancelPath),"cancel candidate retained");
        Set<PosixFilePermission> permissions=Files.getPosixFilePermissions(valid);
        Files.setPosixFilePermissions(valid,Collections.singleton(PosixFilePermission.OWNER_READ));
        try{Reader readonly=new Reader(LIVE);try{readonly.startTrusted(valid,descriptor);InputStream input=readonly.open(id(1));try{readAll(input);}finally{input.close();}}finally{readonly.close();}}
        finally{Files.setPosixFilePermissions(valid,permissions);}
        ok(Arrays.equals(original,Files.readAllBytes(valid)),"read-only source bytes preserved");
        Reader wrong=new Reader(LIVE);try{denied(()->wrong.startCandidate(valid,STORE,id(900003)),"wrong exact generation");}finally{wrong.close();}
        Reader nullDescriptor=new Reader(LIVE);try{denied(()->nullDescriptor.startTrusted(valid,null),"missing authenticated descriptor");}finally{nullDescriptor.close();}
        Map<String,byte[]> empty=new LinkedHashMap<>();Path emptyPath=root.resolve("empty.pack");Descriptor emptyDescriptor=pack(emptyPath,empty);
        Reader emptyReader=new Reader(LIVE);try{emptyReader.startTrusted(emptyPath,emptyDescriptor);ok(emptyReader.members().isEmpty(),"empty generation");}finally{emptyReader.close();}
        System.out.println("PASS_CIPHERTEXT_PACK objects=10000 assertions="+assertions+" host-only; no authentication/adoption/reclamation claim");
    }
}
