import dev.docorg.docorg.storage.ExperimentalRecoveryKitFile;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.Arrays;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** Actual Java owner + real host files/channels. Android provider, fd stat,
 * authentication and Flutter transport are NOT exercised by this proof. */
public final class RecoveryKitFileProof {
    static void require(boolean value){if(!value)throw new AssertionError("Generated kit-owner assertion");}
    static byte[] bytes(int value){byte[] data=new byte[159];Arrays.fill(data,(byte)value);return data;}
    static boolean zero(byte[] bytes){for(byte b:bytes)if(b!=0)return false;return true;}
    static void waitFor(CountDownLatch latch)throws IOException{
        try{if(!latch.await(8,TimeUnit.SECONDS))throw new IOException("Generated latch timeout");}
        catch(InterruptedException e){Thread.currentThread().interrupt();throw new IOException(e);}
    }
    static void denied(IO action)throws Exception{try{action.run();throw new AssertionError("Expected denial");}catch(IOException expected){}}
    interface IO{void run()throws Exception;}
    static final class Opener implements ExperimentalRecoveryKitFile.Opener {
        final Path file;
        FileChannel active;
        int closes;
        boolean failClose;
        CountDownLatch opening,allowOpen,writing,allowWrite;
        final CountDownLatch signalled=new CountDownLatch(1);
        Opener(Path file){this.file=file;}
        String identity()throws IOException{return Files.readAttributes(file,BasicFileAttributes.class,LinkOption.NOFOLLOW_LINKS).fileKey().toString();}
        @Override public ExperimentalRecoveryKitFile.Writer openWriter()throws IOException{
            if(opening!=null){opening.countDown();waitFor(allowOpen);}
            final FileChannel channel=FileChannel.open(file,StandardOpenOption.READ,StandardOpenOption.WRITE,LinkOption.NOFOLLOW_LINKS);
            active=channel;final String id=identity();channel.position(0);
            return new ExperimentalRecoveryKitFile.Writer(){
                public String identity(){return id;}
                public long size()throws IOException{return channel.size();}
                public void write(byte[] bytes)throws IOException{
                    if(writing!=null){writing.countDown();waitFor(allowWrite);}
                    ByteBuffer buffer=ByteBuffer.wrap(bytes);while(buffer.hasRemaining())require(channel.write(buffer)>0);
                }
                public void sync()throws IOException{channel.force(true);}
                public void close()throws IOException{closes++;if(failClose)throw new IOException("Generated uncertain close");channel.close();}
            };
        }
        @Override public ExperimentalRecoveryKitFile.Reader openReader()throws IOException{
            final FileChannel channel=FileChannel.open(file,StandardOpenOption.READ,LinkOption.NOFOLLOW_LINKS);
            final String id=identity();
            return new ExperimentalRecoveryKitFile.Reader(){
                public String identity(){return id;}
                public long size()throws IOException{return channel.size();}
                public int read(byte[] data,int off,int count)throws IOException{return channel.read(ByteBuffer.wrap(data,off,count));}
                public void close()throws IOException{channel.close();}
            };
        }
        public void interrupt(){signalled.countDown();}
    }
    static Opener newFile(Path root,String name)throws IOException{
        Path file=Files.createFile(root.resolve(name));
        Files.setPosixFilePermissions(file,java.nio.file.attribute.PosixFilePermissions.fromString("rw-------"));
        return new Opener(file);
    }
    static CompletableFuture<Boolean> deniedAsync(IO action){return CompletableFuture.supplyAsync(()->{
        try{action.run();return false;}catch(Exception expected){return true;}
    });}
    public static void main(String[] args)throws Exception{
        Path root=Paths.get(args[0]);int cases=0;
        Opener basic=newFile(root,"basic");ExperimentalRecoveryKitFile owner=new ExperimentalRecoveryKitFile(basic,()->{});
        byte[] input=bytes(17);owner.save(input);require(zero(input));
        byte[] read=owner.readback();require(Arrays.equals(read,bytes(17)));Arrays.fill(read,(byte)0);
        owner.close();require(basic.closes==1);cases++;

        Opener old=newFile(root,"old");Files.write(old.file,new byte[]{42,43,44});
        ExperimentalRecoveryKitFile refusing=new ExperimentalRecoveryKitFile(old,()->{});input=bytes(18);
        final byte[] attempt=input;denied(()->refusing.save(attempt));require(zero(input));
        require(Arrays.equals(Files.readAllBytes(old.file),new byte[]{42,43,44}));refusing.close();cases++;

        Opener actual=newFile(root,"actual-read");owner=new ExperimentalRecoveryKitFile(actual,()->{});owner.save(bytes(19));
        Files.write(actual.file,bytes(20),StandardOpenOption.TRUNCATE_EXISTING);
        read=owner.readback();require(Arrays.equals(read,bytes(20)));Arrays.fill(read,(byte)0);owner.close();cases++;

        Opener moved=newFile(root,"moved");owner=new ExperimentalRecoveryKitFile(moved,()->{});owner.save(bytes(21));
        Files.move(moved.file,root.resolve("retained-original"));Files.write(moved.file,bytes(21));
        final ExperimentalRecoveryKitFile changed=owner;denied(()->changed.readback());owner.close();
        require(Files.size(root.resolve("retained-original"))==159);cases++;

        for(int delta:new int[]{-1,1}){
            Opener malformed=newFile(root,"length"+delta);owner=new ExperimentalRecoveryKitFile(malformed,()->{});owner.save(bytes(22));
            Files.write(malformed.file,new byte[159+delta],StandardOpenOption.TRUNCATE_EXISTING);
            final ExperimentalRecoveryKitFile selected=owner;denied(()->selected.readback());owner.close();
        }cases++;

        Opener delayed=newFile(root,"delayed-open");delayed.opening=new CountDownLatch(1);delayed.allowOpen=new CountDownLatch(1);
        final ExperimentalRecoveryKitFile late=new ExperimentalRecoveryKitFile(delayed,()->{});final byte[] lateSecret=bytes(23);
        CompletableFuture<Boolean> save=deniedAsync(()->late.save(lateSecret));waitFor(delayed.opening);
        CompletableFuture<Boolean> closed=CompletableFuture.supplyAsync(()->{try{late.close();return true;}catch(Exception e){return false;}});
        waitFor(delayed.signalled);require(zero(lateSecret));require(!closed.isDone());delayed.allowOpen.countDown();
        require(save.get(8,TimeUnit.SECONDS));require(closed.get(8,TimeUnit.SECONDS));require(!delayed.active.isOpen());
        require(Files.size(delayed.file)==0);cases++;

        Opener held=newFile(root,"held-write");held.writing=new CountDownLatch(1);held.allowWrite=new CountDownLatch(1);
        final ExperimentalRecoveryKitFile writing=new ExperimentalRecoveryKitFile(held,()->{});final byte[] heldSecret=bytes(24);
        save=deniedAsync(()->writing.save(heldSecret));waitFor(held.writing);
        closed=CompletableFuture.supplyAsync(()->{try{writing.close();return true;}catch(Exception e){return false;}});
        waitFor(held.signalled);require(zero(heldSecret));require(!closed.isDone());held.allowWrite.countDown();
        require(save.get(8,TimeUnit.SECONDS));require(closed.get(8,TimeUnit.SECONDS));require(!held.active.isOpen());cases++;

        Opener failed=newFile(root,"failed-close");failed.failClose=true;
        final ExperimentalRecoveryKitFile uncertain=new ExperimentalRecoveryKitFile(failed,()->{});final byte[] failedSecret=bytes(25);
        denied(()->uncertain.save(failedSecret));require(zero(failedSecret));denied(()->uncertain.close());
        failed.failClose=false;denied(()->uncertain.close());require(failed.closes==1);
        // Test fixture knows its injected throw preceded close; production does
        // not have that knowledge and retains reconciliation instead of guessing.
        failed.active.close();cases++;

        Opener revoked=newFile(root,"revoked");AtomicBoolean active=new AtomicBoolean(false);
        final ExperimentalRecoveryKitFile scoped=new ExperimentalRecoveryKitFile(revoked,()->{if(!active.get())throw new IllegalStateException();});
        final byte[] deniedSecret=bytes(26);denied(()->scoped.save(deniedSecret));require(zero(deniedSecret));
        require(revoked.active==null);require(Files.size(revoked.file)==0);scoped.close();cases++;
        require(cases==9);System.out.println("PASS_RECOVERY_KIT_FILE cases="+cases+" android_provider_and_auth=false");
    }
}
