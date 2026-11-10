package android.os;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
public final class Looper {
    public static final ExecutorService MAIN=Executors.newSingleThreadExecutor();
    private static final Looper INSTANCE=new Looper();
    public static Looper getMainLooper(){return INSTANCE;}
}
