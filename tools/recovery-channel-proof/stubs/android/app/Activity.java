package android.app;
public class Activity extends android.content.Context {
 public static final int RESULT_OK=-1;
 public android.content.pm.PackageManager getPackageManager(){return new android.content.pm.PackageManager();}
 public android.content.ContentResolver getContentResolver(){return new android.content.ContentResolver();}
}
