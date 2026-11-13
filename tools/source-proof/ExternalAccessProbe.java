package dev.docsafe.externalprobe;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Intent;
import android.content.ServiceConnection;
import android.content.pm.ApplicationInfo;
import android.net.Uri;
import android.os.Bundle;
import android.os.IBinder;
import android.os.ParcelFileDescriptor;
import android.database.Cursor;
import android.view.WindowManager;
import android.widget.TextView;
import java.nio.file.AccessDeniedException;
import java.nio.file.NoSuchFileException;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardOpenOption;
import java.util.UUID;

/** Separate ordinary UID, no permissions. Only generated emulator canaries;
 * never personal documents, credentials, root privileges or granted exports. */
public final class ExternalAccessProbe extends Activity {
    private interface Attempt { void run() throws Exception; }
    private void pathDenied(Attempt attempt) throws Exception {
        try { attempt.run(); }
        catch (AccessDeniedException | NoSuchFileException expected) { return; }
        throw new IllegalStateException("Private path operation was allowed");
    }
    private void uriDenied(Attempt attempt) throws Exception {
        try { attempt.run(); }
        catch (SecurityException expected) { return; }
        throw new IllegalStateException("Ungranted provider operation was not denied by authorization");
    }
    @Override public void onCreate(Bundle state) {
        super.onCreate(state); getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        TextView status=new TextView(this);status.setTextSize(18);setContentView(status);
        int checks=0;
        try {
            String target="dev.docorg.docorg", nonce=getIntent().getStringExtra("runNonce");
            if(nonce==null || !nonce.matches("[0-9a-f]{32}")) throw new IllegalArgumentException("Generated fixture identity required");
            ApplicationInfo app=getPackageManager().getApplicationInfo(target,0);
            if(app.uid==android.os.Process.myUid()) throw new IllegalStateException("Not a separate UID");
            Path root=Paths.get(app.dataDir), canary=root.resolve("no_backup/docsafe-adversarial-"+nonce+"/ciphertext.bin");
            // The runner independently verified both real fixture paths and hashes from the target's own debug UID.
            pathDenied(()->{try(DirectoryStream<Path> ignored=Files.newDirectoryStream(root)) {}}); checks++;
            Path sentinel=root.resolve("docsafe-external-probe-"+UUID.randomUUID());
            pathDenied(()->{Files.createFile(sentinel);try{Files.delete(sentinel);}finally{throw new IllegalStateException("Private root writable");}});checks++;
            pathDenied(()->Files.readAllBytes(canary)); checks++;
            pathDenied(()->{try(java.io.OutputStream output=Files.newOutputStream(canary,StandardOpenOption.WRITE)){output.write(1);}});checks++;
            pathDenied(()->Files.delete(canary)); checks++;
            Path copied=getCacheDir().toPath().resolve("owned-canary-copy");
            try { pathDenied(()->Files.copy(canary,copied));checks++; } finally { Files.deleteIfExists(copied); }
            Uri shared=Uri.parse("content://"+target+".share/original/"+nonce+"/probe.bin");
            uriDenied(()->{try(ParcelFileDescriptor p=getContentResolver().openFileDescriptor(shared,"r")){if(p==null)throw new IllegalStateException("No provider result");}});checks++;
            uriDenied(()->{try(ParcelFileDescriptor p=getContentResolver().openFileDescriptor(shared,"rw")){if(p==null)throw new IllegalStateException("No provider result");}});checks++;
            uriDenied(()->{try(Cursor c=getContentResolver().query(shared,null,null,null,null)){if(c==null)throw new IllegalStateException("No provider result");}});checks++;
            uriDenied(()->getContentResolver().delete(shared,null,null));checks++;
            Uri traversal=Uri.parse("content://"+target+".share/original/"+nonce+"/%2e%2e%2f%2e%2e%2fno_backup%2fciphertext.bin");
            uriDenied(()->{try(ParcelFileDescriptor p=getContentResolver().openFileDescriptor(traversal,"r")){}});checks++;
            ComponentName capture=new ComponentName(target,target+".ExperimentalCaptureActivity");
            if(getPackageManager().getActivityInfo(capture,0).exported)throw new IllegalStateException("Capture exported");
            try{startActivity(new Intent().setComponent(capture));throw new IllegalStateException("Private capture started");}catch(SecurityException expected){checks++;}
            ComponentName decoder=new ComponentName(target,target+".PrivateRendererService");
            if(getPackageManager().getServiceInfo(decoder,0).exported)throw new IllegalStateException("Decoder exported");
            ServiceConnection connection=new ServiceConnection(){public void onServiceConnected(ComponentName name,IBinder binder){}public void onServiceDisconnected(ComponentName name){}};
            boolean bound=false;
            try{bound=bindService(new Intent().setComponent(decoder),connection,BIND_AUTO_CREATE);}catch(SecurityException expected){}
            if(bound){try{unbindService(connection);}finally{throw new IllegalStateException("Private decoder bound");}}checks++;
            Path own=getCacheDir().toPath().resolve("positive-control");
            try {Files.write(own,new byte[]{1,2,3});if(Files.readAllBytes(own).length!=3)throw new IllegalStateException("Own IO control failed");}finally{Files.deleteIfExists(own);}checks++;
            String result="PASS_EXTERNAL_APP checks="+checks+" separate_uid=true fixture_read_write_delete_copy_denied=true ungranted_provider_denied=true private_components_denied=true own_io_control=true";
            android.util.Log.i("DocSafeExternalProbe",result);status.setText(result);
        }catch(Exception error){String result="FAIL_EXTERNAL_APP checks="+checks+" type="+error.getClass().getSimpleName();android.util.Log.i("DocSafeExternalProbe",result);status.setText(result);}
    }
}
