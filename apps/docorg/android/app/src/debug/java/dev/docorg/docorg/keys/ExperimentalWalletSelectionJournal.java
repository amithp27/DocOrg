package dev.docorg.docorg.keys;

import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.IOException;
import java.io.InputStream;
import java.io.ByteArrayInputStream;
import java.nio.file.NoSuchFileException;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Arrays;
import java.util.HashSet;
import java.util.Set;

/** Private preferred-wallet CAS journal. All fields, including the MAC, remain
 * untrusted routing hints here. Dart must authenticate target/root/head and MAC.
 * Caller supplies its isolated app-private directory. No enrollment is changed,
 * no wallet is deleted, and failed/uncertain publication must be read back.
 */
public final class ExperimentalWalletSelectionJournal implements AutoCloseable {
    public static final int RECORD_BYTES=1716, BODY_BYTES=1684, GUARDS=16;
    private static final byte[] HEADER={'D','S','W','S',1,1,1,0};
    private final ExperimentalStorageCoordinator.Lease lease;
    private boolean closed;
    public static final class UnsupportedFormat extends IOException {
        private static final long serialVersionUID=1L;
        public UnsupportedFormat(){super("Unsupported wallet selection; preserve existing wallets");}
    }
    private ExperimentalWalletSelectionJournal(ExperimentalStorageCoordinator.Lease lease){this.lease=lease;}
    public static ExperimentalWalletSelectionJournal open(Path privateDirectory,
            ExperimentalStorageCoordinator.DirectorySync sync) throws IOException {
        return new ExperimentalWalletSelectionJournal(ExperimentalStorageCoordinator.acquire(privateDirectory,sync));
    }
    private void check() throws IOException {if(closed)throw new IOException("Selection journal closed");}
    private static boolean zero(byte[] b,int at,int size){int value=0;for(int i=at;i<at+size;i++)value|=b[i];return value==0;}
    private static void nonzero(byte[] b,int at,int size)throws IOException {if(zero(b,at,size))throw new IOException("Selection zero identity/digest");}
    private static int order(byte[] b,int a,int c,int size){for(int i=0;i<size;i++){int n=(b[a+i]&255)-(b[c+i]&255);if(n!=0)return n;}return 0;}
    private static String id(byte[] b,int at){StringBuilder s=new StringBuilder();for(int i=at;i<at+16;i++)s.append(String.format(java.util.Locale.ROOT,"%02x",b[i]&255));return s.toString();}
    /** Syntax only, never authentication. Reject unknown versions without reset. */
    public static void validate(byte[] bytes)throws IOException {
        if(bytes==null||bytes.length!=RECORD_BYTES)throw new IOException("Selection record bounds");
        if(!Arrays.equals(Arrays.copyOf(bytes,8),HEADER))throw new UnsupportedFormat();
        int kind=bytes[8]&255,count=bytes[9]&255;
        if(kind<1||kind>3||count>GUARDS||bytes[10]!=0||bytes[11]!=0||
                (kind==1&&count!=0)||(kind==2&&count==0))throw new IOException("Selection kind/guard bounds");
        long time=0;for(int i=12;i<20;i++){if(i==12&&(bytes[i]&255)>0)throw new IOException("Selection timestamp bounds");time=(time<<8)|(bytes[i]&255);}
        if(time>9007199254740991L)throw new IOException("Selection timestamp bounds");
        nonzero(bytes,20,16);nonzero(bytes,68,16);nonzero(bytes,84,16);nonzero(bytes,100,16);nonzero(bytes,116,32);
        Set<String> locators=new HashSet<>(),stores=new HashSet<>();locators.add(id(bytes,68));stores.add(id(bytes,100));
        for(int i=0;i<count;i++){
            int at=148+96*i;nonzero(bytes,at,16);nonzero(bytes,at+16,16);nonzero(bytes,at+32,32);nonzero(bytes,at+64,32);
            if(!locators.add(id(bytes,at))||!stores.add(id(bytes,at+16))||
                    (i>0&&order(bytes,at-96,at,16)>=0))throw new IOException("Selection guard identity/order");
        }
        if(!zero(bytes,148+96*count,96*(GUARDS-count)))throw new IOException("Selection unused guard slots");
    }
    private static byte[] bounded(InputStream input)throws IOException {
        byte[] bytes=new byte[RECORD_BYTES];int at=0;
        while(at<bytes.length){int n=input.read(bytes,at,bytes.length-at);if(n<=0)throw new IOException("Selection operation truncated/nonprogressing");at+=n;}
        if(input.read()!=-1)throw new IOException("Selection operation trailing bytes");return bytes;
    }
    public byte[] load()throws IOException {check();byte[] bytes=lease.readHead();if(bytes!=null)validate(bytes);return bytes;}
    /** Exact prior bytes + predecessor digest, durable atomic publication. The two
     * live callbacks are caller-owned prerequisites, not crypto proofs issued here.
     * Any exception after head rename is uncertain: load and compare exact bytes.
     */
    public void publish(byte[] expected,byte[] next,
            ExperimentalStorageCoordinator.ActiveSession session,
            ExperimentalStorageCoordinator.ActiveSession verifyTarget,
            ExperimentalStorageCoordinator.Checkpoint checkpoint)throws IOException {
        check();if(expected!=null)validate(expected);validate(next);
        byte[] prior=expected==null?null:expected.clone(),proposed=next.clone();
        byte[] digest=new byte[32];
        if(prior!=null){try{digest=MessageDigest.getInstance("SHA-256").digest(prior);}catch(NoSuchAlgorithmException e){throw new IOException("SHA-256 unavailable",e);}}
        if(!MessageDigest.isEqual(digest,Arrays.copyOfRange(proposed,36,68)))throw new IOException("Selection predecessor mismatch");
        if(prior!=null&&Arrays.equals(Arrays.copyOfRange(prior,20,36),Arrays.copyOfRange(proposed,20,36)))throw new IOException("Selection operation reused");
        if(!Arrays.equals(lease.readHead(),prior))throw new IOException("Stale selection");
        session.check();verifyTarget.check();
        // Keep every proposed operation immutable, including the previous
        // selection after its head is replaced. Collision is refusal, not overwrite.
        String operation=id(proposed,20);
        boolean exists=true;
        try(InputStream in=lease.readObject(operation)) {
            if(!Arrays.equals(bounded(in),proposed))throw new IOException("Selection operation collision");
        }catch(NoSuchFileException absent){exists=false;}
        if(!exists)lease.installObject(operation,new ByteArrayInputStream(proposed),session,checkpoint);
        try(InputStream in=lease.readObject(operation)) {
            if(!Arrays.equals(bounded(in),proposed))throw new IOException("Selection operation readback");
        }
        lease.commitHead(prior,proposed,session,verifyTarget,checkpoint);
    }
    @Override public void close()throws IOException {if(!closed){lease.close();closed=true;}}
}
