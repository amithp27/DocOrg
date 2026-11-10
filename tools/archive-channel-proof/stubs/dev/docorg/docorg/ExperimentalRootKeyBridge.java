package dev.docorg.docorg;
import java.util.Arrays;
import java.util.concurrent.atomic.AtomicLong;
/** Host authentication stub only. Never present in an APK or a security proof. */
public final class ExperimentalRootKeyBridge {
    public volatile boolean available=true,fresh=true;
    public final AtomicLong generation=new AtomicLong(1);
    public static final String ENROLLMENT="11111111111111111111111111111111";
    public static byte[] store(){byte[] result=new byte[16];result[15]=2;return result;}
    public long authorizeStore(String enrollment,byte[] store,boolean create){
        if(!available || create || !ENROLLMENT.equals(enrollment) || !Arrays.equals(store,store()))throw new IllegalStateException("Generated unavailable scope");
        return generation.get();
    }
    public boolean acceptsStore(String enrollment,byte[] store,long expected){
        return available && expected==generation.get() && ENROLLMENT.equals(enrollment) && Arrays.equals(store,store());
    }
    public long freshPresenceMillis(String enrollment,byte[] store,long expected){
        if(!fresh || !acceptsStore(enrollment,store,expected))throw new IllegalStateException("Generated presence unavailable");
        return 30000;
    }
}
