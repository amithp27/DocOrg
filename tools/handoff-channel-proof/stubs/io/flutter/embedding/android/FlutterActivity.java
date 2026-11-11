package io.flutter.embedding.android;
import android.content.Intent;
import android.content.ContentResolver;
import android.content.pm.PackageManager;
import java.io.File;
public final class FlutterActivity extends android.content.Context {
 private final File root;
 public FlutterActivity(File root){this.root=root;}
 public File getNoBackupFilesDir(){return root;}
 public final ContentResolver resolver=new ContentResolver();public final PackageManager packages=new PackageManager();
 public volatile int request=-1;public volatile Intent launched;public volatile boolean finishCalled;
 public ContentResolver getContentResolver(){return resolver;}
 public PackageManager getPackageManager(){return packages;}
 public void startActivityForResult(Intent intent,int request){this.launched=intent;this.request=request;}
 public void finishActivity(int request){finishCalled=true;}
}
