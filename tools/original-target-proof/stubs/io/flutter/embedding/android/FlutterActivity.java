package io.flutter.embedding.android;
import android.content.Intent;
/** Host Activity/chooser shim only; no genuine Android interaction. */
public final class FlutterActivity extends android.app.Activity {
    public volatile int request=-1;
    public volatile Intent launched;
    public volatile boolean finishCalled;
    public void startActivityForResult(Intent intent,int request){launched=intent;this.request=request;}
    public void finishActivity(int request){finishCalled=true;}
}
