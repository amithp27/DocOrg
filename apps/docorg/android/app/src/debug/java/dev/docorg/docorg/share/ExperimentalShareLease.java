package dev.docorg.docorg.share;

import java.io.IOException;
import java.util.Collections;
import java.util.IdentityHashMap;
import java.util.Set;
import java.util.Objects;
import java.util.function.LongSupplier;
import java.util.concurrent.atomic.AtomicBoolean;

/** Debug candidate admission/ownership policy only. No bytes, keys, URI grants
 * or Android caller authentication. Platform owners must verify/seal the exact
 * reviewed copy before activateVerifiedBuffer, reserve Reader/Read before IO,
 * and retain their resources until acknowledged release or exact worker death.
 */
public final class ExperimentalShareLease implements AutoCloseable {
    public static final long MAX_BYTES=16L*1024*1024;
    public static final long MAX_LEASE_MILLIS=5L*60*1000;
    public static final int MAX_READERS=2,MAX_TOTAL_OPENS=8;
    private enum State { PREPARING,AVAILABLE,REVOKED,CLOSED }
    private final String token;
    private final long bytes,duration;
    private final LongSupplier monotonicMillis;
    private final Set<Reader> readers=Collections.newSetFromMap(new IdentityHashMap<>());
    private State state=State.PREPARING;
    private final AtomicBoolean revoked=new AtomicBoolean();
    private boolean samplingClock;
    private long lastClock=-1,deadline;
    private int totalOpens;

    public ExperimentalShareLease(String token,long bytes,long duration,LongSupplier monotonicMillis) {
        if(token==null||!token.matches("[0-9a-f]{32}")||token.equals("00000000000000000000000000000000")||
                bytes<1||bytes>MAX_BYTES||duration<1||duration>MAX_LEASE_MILLIS)
            throw new IllegalArgumentException("Share lease bounds");
        this.token=token;this.bytes=bytes;this.duration=duration;
        this.monotonicMillis=Objects.requireNonNull(monotonicMillis);
    }
    private IOException unavailable(){return new IOException("Shared copy unavailable");}
    private IOException revokeState(){
        revoked.set(true);if(state!=State.CLOSED)state=State.REVOKED;return unavailable();
    }
    private long now()throws IOException {
        if(samplingClock)throw revokeState();
        State expected=state;
        final long value;
        samplingClock=true;
        try{value=monotonicMillis.getAsLong();}
        catch(RuntimeException error){throw revokeState();}
        catch(Error error){revokeState();throw error;}
        finally{samplingClock=false;}
        // The monitor is reentrant: a clock callback must not resurrect a
        // revoked/closed lease or admit work after changing its state.
        if(revoked.get()||state!=expected||value<0||value<lastClock)throw revokeState();
        lastClock=value;return value;
    }
    /** Trusted preparation acknowledgement, not an AEAD/permission verifier. */
    public synchronized void activateVerifiedBuffer()throws IOException {
        if(revoked.get()||state!=State.PREPARING)throw unavailable();
        long current=now();
        if(current>Long.MAX_VALUE-duration)throw revokeState();
        deadline=current+duration;state=State.AVAILABLE;
    }
    private void live()throws IOException {
        if(revoked.get()||state!=State.AVAILABLE)throw unavailable();
        if(now()>=deadline)throw revokeState();
    }
    private void token(String supplied)throws IOException {
        if(!token.equals(supplied))throw unavailable();
    }
    public synchronized long size(String supplied)throws IOException {
        token(supplied);live();return bytes;
    }
    /** Reserve before allocating a proxy descriptor or callback owner. */
    public synchronized Reader acquire(String supplied)throws IOException {
        token(supplied);live();
        if(readers.size()>=MAX_READERS||totalOpens>=MAX_TOTAL_OPENS)throw unavailable();
        Reader reader=new Reader();readers.add(reader);totalOpens++;return reader;
    }
    private void reader(Reader value)throws IOException {
        if(value==null||value.parent!=this||value.released||!readers.contains(value))throw unavailable();
    }
    public final class Reader {
        private final ExperimentalShareLease parent=ExperimentalShareLease.this;
        private boolean released;
        private Read activeRead;
        private Reader(){}
        public long size()throws IOException {
            synchronized(parent){reader(this);live();reader(this);return bytes;}
        }
        /** One pending callback per reader; count is the exact requested range
         * clipped only at EOF. A platform adapter must loop bounded scratch IO
         * to fill it; an arbitrary short read is not a proxy callback success. */
        public Read beginRead(long offset,int requested)throws IOException {
            synchronized(parent) {
                reader(this);live();reader(this);
                if(offset<0||requested<0||activeRead!=null)throw unavailable();
                int count=offset>=bytes?0:(int)Math.min((long)requested,bytes-offset);
                Read read=new Read(this,offset,count);activeRead=read;return read;
            }
        }
        /** Call only after exact platform reader/IO release acknowledgement.
         * Failed or uncertain platform release must not invoke this method. */
        public void release()throws IOException {
            synchronized(parent) {
                if(released)return;
                reader(this);
                if(activeRead!=null)throw unavailable();
                readers.remove(this);released=true;
            }
        }
    }
    public final class Read implements AutoCloseable {
        private final Reader reader;
        public final long offset;
        public final int count;
        private boolean finished;
        private Read(Reader reader,long offset,int count){this.reader=reader;this.offset=offset;this.count=count;}
        /** Check before each bounded copy and again before publishing bytes. */
        public void check()throws IOException {
            synchronized(ExperimentalShareLease.this) {
                reader(reader);live();
                if(finished||reader.activeRead!=this)throw unavailable();
            }
        }
        /** Join callback IO before closing this bookkeeping permit. */
        @Override public void close() {
            synchronized(ExperimentalShareLease.this) {
                if(finished)return;
                if(reader.activeRead==this)reader.activeRead=null;
                finished=true;
            }
        }
    }
    /** Immediate policy revocation; does not release platform resources. */
    public void revoke(){revoked.set(true);}
    public synchronized boolean hasPendingReaders(){return !readers.isEmpty();}
    /** Retains pending readers. Parent buffer/grant cleanup is separate and
     * must also acknowledge before its process-wide slot can be retired. */
    @Override public void close()throws IOException {
        revoke();
        synchronized(this) {
            if(state==State.CLOSED)return;
            state=State.REVOKED;
            if(!readers.isEmpty())throw unavailable();
            state=State.CLOSED;
        }
    }
}
