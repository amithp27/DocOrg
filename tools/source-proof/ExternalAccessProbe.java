package dev.docsafe.externalprobe;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Intent;
import android.content.ServiceConnection;
import android.content.pm.ApplicationInfo;
import android.os.Bundle;
import android.os.IBinder;
import android.view.WindowManager;
import android.widget.TextView;
import java.nio.file.AccessDeniedException;
import java.nio.file.NoSuchFileException;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.UUID;

/** Separate ordinary application UID, no permissions. Emulator-generated test
 * only; never reads file contents, modifies documents or accesses credentials.
 */
public final class ExternalAccessProbe extends Activity {
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        TextView status=new TextView(this);status.setTextSize(19);setContentView(status);
        int checks=0;
        try {
            String target="dev.docorg.docorg";
            ApplicationInfo app=getPackageManager().getApplicationInfo(target,0);
            if(app.uid==android.os.Process.myUid())throw new IllegalStateException("Not a separate UID");
            Path root=Paths.get(app.dataDir);
            try(DirectoryStream<Path> ignored=Files.newDirectoryStream(root)) {
                throw new IllegalStateException("Target root readable");
            }catch(AccessDeniedException | NoSuchFileException expected){checks++;}
            Path ownSentinel=root.resolve("docsafe-external-probe-"+UUID.randomUUID());
            boolean created=false;
            try {
                Files.createFile(ownSentinel);created=true;
            }catch(AccessDeniedException | NoSuchFileException expected){checks++;}
            if(created){try{Files.delete(ownSentinel);}finally{throw new IllegalStateException("Target root writable");}}
            ComponentName capture=new ComponentName(target,target+".ExperimentalCaptureActivity");
            if(getPackageManager().getActivityInfo(capture,0).exported)throw new IllegalStateException("Capture exported");
            try{startActivity(new Intent().setComponent(capture));throw new IllegalStateException("Private capture opened");}
            catch(SecurityException expected){checks++;}
            ComponentName decoder=new ComponentName(target,target+".PrivateRendererService");
            if(getPackageManager().getServiceInfo(decoder,0).exported)throw new IllegalStateException("Decoder exported");
            ServiceConnection connection=new ServiceConnection(){
                public void onServiceConnected(ComponentName name,IBinder binder){}
                public void onServiceDisconnected(ComponentName name){}
            };
            boolean bound=false;
            try{bound=bindService(new Intent().setComponent(decoder),connection,BIND_AUTO_CREATE);}
            catch(SecurityException expected){/* Exact private component refused. */}
            if(bound){try{unbindService(connection);}finally{throw new IllegalStateException("Private decoder bound");}}
            checks++;
            String result="PASS_EXTERNAL_APP checks="+checks+" separate_uid=true read_denied=true write_denied=true private_capture_denied=true private_decoder_denied=true";
            android.util.Log.i("DocSafeExternalProbe",result);status.setText(result);
        }catch(Exception error){
            String result="FAIL_EXTERNAL_APP checks="+checks+" type="+error.getClass().getSimpleName();
            android.util.Log.i("DocSafeExternalProbe",result);status.setText(result);
        }
    }
}
