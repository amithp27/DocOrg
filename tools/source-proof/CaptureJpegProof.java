import dev.docorg.docorg.source.ExperimentalCaptureJpeg;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.Arrays;

/** Header protocol proof only. Actual JPEG decode/EXIF evidence is Android. */
public final class CaptureJpegProof {
    private static byte[] fixture() {
        return new byte[]{(byte)255,(byte)216,
            (byte)255,(byte)225,0,10,69,120,105,102,0,0,1,2,
            (byte)255,(byte)219,0,4,3,4,
            (byte)255,(byte)218,0,2,5,6,7,(byte)255,(byte)217};
    }
    private static void refused(byte[] bytes,int rotation)throws Exception {
        final int[] emitted={0};
        try{ExperimentalCaptureJpeg.stage(ByteBuffer.wrap(bytes),rotation,part->emitted[0]+=part.length);throw new AssertionError("Invalid header accepted");}
        catch(IOException expected){if(emitted[0]!=0)throw new AssertionError("Emitted before preflight");}
    }
    public static void main(String[] args)throws Exception {
        byte[] original=fixture(),before=original.clone();
        int[] degrees={0,90,180,270},orientations={1,6,3,8};
        for(int i=0;i<degrees.length;i++) {
            ByteArrayOutputStream output=new ByteArrayOutputStream();
            long length=ExperimentalCaptureJpeg.stage(ByteBuffer.wrap(original),degrees[i],output::writeBytes);
            byte[] bytes=output.toByteArray();
            if(bytes.length!=length || bytes[30]!=(byte)orientations[i])throw new AssertionError("Orientation/length");
            if(!Arrays.equals(Arrays.copyOfRange(bytes,38,44),Arrays.copyOfRange(original,14,20)))throw new AssertionError("Non-APP1 header changed");
            if(!Arrays.equals(Arrays.copyOfRange(bytes,44,bytes.length),Arrays.copyOfRange(original,20,original.length)))throw new AssertionError("Scan changed");
            Arrays.fill(bytes,(byte)0);
        }
        if(!Arrays.equals(original,before))throw new AssertionError("Mutated input");
        for(int length=0;length<original.length;length++)refused(Arrays.copyOf(original,length),0);
        refused(original,45);
        byte[] malformed=original.clone();malformed[5]=0;refused(malformed,0);
        malformed=original.clone();malformed[4]=(byte)255;malformed[5]=(byte)255;refused(malformed,0);
        refused(new byte[ExperimentalCaptureJpeg.MAX_BYTES+1],0);
        ByteBuffer wrapped=ByteBuffer.allocate(original.length+4);wrapped.position(2);wrapped.put(original);wrapped.flip();wrapped.position(2);
        int start=wrapped.position(),limit=wrapped.limit();
        ExperimentalCaptureJpeg.stage(wrapped,90,part->{});
        if(wrapped.position()!=start || wrapped.limit()!=limit)throw new AssertionError("Caller buffer mutated");
        try{ExperimentalCaptureJpeg.stage(ByteBuffer.wrap(original),0,part->{throw new IOException("Synthetic sink revoked");});throw new AssertionError("Cancellation swallowed");}
        catch(IOException expected){}
        Arrays.fill(original,(byte)0);Arrays.fill(before,(byte)0);
        System.out.println("PASS camera JPEG header/rotation/chunk ownership/preflight/cancellation (not a decoder or hardware proof)");
    }
}
