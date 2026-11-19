package dev.docorg.docorg.storage;

import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.channels.SeekableByteChannel;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Debug-only immutable opaque ciphertext pack candidate. No encryption, MAC, source
 * authentication, layout publication, enrollment, reclamation or source deletion.
 * Caller must continuously pin the source generation and check session liveness.
 * Reader callers must hold an immutable generation lease through all member streams;
 * this codec does not exclude same-UID writers or provide a filesystem lock.
 * Register Builder/Reader BEFORE start; after any failure retry close on that exact
 * owner. A failed operation is terminal, but cleanup remains retryable.
 *
 * Big endian: header44 = DSPK/u32 version1/store16/generation16/u32 zero;
 * insertion-order payload; sorted TOC (id16/u64 offset/u64 length/SHA25632);
 * footer88 = DSPF/u32 count/u64 TOClength/SHA256(header+payload)/SHA256(TOC)/
 * u32 footerlength88/u32 zero. IDs are nonzero lowercase hexadecimal16-byte IDs.
 * Every payload byte belongs to exactly one entry; empty entries own no bytes.
 * SHA256 is integrity only. Trusted reading requires a descriptor obtained from a
 * FUTURE authenticated layout, which this class neither creates nor authenticates.
 */
public final class ExperimentalCiphertextPack {
    private ExperimentalCiphertextPack() {}
    public static final int MAX_OBJECTS = 100000, CHUNK = 65536;
    public static final long MAX_OBJECT_BYTES = 262228106L, MAX_CONTENT_BYTES = 8L * 1024 * 1024 * 1024;
    public static final int HEADER = 44, ENTRY = 64, FOOTER = 88;
    private static final int MAGIC = 0x4453504b, END = 0x44535046;
    private static final long MAX_FILE = HEADER + MAX_CONTENT_BYTES + (long) MAX_OBJECTS * ENTRY + FOOTER;
    public interface Active { void check() throws IOException; }
    public interface Source { InputStream open() throws IOException; }
    /** Injection seam for deterministic failed-close proof. Implementations must obey
     * fresh-only create/read-only open semantics. No shared channel ownership. */
    public interface Channels {
        SeekableByteChannel createNew(Path target) throws IOException;
        SeekableByteChannel openRead(Path target) throws IOException;
        void force(SeekableByteChannel target) throws IOException;
    }
    public static final Channels FILES = new Channels() {
        public SeekableByteChannel createNew(Path path) throws IOException {
            return FileChannel.open(path, StandardOpenOption.CREATE_NEW, StandardOpenOption.READ,
                    StandardOpenOption.WRITE, LinkOption.NOFOLLOW_LINKS);
        }
        public SeekableByteChannel openRead(Path path) throws IOException {
            return FileChannel.open(path, StandardOpenOption.READ, LinkOption.NOFOLLOW_LINKS);
        }
        public void force(SeekableByteChannel channel) throws IOException { ((FileChannel) channel).force(true); }
    };
    public static final class Descriptor {
        public final String storeId, generationId;
        public final long length;
        private final byte[] digest;
        public Descriptor(String storeId, String generationId, long length, byte[] digest) throws IOException {
            id(storeId); id(generationId);
            if (length < HEADER + FOOTER || length > MAX_FILE || digest == null || digest.length != 32)
                throw new IOException("Invalid pack descriptor");
            this.storeId=storeId; this.generationId=generationId; this.length=length; this.digest=digest.clone();
        }
        public byte[] sha256() { return digest.clone(); }
    }
    public static final class Member {
        public final String objectId;
        public final long offset, length;
        private final byte[] digest;
        private Member(String id, long offset, long length, byte[] digest) {
            this.objectId=id; this.offset=offset; this.length=length; this.digest=digest.clone();
        }
        public byte[] sha256() { return digest.clone(); }
    }
    public static final class Builder implements AutoCloseable {
        private final Active active;
        private final Channels channels;
        private SeekableByteChannel channel;
        private InputStream source;
        private final Map<String,Member> members = new HashMap<>();
        private String store, generation;
        private long content;
        private boolean started, failed, finished, revoked;
        public Builder(Active active) { this(active, FILES); }
        public Builder(Active active, Channels channels) { this.active=java.util.Objects.requireNonNull(active); this.channels=java.util.Objects.requireNonNull(channels); }
        private void check() throws IOException {
            if (!started || failed || finished || revoked) throw new IOException("Pack builder unavailable");
            active.check();
        }
        public synchronized void start(Path freshTarget, String storeId, String generationId) throws IOException {
            if (started || failed || revoked) throw new IOException("Pack builder is one-shot");
            try {
                active.check(); byte[] s=id(storeId), g=id(generationId);
                // File ownership is assigned immediately on successful create, before other IO.
                channel=channels.createNew(freshTarget); started=true; store=storeId; generation=generationId;
                ByteBuffer header=ByteBuffer.allocate(HEADER).putInt(MAGIC).putInt(1).put(s).put(g).putInt(0);
                write(channel, header.array(), active);
            } catch (IOException | RuntimeException error) { failed=true; throw error; }
        }
        public synchronized void add(String objectId, long length, byte[] expectedSha256, Source opener) throws IOException {
            try {
                check(); id(objectId);
                if (length<0 || length>MAX_OBJECT_BYTES || length>MAX_CONTENT_BYTES-content ||
                        members.size()>=MAX_OBJECTS || members.containsKey(objectId) ||
                        expectedSha256==null || expectedSha256.length!=32) throw new IOException("Pack source budget/identity");
                byte[] expected=expectedSha256.clone(); long offset=channel.position(), remaining=length;
                source=opener.open(); if(source==null)throw new IOException("Missing source stream");
                byte[] buffer=new byte[(int)Math.min(CHUNK,Math.max(1,length))]; MessageDigest digest=sha();
                while(remaining>0) {
                    active.check(); int n=source.read(buffer,0,(int)Math.min(CHUNK,remaining));
                    if(n<=0)throw new IOException("Short/nonprogressing source");
                    digest.update(buffer,0,n); write(channel,buffer,0,n,active);remaining-=n;
                }
                active.check(); if(source.read()!=-1)throw new IOException("Long source");
                if(!MessageDigest.isEqual(expected,digest.digest()))throw new IOException("Source digest mismatch");
                source.close(); source=null; active.check();
                members.put(objectId,new Member(objectId,offset,length,expected)); content+=length;
            } catch (IOException | RuntimeException error) { failed=true; throw error; }
        }
        /** Returns an UNTRUSTED candidate descriptor after complete source/readback
         * verification. Caller must close this owner; no layout or adoption occurs. */
        public synchronized Descriptor finishCandidate() throws IOException {
            try {
                check(); long tocStart=channel.position();
                byte[] contentHash=hash(channel,0,tocStart,active);
                channel.position(tocStart);
                List<Member> sorted=new ArrayList<>(members.values());
                Collections.sort(sorted,Comparator.comparing(m -> m.objectId));
                MessageDigest tocHash=sha();
                for(Member member:sorted) {
                    active.check(); byte[] row=ByteBuffer.allocate(ENTRY).put(id(member.objectId)).putLong(member.offset)
                            .putLong(member.length).put(member.digest).array();
                    tocHash.update(row);write(channel,row,active);
                }
                byte[] footer=ByteBuffer.allocate(FOOTER).putInt(END).putInt(sorted.size())
                        .putLong((long)sorted.size()*ENTRY).put(contentHash).put(tocHash.digest()).putInt(FOOTER).putInt(0).array();
                write(channel,footer,active);channels.force(channel);active.check();
                Parsed parsed=validate(channel,store,generation,active);
                if(parsed.members.size()!=members.size())throw new IOException("Readback inventory mismatch");
                for(Member member:parsed.members) {
                    Member original=members.get(member.objectId);
                    if(original==null || member.length!=original.length || member.offset!=original.offset ||
                            !MessageDigest.isEqual(member.digest,original.digest))throw new IOException("Readback member mismatch");
                }
                finished=true; return parsed.descriptor;
            } catch (IOException | RuntimeException error) { failed=true; throw error; }
        }
        @Override public synchronized void close() throws IOException {
            revoked=true;
            // Each exact failed-close resource remains registered for a retry.
            IOException failure=null;
            if(source!=null)try {source.close();source=null;}catch(IOException | RuntimeException error){failure=closeFailure(error);}
            if(channel!=null)try {channel.close();channel=null;}catch(IOException | RuntimeException error){if(failure==null)failure=closeFailure(error);else failure.addSuppressed(error);}
            if(failure!=null)throw failure;
        }
    }
    public static final class Reader implements AutoCloseable {
        private final Active active;
        private final Channels channels;
        private SeekableByteChannel channel;
        private Parsed parsed;
        private int streams;
        private boolean attempted, revoked, failed;
        public Reader(Active active) { this(active,FILES); }
        public Reader(Active active,Channels channels) { this.active=java.util.Objects.requireNonNull(active);this.channels=java.util.Objects.requireNonNull(channels); }
        private void check() throws IOException {
            if(revoked || failed || parsed==null)throw new IOException("Pack reader unavailable");
            try {active.check();}catch(IOException | RuntimeException error){failed=true;throw error;}
        }
        /** Integrity-only candidate inspection; never wallet authorization. */
        public synchronized Descriptor startCandidate(Path path,String store,String generation) throws IOException {
            return start(path,store,generation,null);
        }
        /** expected MUST originate in an independently authenticated exact layout.
         * This method checks descriptor binding; it cannot authenticate its origin. */
        public synchronized void startTrusted(Path path,Descriptor expected) throws IOException {
            if(expected==null)throw new IOException("Authenticated descriptor required");
            start(path,expected.storeId,expected.generationId,expected);
        }
        private Descriptor start(Path path,String store,String generation,Descriptor expected) throws IOException {
            if(attempted || revoked)throw new IOException("Pack reader is one-shot");attempted=true;
            try {
                active.check();id(store);id(generation);channel=channels.openRead(path);
                Parsed candidate=validate(channel,store,generation,active);
                if(expected!=null && (candidate.descriptor.length!=expected.length ||
                        !MessageDigest.isEqual(candidate.descriptor.digest,expected.digest)))throw new IOException("Pack descriptor mismatch");
                active.check();parsed=candidate;return candidate.descriptor;
            }catch(IOException | RuntimeException error){failed=true;throw error;}
        }
        public synchronized List<Member> members() throws IOException {check();return parsed.members;}
        /** No member path construction; IDs select only already-validated regions. */
        public synchronized InputStream open(String objectId) throws IOException {
            check();id(objectId);Member member=parsed.byId.get(objectId);
            if(member==null)throw new IOException("Unknown pack member");streams++;
            return new InputStream() {
                private long position;
                private boolean closed;
                @Override public int read() throws IOException {byte[] one=new byte[1];int n=read(one,0,1);return n<0?-1:one[0]&255;}
                @Override public int read(byte[] bytes,int off,int len) throws IOException {
                    synchronized(Reader.this) {
                        if(closed)throw new IOException("Member stream closed");
                        if(bytes==null)throw new NullPointerException();
                        if(off<0 || len<0 || off>bytes.length-len)throw new IndexOutOfBoundsException();
                        try {
                            check();if(len==0)return 0;if(position==member.length)return -1;
                            int count=(int)Math.min(Math.min((long)len,CHUNK),member.length-position);
                            channel.position(member.offset+position);ByteBuffer target=ByteBuffer.wrap(bytes,off,count);
                            int n=channel.read(target);if(n<=0)throw new IOException("Short/nonprogressing pack member");
                            active.check();position+=n;return n;
                        }catch(IOException | RuntimeException error){failed=true;throw error;}
                    }
                }
                @Override public void close() {synchronized(Reader.this){if(!closed){closed=true;streams--;}}}
            };
        }
        @Override public synchronized void close() throws IOException {
            revoked=true;
            if(streams!=0)throw new IOException("Active pack member streams");
            if(channel!=null){channel.close();channel=null;}
            parsed=null;
        }
    }
    private static final class Parsed {
        final Descriptor descriptor;
        final List<Member> members;
        final Map<String,Member> byId=new HashMap<>();
        Parsed(Descriptor descriptor,List<Member> members) {
            this.descriptor=descriptor;this.members=Collections.unmodifiableList(members);
            for(Member member:members)byId.put(member.objectId,member);
        }
    }
    private static Parsed validate(SeekableByteChannel channel,String store,String generation,Active active) throws IOException {
        active.check();long size=channel.size();
        if(size<HEADER+FOOTER || size>MAX_FILE)throw new IOException("Pack size budget");
        ByteBuffer header=read(channel,0,HEADER,active);
        if(header.getInt()!=MAGIC || header.getInt()!=1)throw new IOException("Pack header/version");
        byte[] s=new byte[16],g=new byte[16];header.get(s).get(g);
        if(!Arrays.equals(s,id(store)) || !Arrays.equals(g,id(generation)) || header.getInt()!=0)throw new IOException("Pack generation/header");
        ByteBuffer footer=read(channel,size-FOOTER,FOOTER,active);
        if(footer.getInt()!=END)throw new IOException("Pack footer");
        int count=footer.getInt();long tocLength=footer.getLong();byte[] contentHash=new byte[32],tocHash=new byte[32];
        footer.get(contentHash).get(tocHash);
        if(count<0 || count>MAX_OBJECTS || tocLength!=(long)count*ENTRY || footer.getInt()!=FOOTER || footer.getInt()!=0 ||
                tocLength>size-HEADER-FOOTER)throw new IOException("Pack TOC/footer bounds");
        long tocStart=size-FOOTER-tocLength,contentLength=tocStart-HEADER;
        if(contentLength>MAX_CONTENT_BYTES)throw new IOException("Pack content budget");
        if(!MessageDigest.isEqual(contentHash,hash(channel,0,tocStart,active)) ||
                !MessageDigest.isEqual(tocHash,hash(channel,tocStart,tocLength,active)))throw new IOException("Pack section digest");
        List<Member> members=new ArrayList<>(count);String previous="";
        for(int i=0;i<count;i++) {
            ByteBuffer row=read(channel,tocStart+(long)i*ENTRY,ENTRY,active);byte[] rawId=new byte[16],digest=new byte[32];row.get(rawId);
            String objectId=hex(rawId);id(objectId);long offset=row.getLong(),length=row.getLong();row.get(digest);
            if(objectId.compareTo(previous)<=0 || offset<HEADER || offset>tocStart || length<0 || length>MAX_OBJECT_BYTES ||
                    length>tocStart-offset)throw new IOException("Pack member bounds/order");
            previous=objectId;members.add(new Member(objectId,offset,length,digest));
        }
        List<Member> regions=new ArrayList<>(members);
        // At equal offsets empty members precede nonempty members, consuming no bytes.
        Collections.sort(regions,Comparator.comparingLong((Member m)->m.offset).thenComparingLong(m->m.length));
        long cursor=HEADER;
        for(Member member:regions) {
            if(member.offset!=cursor)throw new IOException("Pack overlap/gap");
            if(!MessageDigest.isEqual(member.digest,hash(channel,member.offset,member.length,active)))throw new IOException("Pack member digest");
            cursor+=member.length;
        }
        if(cursor!=tocStart || channel.size()!=size)throw new IOException("Pack exact coverage/EOF");
        byte[] full=hash(channel,0,size,active);active.check();
        if(channel.size()!=size)throw new IOException("Pack changed during verification");
        return new Parsed(new Descriptor(store,generation,size,full),members);
    }
    private static byte[] id(String value) throws IOException {
        if(value==null || !value.matches("[0-9a-f]{32}") || value.matches("0{32}"))throw new IOException("Invalid pack identity");
        byte[] bytes=new byte[16];for(int i=0;i<16;i++)bytes[i]=(byte)Integer.parseInt(value.substring(i*2,i*2+2),16);return bytes;
    }
    private static String hex(byte[] bytes) {
        char[] chars=new char[bytes.length*2];String digits="0123456789abcdef";
        for(int i=0;i<bytes.length;i++){chars[i*2]=digits.charAt((bytes[i]&255)>>>4);chars[i*2+1]=digits.charAt(bytes[i]&15);}return new String(chars);
    }
    private static IOException closeFailure(Exception error) {return error instanceof IOException?(IOException)error:new IOException("Owned close failed",error);}
    private static MessageDigest sha() {try{return MessageDigest.getInstance("SHA-256");}catch(NoSuchAlgorithmException error){throw new AssertionError(error);}}
    private static ByteBuffer read(SeekableByteChannel channel,long position,int count,Active active) throws IOException {
        channel.position(position);ByteBuffer result=ByteBuffer.allocate(count);
        while(result.hasRemaining()){active.check();if(channel.read(result)<=0)throw new IOException("Short/nonprogressing pack");}
        result.flip();return result;
    }
    private static byte[] hash(SeekableByteChannel channel,long start,long length,Active active) throws IOException {
        MessageDigest digest=sha();byte[] buffer=new byte[(int)Math.min(CHUNK,length)];channel.position(start);
        while(length>0){active.check();int n=channel.read(ByteBuffer.wrap(buffer,0,(int)Math.min(CHUNK,length)));
            if(n<=0)throw new IOException("Short/nonprogressing digest");digest.update(buffer,0,n);length-=n;}
        return digest.digest();
    }
    private static void write(SeekableByteChannel channel,byte[] bytes,Active active) throws IOException {write(channel,bytes,0,bytes.length,active);}
    private static void write(SeekableByteChannel channel,byte[] bytes,int off,int count,Active active) throws IOException {
        ByteBuffer buffer=ByteBuffer.wrap(bytes,off,count);
        while(buffer.hasRemaining()){active.check();if(channel.write(buffer)<=0)throw new IOException("Nonprogressing pack write");}
    }
}
