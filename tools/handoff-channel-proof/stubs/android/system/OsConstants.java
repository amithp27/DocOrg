package android.system;
public final class OsConstants {
 public static final int SEEK_SET=0,O_RDONLY=0,O_CLOEXEC=1,O_NOFOLLOW=2;
 public static boolean S_ISREG(int mode){return mode==32768;}
 public static boolean S_ISDIR(int mode){return mode==16384;}
}
