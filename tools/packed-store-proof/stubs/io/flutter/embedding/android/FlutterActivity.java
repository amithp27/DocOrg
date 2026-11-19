package io.flutter.embedding.android;
import android.os.Looper;
import java.io.File;
import java.util.concurrent.Executor;
/** Host directory/scheduling shim only; no Android/authentication claim. */
public class FlutterActivity extends android.app.Activity {
    public static File testRoot;
    public File getNoBackupFilesDir(){return testRoot;}
    public File getCacheDir(){return new File(testRoot,"ciphertext-spools");}
    public String getPackageName(){return "dev.docorg.docorg.workflowtest";}
    public void runOnUiThread(Runnable action){Looper.MAIN.execute(action);}
    public Executor getMainExecutor(){return Looper.MAIN;}
}
