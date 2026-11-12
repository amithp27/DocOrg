package android.os;
import android.system.ErrnoException;
/** Host parent-class shim only. Actual callback is compiled against android.jar. */
public abstract class ProxyFileDescriptorCallback {
    public long onGetSize()throws ErrnoException{throw new AssertionError("Unexpected parent call");}
    public int onRead(long offset,int size,byte[] bytes)throws ErrnoException{throw new AssertionError("Unexpected parent call");}
    public int onWrite(long offset,int size,byte[] bytes)throws ErrnoException{throw new AssertionError("Unexpected parent call");}
    public void onFsync()throws ErrnoException{throw new AssertionError("Unexpected parent call");}
    public abstract void onRelease();
}
