package dev.docorg.docorg.source;

import android.content.res.AssetFileDescriptor;
import android.os.ParcelFileDescriptor;
import android.system.Os;
import android.system.OsConstants;
import java.io.IOException;

/** Exact immutable captured-FD input; no URI/path or caller-selected file.
 * Dup shares the writer's file position. Explicitly rewind before handing the
 * FD to AssetFileDescriptor rather than depending on a stream wrapper's offset
 * behavior. Caller must serialize single-use reading and close returned input.
 */
public final class ExperimentalCapturedInput {
    private ExperimentalCapturedInput() { }
    public static AssetFileDescriptor open(ParcelFileDescriptor captured) throws Exception {
        long size=captured.getStatSize();
        if(size<1 || size>ExperimentalCaptureJpeg.MAX_BYTES ||
            (Os.fcntlInt(captured.getFileDescriptor(),1034,0)&15)!=15)
            throw new IOException("Captured input bounds or sealing");
        ParcelFileDescriptor duplicate=ParcelFileDescriptor.dup(captured.getFileDescriptor());
        boolean transferred=false;
        try {
            if(Os.lseek(duplicate.getFileDescriptor(),0,OsConstants.SEEK_SET)!=0)
                throw new IOException("Captured input seek failed");
            AssetFileDescriptor input=new AssetFileDescriptor(duplicate,0,size);
            transferred=true;return input;
        } finally {if(!transferred)duplicate.close();}
    }
}
