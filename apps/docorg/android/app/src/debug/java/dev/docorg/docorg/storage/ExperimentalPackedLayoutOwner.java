package dev.docorg.docorg.storage;

import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.channels.SeekableByteChannel;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.attribute.BasicFileAttributes;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;

/** Debug-only layout publication foundation. NO retirement/deletion, native MAC,
 * crypto format, enrollment, Android/root admission or reclaimed-space claim.
 *
 * CoreLayout inputs MUST come from Core authenticating the exact DSPACK01 opaque
 * layout under the enrolled root. Public constructors copy assertions, they do
 * not authenticate them. Native verifies all actual bytes and namespace equality;
 * only a trusted Core verifier can attest new layout MAC/bundle binding and full
 * wallet/history closure. The eventual root bridge must enforce that provenance.
 *
 * Register this exact owner before start/IO. Exclusive native lease barrier blocks
 * all ordinary IO and refuses existing generation/loose readers, snapshots,
 * writers and preservation targets. Old descriptors AND loose objects remain.
 * Any unlisted pack/pending artifact refuses untouched; reconcile explicitly.
 */
public final class ExperimentalPackedLayoutOwner implements AutoCloseable {
    public static final int MAX_PACKS=16, MAX_OBJECTS=100000, MAX_LAYOUT_BYTES=65536;
    public static final long MAX_BYTES=8L*1024*1024*1024;
    public interface Io extends ExperimentalCiphertextPack.Channels {
        DirectoryStream<Path> directory(Path root) throws IOException;
    }
    public static final Io FILES=new Io() {
        public SeekableByteChannel createNew(Path p)throws IOException{return ExperimentalCiphertextPack.FILES.createNew(p);}
        public SeekableByteChannel openRead(Path p)throws IOException{return ExperimentalCiphertextPack.FILES.openRead(p);}
        public void force(SeekableByteChannel c)throws IOException{ExperimentalCiphertextPack.FILES.force(c);}
        public DirectoryStream<Path> directory(Path root)throws IOException{return Files.newDirectoryStream(root);}
    };
    public static final class CoreLayout {
        public final String storeId;
        private final byte[] layout,head;
        private final List<ExperimentalCiphertextPack.Descriptor> packs;
        public CoreLayout(String storeId,byte[] opaqueLayout,byte[] logicalHead,
                List<ExperimentalCiphertextPack.Descriptor> authenticatedPacks)throws IOException {
            validId(storeId);if(logicalHead==null || logicalHead.length!=129 ||
                (opaqueLayout!=null && (opaqueLayout.length<1 || opaqueLayout.length>MAX_LAYOUT_BYTES)) ||
                authenticatedPacks==null || authenticatedPacks.size()>MAX_PACKS ||
                (opaqueLayout==null && !authenticatedPacks.isEmpty()))throw new IOException("Core layout bounds");
            this.storeId=storeId;layout=opaqueLayout==null?null:opaqueLayout.clone();head=logicalHead.clone();
            List<ExperimentalCiphertextPack.Descriptor> copy=new ArrayList<>();Set<String> ids=new HashSet<>();
            for(ExperimentalCiphertextPack.Descriptor p:authenticatedPacks) {
                if(p==null || !storeId.equals(p.storeId) || !ids.add(p.generationId))throw new IOException("Core pack binding/duplicate");
                copy.add(new ExperimentalCiphertextPack.Descriptor(p.storeId,p.generationId,p.length,p.sha256()));
            }
            copy.sort(Comparator.comparing(p->p.generationId));packs=Collections.unmodifiableList(copy);
        }
        public byte[] opaqueLayout(){return layout==null?null:layout.clone();}
        public byte[] logicalHead(){return head.clone();}
        public List<ExperimentalCiphertextPack.Descriptor> packs(){return packs;}
    }
    public static final class ObjectEntry {
        public final String objectId;public final long length;
        private final byte[] digest;
        private ObjectEntry(String id,long length,byte[] digest){objectId=id;this.length=length;this.digest=digest.clone();}
        public byte[] sha256(){return digest.clone();}
    }
    /** No paths, arbitrary file access, root keys or publication methods. */
    public interface Candidate {
        byte[] logicalHead() throws IOException;
        List<ObjectEntry> objects() throws IOException;
        InputStream open(String objectId) throws IOException;
    }
    public interface CoreCompleteVerifier {
        /** Authenticate/decrypt opaque layout, require EXACT proposed descriptor
         * bundle/head, and fully verify every retained wallet/history dependency
         * through candidate. Close every borrowed stream before returning.
         * A digest or caller-declared closure is not this verification. */
        void verify(Candidate candidate,CoreLayout proposed) throws IOException;
    }
    /** Exact, non-forgeable candidate read capability. Native cannot authenticate
     * Root/MACs: the bridge MUST retain this handle privately and allow completion
     * only from its trusted Core full-crypto verification continuation. Never
     * expose finish as a caller-declared success/boolean RPC. Candidate IO may run
     * on a separate lane while Core awaits ciphertext; no worker is held here. */
    public static final class Verification implements Candidate {
        private final ExperimentalPackedLayoutOwner owner;
        private final CoreLayout proposed;
        private boolean ended;
        private Verification(ExperimentalPackedLayoutOwner owner,CoreLayout proposed){this.owner=owner;this.proposed=proposed;}
        public CoreLayout proposedLayout(){return proposed;}
        public byte[] logicalHead()throws IOException{synchronized(owner){owner.checkCandidate(this);return owner.original.logicalHead();}}
        public List<ObjectEntry> objects()throws IOException{synchronized(owner){owner.checkCandidate(this);return owner.inventory.objects();}}
        public InputStream open(String id)throws IOException{synchronized(owner){owner.checkCandidate(this);validId(id);return owner.trackFresh(this,id);}}
    }
    public static final class PublicationProof {
        private final ExperimentalPackedLayoutOwner owner;private final CoreLayout proposed;
        private boolean used;
        private PublicationProof(ExperimentalPackedLayoutOwner owner,CoreLayout proposed){this.owner=owner;this.proposed=proposed;}
    }
    public static final class Checkpoint {
        public final String generationId,phase;
        public final boolean publicationUncertain;
        public final ExperimentalCiphertextPack.Descriptor candidatePack;
        private final byte[] layout,head;
        private Checkpoint(ExperimentalPackedLayoutOwner owner) {
            generationId=owner.generation;phase=owner.phase;publicationUncertain=owner.uncertain;
            candidatePack=owner.fresh;layout=owner.proposed==null?null:owner.proposed.opaqueLayout();
            head=owner.original==null?null:owner.original.logicalHead();
        }
        public byte[] expectedLayout(){return layout==null?null:layout.clone();}
        public byte[] logicalHead(){return head==null?null:head.clone();}
    }
    public static final class PublicationOutcomeUnknown extends IOException {
        public final Checkpoint checkpoint;
        private PublicationOutcomeUnknown(ExperimentalPackedLayoutOwner owner,Exception cause){super("Packed layout publication requires reconciliation",cause);checkpoint=owner.checkpoint();}
    }
    private interface Scope {void check()throws IOException;}
    private final ExperimentalStorageCoordinator.Lease lease;
    private final ExperimentalStorageCoordinator.ActiveSession active;
    private final Io io;
    private final AtomicBoolean revoked=new AtomicBoolean();
    private final Resources resources;
    private final ExperimentalCiphertextPack.Builder builder;
    private ExperimentalCiphertextPack.Reader freshReader;
    private boolean attempted,barrier,finished,callbackActive,renaming,uncertain,committed;
    private Verification verification;
    private volatile boolean failed;
    private String generation,phase="allocated";
    private CoreLayout original,proposed;
    private Inventory inventory;
    private ExperimentalCiphertextPack.Descriptor fresh;
    private Slot staging;
    private PublicationProof issued;
    public ExperimentalPackedLayoutOwner(ExperimentalStorageCoordinator.Lease lease,
            ExperimentalStorageCoordinator.ActiveSession active){this(lease,active,FILES);}
    public ExperimentalPackedLayoutOwner(ExperimentalStorageCoordinator.Lease lease,
            ExperimentalStorageCoordinator.ActiveSession active,Io io) {
        this.lease=java.util.Objects.requireNonNull(lease);this.active=java.util.Objects.requireNonNull(active);this.io=java.util.Objects.requireNonNull(io);
        resources=new Resources(io,this::check,()->failed=true);builder=new ExperimentalCiphertextPack.Builder(this::check,io);
    }
    private void check()throws IOException {
        if(revoked.get() || failed || finished || !barrier)throw new IOException("Packed layout owner unavailable");
        lease.checkPackedScope(this,active);
    }
    public void revoke(){revoked.set(true);}
    public synchronized Checkpoint checkpoint(){return new Checkpoint(this);}
    /** Native inventory freeze; no pack allocation before descriptor/resource checks. */
    public synchronized void start(CoreLayout current,String freshGeneration)throws IOException {
        if(attempted || finished)throw new IOException("Packed owner is one-shot");attempted=true;
        try {
            validId(freshGeneration);original=java.util.Objects.requireNonNull(current);generation=freshGeneration;
            if(current.packs.size()>=MAX_PACKS || current.packs.stream().anyMatch(p->p.generationId.equals(freshGeneration)))
                throw new IOException("Retained pack descriptor budget/reuse");
            lease.beginPackedBarrier(this,active);barrier=true;check();phase="inventory";
            Path root=lease.packedRoot(this);inventory=new Inventory(resources,root,current);
            requireControls(current);inventory.scan();check();
            if(inventory.entries.containsKey(generation))throw new IOException("Generation reuses canonical object identity");
            phase="frozen";
        }catch(IOException|RuntimeException error){failed=true;throw error;}
    }
    public synchronized ExperimentalCiphertextPack.Descriptor build()throws IOException {
        try {
            check();if(!phase.equals("frozen"))throw new IOException("Pack build state");phase="building";
            Path root=lease.packedRoot(this);builder.start(packPath(root,generation),original.storeId,generation);
            for(Entry e:inventory.sorted())builder.add(e.object.objectId,e.object.length,e.object.digest,()->resources.open(e));
            fresh=builder.finishCandidate();builder.close();lease.syncPackedDirectory(this,active);
            freshReader=new ExperimentalCiphertextPack.Reader(this::check,io); // retained BEFORE open
            freshReader.startTrusted(packPath(root,generation),fresh);
            List<ExperimentalCiphertextPack.Member> actual=freshReader.members();
            if(actual.size()!=inventory.entries.size())throw new IOException("Candidate inventory count differs");
            for(ExperimentalCiphertextPack.Member m:actual) {
                Entry e=inventory.entries.get(m.objectId);
                if(e==null || e.object.length!=m.length || !same(e.object.digest,m.sha256()))throw new IOException("Candidate inventory differs");
            }
            requireControls(original);phase="candidate";return fresh;
        }catch(IOException|RuntimeException error){failed=true;throw error;}
    }
    /** Every authenticated old reference stays selected; retirement is disabled. */
    public synchronized List<ExperimentalCiphertextPack.Descriptor> candidatePacks()throws IOException {
        check();if(fresh==null)throw new IOException("No verified candidate pack");
        List<ExperimentalCiphertextPack.Descriptor> result=new ArrayList<>(original.packs);result.add(fresh);
        result.sort(Comparator.comparing(p->p.generationId));return Collections.unmodifiableList(result);
    }
    /** Freeze the exact checked proposal and return its private read capability.
     * Returns immediately: candidate reads must remain available while the Core
     * verification continuation is suspended on another execution lane. */
    public synchronized Verification beginVerification(CoreLayout next)throws IOException {
        check();if(!phase.equals("candidate") || issued!=null || verification!=null)throw new IOException("Publication verification state");
        if(next==null || next.layout==null || !next.storeId.equals(original.storeId) || !same(next.head,original.head) ||
                !descriptors(next.packs,candidatePacks()))throw new IOException("Proposed layout changed retained representation/head");
        requireControls(original);proposed=next;verification=new Verification(this,next);phase="verifying";
        return verification;
    }
    /** TRUSTED CORE BOUNDARY, not a cryptographic verifier. Only the private Core
     * path that authenticated/decrypted this handle's exact proposed layout and
     * fully checked wallet/history closure may call this after its streams close.
     * Native has no Root key and cannot infer those facts from a caller assertion.
     * A future bridge must enforce provenance before exposing this operation. */
    public synchronized PublicationProof finishVerification(Verification exact)throws IOException {
        checkCandidate(exact);
        try {
            if(!resources.inputs.isEmpty() || !resources.freshStreams.isEmpty())throw new IOException("Core verification left streams open");
            requireControls(original);exact.ended=true;issued=new PublicationProof(this,exact.proposed);phase="verified";return issued;
        }catch(IOException|RuntimeException error){failed=true;exact.ended=true;throw error;}
    }
    /** Revoke first, then join all owned IO. Retry with the same exact handle if
     * close fails; admission stays held until every failed close is joined. */
    public synchronized void abortVerification(Verification exact)throws IOException {
        if(exact==null || exact!=verification || exact.owner!=this)throw new IOException("Foreign verification handle");
        close();
    }
    /** Compatibility wrapper for synchronous host/trusted Core verification.
     * No owner monitor is held across the callback. Production asynchronous Core
     * must use begin/finish so its candidate IO lane never waits on itself. */
    public PublicationProof verifyForPublication(CoreLayout next,CoreCompleteVerifier core)throws IOException {
        java.util.Objects.requireNonNull(core);
        Verification exact;
        synchronized(this){exact=beginVerification(next);callbackActive=true;}
        try {
            core.verify(exact,next);
            synchronized(this){return finishVerification(exact);}
        }catch(IOException|RuntimeException error){synchronized(this){failed=true;exact.ended=true;}throw error;}
        finally{synchronized(this){callbackActive=false;}}
    }
    private synchronized void checkCandidate(Verification exact)throws IOException {
        check();if(exact==null || exact!=verification || exact.owner!=this || exact.ended || !phase.equals("verifying"))
            throw new IOException("Foreign/ended Core candidate borrow");
    }
    private InputStream trackFresh(Verification exact,String id)throws IOException {
        FreshStream stream=new FreshStream(exact);resources.freshStreams.add(stream);
        try{stream.inner=freshReader.open(id);return stream;}catch(IOException|RuntimeException e){failed=true;throw e;}
    }
    private final class FreshStream extends InputStream {
        final Verification exact;InputStream inner;boolean closed;
        FreshStream(Verification exact){this.exact=exact;}
        public int read()throws IOException{synchronized(ExperimentalPackedLayoutOwner.this){
            try{checkCandidate(exact);if(closed)throw new IOException("Candidate stream closed");return inner.read();}catch(IOException|RuntimeException e){failed=true;throw e;}
        }}
        public int read(byte[] b,int off,int len)throws IOException{synchronized(ExperimentalPackedLayoutOwner.this){
            try{checkCandidate(exact);if(closed)throw new IOException("Candidate stream closed");return inner.read(b,off,len);}catch(IOException|RuntimeException e){failed=true;throw e;}
        }}
        public void close()throws IOException{synchronized(ExperimentalPackedLayoutOwner.this){if(closed)return;if(inner!=null)inner.close();closed=true;resources.freshStreams.remove(this);}}
    }
    public synchronized void commit(PublicationProof proof,ExperimentalStorageCoordinator.Checkpoint checkpoint)throws IOException {
        renaming=false;
        try {
            check();if(proof==null || proof!=issued || proof.owner!=this || proof.used || !phase.equals("verified"))throw new IOException("Foreign/consumed layout proof");
            proof.used=true;phase="staging";Path root=lease.packedRoot(this),pending=root.resolve(generation+".pending");
            staging=resources.slot(pending,true);staging.start();write(staging.channel,proof.proposed.layout,this::check);io.force(staging.channel);staging.close();
            checkpoint.reach("layout_staged_synced");
            lease.commitPackedLayout(this,original.layout,original.head,proof.proposed.layout,active,
                new ExperimentalStorageCoordinator.Lease.PackedLayoutControl(){
                    public byte[] read(Path path)throws IOException{return resources.readSmall(path);}
                    public Path stagedPath(){return pending;}
                    public void renaming(){renaming=true;phase="renaming";}
                },checkpoint);
            committed=true;phase="committed";
        }catch(IOException|RuntimeException error){failed=true;if(renaming){uncertain=true;phase="publication_uncertain";throw new PublicationOutcomeUnknown(this,error);}throw error;}
    }
    private void requireControls(CoreLayout expected)throws IOException {
        check();Path root=lease.packedRoot(this);
        if(!same(resources.readSmall(root.resolve("layout.enc")),expected.layout) ||
                !same(resources.readSmall(root.resolve("head.enc")),expected.head))throw new IOException("Stale native layout/head");
    }
    public synchronized boolean isCommitted(){return committed;}
    /** Join owned handles BEFORE releasing admission. Failed closes stay exact;
     * partial packs/staging files and every source byte are deliberately retained. */
    @Override public synchronized void close()throws IOException {
        revoke();if(verification!=null)verification.ended=true;
        if(finished)return;if(callbackActive)throw new IOException("Core verifier still active");
        IOException error=null;
        try{builder.close();}catch(IOException e){error=e;}
        try{resources.close();}catch(IOException e){error=join(error,e);}
        if(freshReader!=null)try{freshReader.close();freshReader=null;}catch(IOException e){error=join(error,e);}
        if(error!=null)throw error;
        if(barrier){lease.endPackedBarrier(this);barrier=false;}finished=true;
    }

