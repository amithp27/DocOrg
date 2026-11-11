package android.app;
import android.content.Context;
import android.content.ContentResolver;
import android.content.pm.PackageManager;
/** Host shim only; never packaged in an Android application. */
public class Activity extends Context {
    public static final int RESULT_OK=-1;
    public final ContentResolver resolver=new ContentResolver();
    public final PackageManager packages=new PackageManager();
    public ContentResolver getContentResolver(){return resolver;}
    public PackageManager getPackageManager(){return packages;}
}
