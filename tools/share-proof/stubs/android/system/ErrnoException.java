package android.system;
/** Host ABI shim; no Android syscall/exception runtime claim. */
public final class ErrnoException extends Exception {
    private static final long serialVersionUID=1;
    public final int errno;
    public ErrnoException(String name,int errno){super(name+": "+errno);this.errno=errno;}
}