    private static final class NamespaceLimit extends IOException {
        NamespaceLimit(){super("Canonical namespace budget");}
    }
    /** Canonical (deduplicated) bytes, including retained unreferenced loose files. */
    private static final class NamespaceBudget {
        int objects;long bytes;
        NamespaceBudget(int objects,long bytes)throws IOException {
            if(objects<0 || objects>MAX_OBJECTS || bytes<0 || bytes>MAX_BYTES)throw new NamespaceLimit();
            this.objects=objects;this.bytes=bytes;
        }
        void checkObject()throws IOException{if(objects>=MAX_OBJECTS)throw new NamespaceLimit();}
        void objectCreated()throws IOException{checkObject();objects++;}
        void reserveBytes(long count)throws IOException {
            if(count<0 || count>MAX_BYTES-bytes)throw new NamespaceLimit();bytes+=count;
        }
    }

    /** Explicit future Core-authenticated packed session. Allocate/retain BEFORE
     * start. Only a private trusted Core admission path may supply authenticated
     * CoreLayout; constructors/native byte checks do not authenticate Root/MACs.
     * Every proposed head must likewise already pass Core full closure checks.
     * Ordinary lease APIs remain disabled. No generation/history is retired. */
    public static final class PackedSession implements AutoCloseable {
        private final ExperimentalStorageCoordinator.Lease lease;
        private final ExperimentalStorageCoordinator.ActiveSession active;
        private final Resources resources;
        private final Set<GenerationReader> borrowed=new HashSet<>();
        private final Set<String> occupied=new HashSet<>();
        private CoreLayout current;
        private Inventory cached;
        private NamespaceBudget budget;
        private boolean attempted,registered,closed;
        private volatile boolean revoked,failed;
        public PackedSession(ExperimentalStorageCoordinator.Lease lease,ExperimentalStorageCoordinator.ActiveSession active){this(lease,active,FILES);}
        public PackedSession(ExperimentalStorageCoordinator.Lease lease,ExperimentalStorageCoordinator.ActiveSession active,Io io){
            this.lease=java.util.Objects.requireNonNull(lease);this.active=java.util.Objects.requireNonNull(active);
            resources=new Resources(java.util.Objects.requireNonNull(io),this::check,()->failed=true);
        }
        private void check()throws IOException {
            if(revoked || failed || closed || !registered)throw new IOException("Packed session unavailable");
            lease.checkPackedScope(this,active);
        }
        private void controls()throws IOException {
            try {
                check();Path root=lease.packedRoot(this);
                if(!same(resources.readSmall(root.resolve("layout.enc")),current.layout) ||
                        !same(resources.readSmall(root.resolve("head.enc")),current.head))throw new IOException("Stale packed session layout/head");
            }catch(IOException|RuntimeException error){failed=true;throw error;}
        }
        public synchronized void start(CoreLayout authenticated)throws IOException {
            if(attempted || closed)throw new IOException("Packed session one-shot");attempted=true;
            try {
                if(authenticated==null || authenticated.layout==null)throw new IOException("Authenticated packed layout required");
                current=authenticated;lease.beginPackedSession(this,active);registered=true;controls();
                Inventory inventory=new Inventory(resources,lease.packedRoot(this),current);inventory.scan();
                cached=inventory;budget=new NamespaceBudget(inventory.entries.size(),inventory.total);
                occupied.addAll(inventory.entries.keySet());controls();
            }catch(IOException|RuntimeException error){failed=true;throw error;}
        }
        public void revoke(){revoked=true;}
        public synchronized byte[] logicalHead()throws IOException{controls();return current.logicalHead();}
        private GenerationReader reader()throws IOException {
            controls();GenerationReader reader=new GenerationReader(lease,this::check,resources.io);
            borrowed.add(reader);reader.startCached(current,cached);return reader;
        }
        private void release(GenerationReader reader)throws IOException{reader.close();borrowed.remove(reader);}
        public synchronized List<ObjectEntry> objects()throws IOException {
            GenerationReader reader=reader();try{return reader.objects();}finally{release(reader);}
        }
        /** Owns an operation-scoped generation pin until exact stream close.
         * A failed close retains the reader for session close/retry. */
        public synchronized InputStream readObject(String id)throws IOException {
            validId(id);GenerationReader reader=reader();InputStream inner;
            try{inner=reader.open(id);}catch(IOException|RuntimeException error){try{release(reader);}catch(IOException cleanup){error.addSuppressed(cleanup);}throw error;}
            return new InputStream(){
                boolean ended;
                public int read()throws IOException{synchronized(PackedSession.this){controls();if(ended)throw new IOException("Packed read closed");return inner.read();}}
                public int read(byte[] b,int off,int len)throws IOException{synchronized(PackedSession.this){controls();if(ended)throw new IOException("Packed read closed");return inner.read(b,off,len);}}
                public void close()throws IOException{synchronized(PackedSession.this){if(ended)return;inner.close();release(reader);ended=true;}}
            };
        }
        /** Fresh canonical immutable loose ciphertext only. The canonical ID may
         * not collide with ANY selected packed member, even if no loose file exists. */
        public synchronized void installObject(String id,InputStream ciphertext,ExperimentalStorageCoordinator.Checkpoint checkpoint)throws IOException {
            check();validId(id);if(occupied.contains(id))throw new IOException("Canonical packed/loose collision");
            budget.checkObject(); // Refuse before creating the 100001st canonical file.
            lease.mutatePackedSession(this,active,()->{
                try {
                    controls();Path root=lease.packedRoot(this);Slot output=resources.slot(root.resolve(id+".enc"),true);output.start();
                    budget.objectCreated();occupied.add(id);
                    long total=0;byte[] bytes=new byte[65536];MessageDigest digest=sha();NamespaceLimit refusal=null;
                    try {
                        for(int n;(n=ciphertext.read(bytes))!=-1;){
                            check();if(n<=0 || total>ExperimentalCiphertextPack.MAX_OBJECT_BYTES-n)throw new IOException("Packed loose write bounds/progress");
                            // Reserve BEFORE any write: a partial IO failure can never
                            // undercount. Such failures poison the session until reopen.
                            budget.reserveBytes(n);total+=n;ByteBuffer buffer=ByteBuffer.wrap(bytes,0,n);
                            while(buffer.hasRemaining()){check();if(output.channel.write(buffer)<=0)throw new IOException("Packed loose short write");}
                            digest.update(bytes,0,n);checkpoint.reach("object_chunk");
                        }
                    }catch(NamespaceLimit limit){refusal=limit;}
                    resources.io.force(output.channel);checkpoint.reach("object_synced");output.close();
                    lease.syncPackedDirectory(this,active);checkpoint.reach("object_directory_synced");controls();
                    BasicFileAttributes a=regular(output.path);
                    if(a.size()!=total)throw new IOException("Installed loose length changed");
                    cached.add(new Entry(id,total,digest.digest(),output.path,a.fileKey(),0,total));
                    // An over-budget source retains only its in-budget immutable
                    // prefix (possibly empty). No head moves; existing reads remain
                    // usable. Retained prefix consumes its exact canonical budget.
                    if(refusal!=null)throw refusal;
                }catch(IOException|RuntimeException error){if(!(error instanceof NamespaceLimit))failed=true;throw error;}
            });
        }
        /** Trusted Core completion ingress: Core must authenticate next head and
         * all dependencies first, closing every operation reader before calling.
         * Failed/uncertain rename poisons this capability; reopen/reconcile rather
         * than replay. Exact expected head advances only after fresh readback. */
        public synchronized void commitHead(byte[] expected,byte[] next,ExperimentalStorageCoordinator.Checkpoint checkpoint)throws IOException {
            check();if(expected==null || !same(expected,current.head) || next==null || next.length!=129 || same(next,expected))throw new IOException("Packed head epoch/bounds");
            byte[] frozen=next.clone();
            lease.mutatePackedSession(this,active,()->{
                try {
                    controls();Path root=lease.packedRoot(this);
                    String temporary=java.util.UUID.randomUUID().toString().replace("-", "");
                    Slot pending=resources.slot(root.resolve(temporary+".pending"),true);pending.start();
                    write(pending.channel,frozen,this::check);resources.io.force(pending.channel);pending.close();checkpoint.reach("head_synced");
                    controls();Files.move(pending.path,root.resolve("head.enc"),java.nio.file.StandardCopyOption.ATOMIC_MOVE,java.nio.file.StandardCopyOption.REPLACE_EXISTING);
                    checkpoint.reach("head_renamed");lease.syncPackedDirectory(this,active);checkpoint.reach("head_directory_synced");
                    check();if(!same(resources.readSmall(root.resolve("layout.enc")),current.layout) || !same(resources.readSmall(root.resolve("head.enc")),frozen))
                        throw new IOException("Packed head CAS fresh readback differs; reopen/reconcile");
                    current=new CoreLayout(current.storeId,current.layout,frozen,current.packs);
                }catch(IOException|RuntimeException error){failed=true;throw error;}
            });
        }
        @Override public synchronized void close()throws IOException {
            revoke();if(closed)return;IOException error=null;
            for(GenerationReader reader:new ArrayList<>(borrowed))try{release(reader);}catch(IOException e){error=join(error,e);}
            try{resources.close();}catch(IOException e){error=join(error,e);}
            if(error!=null)throw error;
            if(registered){lease.endPackedSession(this);registered=false;}closed=true;
        }
    }

