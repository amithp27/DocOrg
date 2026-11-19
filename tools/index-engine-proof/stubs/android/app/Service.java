package android.app;
import android.os.IBinder;
import android.content.Intent;
import java.io.File;
public class Service { public void onCreate(){}public IBinder onBind(Intent i){return null;}public void onDestroy(){}public File getNoBackupFilesDir(){throw new AssertionError("No host file access");} }
