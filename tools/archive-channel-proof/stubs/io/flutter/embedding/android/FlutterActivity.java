package io.flutter.embedding.android;
import java.io.File;
public class FlutterActivity {
    private final File root;
    public FlutterActivity(File root){this.root=root;}
    public File getNoBackupFilesDir(){return root;}
}