    /** Allocate/register BEFORE start. Pins the exact layout/head generation for
     * its lifetime; native barrier and lease close refuse the pin. No new IO after
     * close/revoke, and a failed member/channel close cannot release the pin. */
    public static final class GenerationReader implements AutoCloseable {
        private final ExperimentalStorageCoordinator.Lease lease;
        private final ExperimentalStorageCoordinator.ActiveSession active;
        private final Resources resources;private final Io io;
        private boolean attempted,pinned,closed;
        private volatile boolean revoked,failed;
        private Inventory inventory;
        public GenerationReader(ExperimentalStorageCoordinator.Lease lease,ExperimentalStorageCoordinator.ActiveSession active){this(lease,active,FILES);}
        public GenerationReader(ExperimentalStorageCoordinator.Lease lease,ExperimentalStorageCoordinator.ActiveSession active,Io io) {
            this.lease=lease;this.active=active;this.io=io;resources=new Resources(io,this::check,()->failed=true);
        }
        private void check()throws IOException {if(revoked||failed||!pinned)throw new IOException("Generation reader revoked");lease.checkPackedScope(this,active);}
        public synchronized void start(CoreLayout expected)throws IOException {
            if(attempted||closed)throw new IOException("Generation reader one-shot");attempted=true;
            try {
                lease.pinPackedGeneration(this,active);pinned=true;Path root=lease.packedRoot(this);
                if(!same(resources.readSmall(root.resolve("layout.enc")),expected.layout) || !same(resources.readSmall(root.resolve("head.enc")),expected.head))throw new IOException("Stale reader layout/head");
                inventory=new Inventory(resources,root,expected);inventory.scan();check();
            }catch(IOException|RuntimeException e){failed=true;throw e;}
        }
        /** Session-only path: facts were byte-validated once under this exact
         * exclusive lease; immutable regions still check identity/length/digest on
         * every borrow. No cached control/head bytes substitute for fresh checks. */
        private synchronized void startCached(CoreLayout expected,Inventory authenticatedFacts)throws IOException {
            if(attempted||closed)throw new IOException("Generation reader one-shot");attempted=true;
            try {
                lease.pinPackedGeneration(this,active);pinned=true;Path root=lease.packedRoot(this);
                if(!same(resources.readSmall(root.resolve("layout.enc")),expected.layout) || !same(resources.readSmall(root.resolve("head.enc")),expected.head))throw new IOException("Stale cached reader layout/head");
                inventory=authenticatedFacts;check();
            }catch(IOException|RuntimeException error){failed=true;throw error;}
        }
        public synchronized List<ObjectEntry> objects()throws IOException{check();return inventory.objects();}
        public synchronized InputStream open(String id)throws IOException {
            check();validId(id);Entry e=inventory.entries.get(id);if(e==null)throw new IOException("Unknown canonical object");
            try{return resources.open(e);}catch(IOException|RuntimeException error){failed=true;throw error;}
        }
        @Override public synchronized void close()throws IOException {
            revoked=true;if(closed)return;resources.close();
            if(pinned){lease.releasePackedGeneration(this);pinned=false;}closed=true;
        }
    }
    private static final class Entry {
        final ObjectEntry object;final Path path;final Object fileKey;final long offset,fileLength;
        Entry(String id,long length,byte[] digest,Path path,Object key,long offset,long fileLength){object=new ObjectEntry(id,length,digest);this.path=path;fileKey=key;this.offset=offset;this.fileLength=fileLength;}
    }
    private static final class Inventory {
        final Resources owned;final Path root;final CoreLayout current;final Map<String,Entry> entries=new HashMap<>();long total;
        Inventory(Resources owned,Path root,CoreLayout current){this.owned=owned;this.root=root;this.current=current;}
        void add(Entry e)throws IOException {
            Entry old=entries.get(e.object.objectId);
            if(old!=null){if(old.object.length!=e.object.length || !same(old.object.digest,e.object.digest))throw new IOException("Conflicting duplicate canonical object");return;}
            if(entries.size()>=MAX_OBJECTS || e.object.length>MAX_BYTES-total)throw new IOException("Canonical inventory budget");
            entries.put(e.object.objectId,e);total+=e.object.length;
        }
        void scan()throws IOException {
            Set<String> selected=new HashSet<>();
            for(ExperimentalCiphertextPack.Descriptor d:current.packs) {
                owned.scope.check();Path path=packPath(root,d.generationId);BasicFileAttributes attributes=regular(path);selected.add(path.getFileName().toString());
                ExperimentalCiphertextPack.Reader reader=new ExperimentalCiphertextPack.Reader(owned.scope::check,owned.io);owned.validating.add(reader);
                reader.startTrusted(path,d);
                for(ExperimentalCiphertextPack.Member m:reader.members())add(new Entry(m.objectId,m.length,m.sha256(),path,attributes.fileKey(),m.offset,d.length));
                reader.close();owned.validating.remove(reader);
            }
            owned.directory=owned.io.directory(root);int count=0;
            for(Path path:owned.directory) {
                owned.scope.check();if(++count>MAX_OBJECTS+MAX_PACKS+3)throw new IOException("Directory inventory budget");
                BasicFileAttributes a=regular(path);String name=path.getFileName().toString();
                if(name.equals("coordinator.lock") || name.equals("head.enc") || name.equals("layout.enc"))continue;
                if(selected.contains(name))continue;
                if(!name.matches("[0-9a-f]{32}\\.enc") || name.matches("0{32}\\.enc"))throw new IOException("Unsupported/unlisted packed artifact");
                long length=a.size();if(length<0 || length>ExperimentalCiphertextPack.MAX_OBJECT_BYTES)throw new IOException("Loose object budget");
                Entry pending=new Entry(name.substring(0,32),length,new byte[32],path,a.fileKey(),0,length);
                Region input=owned.openUnchecked(pending);byte[] digest;
                try{digest=hash(input,owned.scope);}finally{input.close();}
                add(new Entry(pending.object.objectId,length,digest,path,a.fileKey(),0,length));
            }
            owned.directory.close();owned.directory=null;owned.scope.check();
        }
        List<Entry> sorted(){List<Entry> list=new ArrayList<>(entries.values());list.sort(Comparator.comparing(e->e.object.objectId));return list;}
        List<ObjectEntry> objects(){List<ObjectEntry> list=new ArrayList<>();for(Entry e:sorted())list.add(e.object);return Collections.unmodifiableList(list);}
    }
    private static final class Resources implements AutoCloseable {
        final Io io;final Scope scope;final Runnable fault;final List<Slot> slots=new ArrayList<>();final List<Region> inputs=new ArrayList<>();
        final List<ExperimentalCiphertextPack.Reader> validating=new ArrayList<>();final Set<InputStream> freshStreams=new HashSet<>();
        DirectoryStream<Path> directory;
        Resources(Io io,Scope scope,Runnable fault){this.io=io;this.scope=scope;this.fault=fault;}
        synchronized void remove(Region input){inputs.remove(input);}
        synchronized void remove(Slot slot){slots.remove(slot);}
        synchronized Slot slot(Path path,boolean create){Slot s=new Slot(this,path,create);slots.add(s);return s;}
        Region open(Entry e)throws IOException {Region r=new Region(this,e,true);synchronized(this){inputs.add(r);}r.start();return r;}
        Region openUnchecked(Entry e)throws IOException {Region r=new Region(this,e,false);synchronized(this){inputs.add(r);}r.start();return r;}
        byte[] readSmall(Path path)throws IOException {
            scope.check();if(!Files.exists(path,LinkOption.NOFOLLOW_LINKS))return null;
            BasicFileAttributes a=regular(path);if(a.size()<1 || a.size()>MAX_LAYOUT_BYTES)throw new IOException("Control byte bounds");
            Slot s=slot(path,false);s.start();Exception failure=null;
            try {
                if(s.channel.size()!=a.size())throw new IOException("Control size changed");ByteBuffer result=ByteBuffer.allocate((int)a.size());
                while(result.hasRemaining()){scope.check();if(s.channel.read(result)<=0)throw new IOException("Short control file");}
                if(s.channel.read(ByteBuffer.allocate(1))!=-1 || !a.fileKey().equals(regular(path).fileKey()))throw new IOException("Control changed");
                scope.check();return result.array();
            }catch(IOException|RuntimeException e){failure=e;throw e;}
            finally{try{s.close();}catch(IOException e){if(failure!=null)failure.addSuppressed(e);else throw e;}}
        }
        @Override public void close()throws IOException {
            IOException error=null;
            for(InputStream s:new ArrayList<>(freshStreams))try{s.close();}catch(IOException e){error=join(error,e);}
            List<Region> regionSnapshot;List<Slot> slotSnapshot;
            synchronized(this){regionSnapshot=new ArrayList<>(inputs);slotSnapshot=new ArrayList<>(slots);}
            for(Region r:regionSnapshot)try{r.close();}catch(IOException e){error=join(error,e);}
            for(ExperimentalCiphertextPack.Reader r:new ArrayList<>(validating))try{r.close();validating.remove(r);}catch(IOException e){error=join(error,e);}
            if(directory!=null)try{directory.close();directory=null;}catch(IOException e){error=join(error,e);}
            for(Slot s:slotSnapshot)try{s.close();}catch(IOException e){error=join(error,e);}
            if(error!=null)throw error;
        }
    }
    private static final class Slot implements AutoCloseable {
        final Resources owner;final Path path;final boolean create;SeekableByteChannel channel;
        Slot(Resources owner,Path path,boolean create){this.owner=owner;this.path=path;this.create=create;}
        void start()throws IOException{owner.scope.check();channel=create?owner.io.createNew(path):owner.io.openRead(path);}
        @Override public synchronized void close()throws IOException{if(channel!=null){try{channel.close();}catch(RuntimeException e){throw new IOException("Owned control close failed",e);}channel=null;}owner.remove(this);}
    }
    private static final class Region extends InputStream {
        final Resources owner;final Entry entry;final boolean verify;final MessageDigest digest=sha();
        SeekableByteChannel channel;long remaining;boolean closed,verified;
        Region(Resources owner,Entry entry,boolean verify){this.owner=owner;this.entry=entry;this.verify=verify;remaining=entry.object.length;}
        void start()throws IOException {
            owner.scope.check();if(!entry.fileKey.equals(regular(entry.path).fileKey()))throw new IOException("Object identity changed");
            channel=owner.io.openRead(entry.path);if(channel.size()!=entry.fileLength)throw new IOException("Object file length changed");channel.position(entry.offset);owner.scope.check();
        }
        private void end()throws IOException{if(!verified){if(verify && !same(digest.digest(),entry.object.digest))throw new IOException("Object digest changed");verified=true;}}
        @Override public int read()throws IOException{byte[] one=new byte[1];int n=read(one,0,1);return n<0?-1:one[0]&255;}
        @Override public synchronized int read(byte[] bytes,int off,int len)throws IOException {
            try {
            if(closed)throw new IOException("Region stream closed");if(bytes==null)throw new NullPointerException();
            if(off<0||len<0||off>bytes.length-len)throw new IndexOutOfBoundsException();owner.scope.check();if(len==0)return 0;
            if(remaining==0){end();return -1;}int n=channel.read(ByteBuffer.wrap(bytes,off,(int)Math.min(Math.min((long)len,65536),remaining)));
            if(n<=0)throw new IOException("Short/nonprogressing object");digest.update(bytes,off,n);remaining-=n;owner.scope.check();if(remaining==0)end();return n;
            }catch(IOException|RuntimeException e){owner.fault.run();throw e;}
        }
        @Override public synchronized void close()throws IOException{if(closed)return;if(channel!=null){try{channel.close();}catch(RuntimeException e){throw new IOException("Owned region close failed",e);}channel=null;}closed=true;owner.remove(this);}
    }
    private static Path packPath(Path root,String generation)throws IOException{validId(generation);return root.resolve(generation+".pack");}
    private static BasicFileAttributes regular(Path path)throws IOException {
        BasicFileAttributes a=Files.readAttributes(path,BasicFileAttributes.class,LinkOption.NOFOLLOW_LINKS);
        if(!a.isRegularFile() || a.fileKey()==null || !path.equals(path.toRealPath()))throw new IOException("Unsupported packed file identity");return a;
    }
    private static void validId(String id)throws IOException{if(id==null || !id.matches("[0-9a-f]{32}") || id.matches("0{32}"))throw new IOException("Invalid packed identity");}
    private static boolean same(byte[] a,byte[] b){return a==null?b==null:b!=null && MessageDigest.isEqual(a,b);}
    private static boolean descriptors(List<ExperimentalCiphertextPack.Descriptor> a,List<ExperimentalCiphertextPack.Descriptor> b) {
        if(a.size()!=b.size())return false;for(int i=0;i<a.size();i++){ExperimentalCiphertextPack.Descriptor x=a.get(i),y=b.get(i);
            if(!x.storeId.equals(y.storeId)||!x.generationId.equals(y.generationId)||x.length!=y.length||!same(x.sha256(),y.sha256()))return false;}return true;
    }
    private static MessageDigest sha(){try{return MessageDigest.getInstance("SHA-256");}catch(NoSuchAlgorithmException e){throw new AssertionError(e);}}
    private static byte[] hash(InputStream input,Scope scope)throws IOException {
        MessageDigest digest=sha();int capacity=input instanceof Region?(int)Math.min(65536,Math.max(1,((Region)input).entry.object.length)):65536;
        byte[] buffer=new byte[capacity];for(int n;(n=input.read(buffer))!=-1;){scope.check();if(n<=0)throw new IOException("Nonprogressing inventory");digest.update(buffer,0,n);}return digest.digest();
    }
    private static void write(SeekableByteChannel channel,byte[] bytes,Scope scope)throws IOException {
        ByteBuffer b=ByteBuffer.wrap(bytes);while(b.hasRemaining()){scope.check();if(channel.write(b)<=0)throw new IOException("Nonprogressing layout write");}
    }
    private static IOException join(IOException first,IOException next){if(first==null)return next;first.addSuppressed(next);return first;}
}
