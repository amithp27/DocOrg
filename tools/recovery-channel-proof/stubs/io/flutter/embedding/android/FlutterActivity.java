package io.flutter.embedding.android;
import android.content.Intent;
import android.content.ContentResolver;
import android.content.pm.PackageManager;
public final class FlutterActivity extends android.content.Context {
 public final ContentResolver resolver=new ContentResolver();public final PackageManager packages=new PackageManager();
 public volatile int request=-1;public volatile Intent launched;public volatile boolean finishCalled;
 public ContentResolver getContentResolver(){return resolver;}
 public PackageManager getPackageManager(){return packages;}
 public void startActivityForResult(Intent intent,int request){this.launched=intent;this.request=request;}
 public void finishActivity(int request){finishCalled=true;}
}
