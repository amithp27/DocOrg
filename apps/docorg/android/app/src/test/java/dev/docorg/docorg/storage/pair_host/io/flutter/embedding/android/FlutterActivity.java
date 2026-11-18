package io.flutter.embedding.android;
import java.io.File;
public class FlutterActivity {
    public static File testRoot;
    public FlutterActivity() {}
    public File getNoBackupFilesDir() { return testRoot; }
}
