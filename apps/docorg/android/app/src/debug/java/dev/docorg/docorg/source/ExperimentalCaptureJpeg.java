package dev.docorg.docorg.source;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.Arrays;

/** Bounded header transform for CameraX's in-memory, unrotated JPEG callback.
 * Preserves compressed scan bytes, drops pre-scan APP1 headers and inserts only
 * explicit orientation. Not a general JPEG decoder/metadata scrubber and not
 * applied to user-selected originals. Receiver must own/revoke staged bytes.
 */
public final class ExperimentalCaptureJpeg {
    public static final int MAX_BYTES = 16 * 1024 * 1024;
    public interface Sink { void append(byte[] bytes) throws Exception; }
    private ExperimentalCaptureJpeg() { }
    public static long stage(ByteBuffer supplied, int clockwise, Sink sink) throws Exception {
        int orientation;
        switch (clockwise) {
            case 0: orientation=1; break;
            case 90: orientation=6; break;
            case 180: orientation=3; break;
            case 270: orientation=8; break;
            default: throw new IOException("Unsupported capture rotation");
        }
        ByteBuffer bytes=supplied.slice().asReadOnlyBuffer();
        int size=bytes.remaining();
        if(size<6 || size>MAX_BYTES || u(bytes,0)!=255 || u(bytes,1)!=216 ||
            u(bytes,size-2)!=255 || u(bytes,size-1)!=217) throw new IOException("Invalid capture JPEG bounds");
        // Validate ALL pre-scan marker boundaries before emitting anything.
        int scan=-1,offset=2,segments=0;long removed=0;
        while(offset<size-2) {
            if(++segments>1024 || offset>1024*1024 || u(bytes,offset)!=255)
                throw new IOException("Capture JPEG header bounds");
            int start=offset;
            while(offset<size && u(bytes,offset)==255)offset++;
            if(offset>=size-2)throw new IOException("Incomplete capture marker");
            int marker=u(bytes,offset++);
            if(marker==0 || marker==216 || marker==217 || marker==1 || (marker>=208 && marker<=215))
                throw new IOException("Unexpected capture marker");
            if(offset+2>size)throw new IOException("Incomplete capture segment");
            int length=(u(bytes,offset)<<8)|u(bytes,offset+1);
            if(length<2 || length>size-offset)throw new IOException("Capture segment bounds");
            if(marker==218){scan=start;break;}
            offset+=length;
            if(marker==225)removed+=offset-start;
        }
        if(scan<0)throw new IOException("No capture scan");
        byte[] exif=new byte[]{(byte)255,(byte)225,0,34,69,120,105,102,0,0,
            73,73,42,0,8,0,0,0,1,0,18,1,3,0,1,0,0,0,(byte)orientation,0,0,0,0,0,0,0};
        long expected=size-removed+exif.length;
        if(expected>MAX_BYTES)throw new IOException("Capture output size limit");
        byte[] soi={(byte)255,(byte)216};
        try {sink.append(soi);sink.append(exif);}finally{Arrays.fill(soi,(byte)0);Arrays.fill(exif,(byte)0);}
        long written=2+36;offset=2;
        while(offset<scan) {
            int start=offset;
            while(u(bytes,offset)==255)offset++;
            int marker=u(bytes,offset++),length=(u(bytes,offset)<<8)|u(bytes,offset+1);
            offset+=length;
            if(marker!=225){copy(bytes,start,offset,sink);written+=offset-start;}
        }
        copy(bytes,scan,size,sink);written+=size-scan;
        if(written!=expected)throw new IOException("Capture transform length mismatch");
        return written;
    }
    private static int u(ByteBuffer bytes,int offset){return bytes.get(offset)&255;}
    private static void copy(ByteBuffer source,int start,int end,Sink sink)throws Exception {
        ByteBuffer bytes=source.duplicate();bytes.position(start);bytes.limit(end);
        while(bytes.hasRemaining()) {
            byte[] chunk=new byte[Math.min(65536,bytes.remaining())];bytes.get(chunk);
            try{sink.append(chunk);}finally{Arrays.fill(chunk,(byte)0);}
        }
    }
}
