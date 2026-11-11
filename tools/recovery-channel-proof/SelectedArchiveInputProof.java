import dev.docorg.docorg.storage.ExperimentalRecoveryKitFile;
import dev.docorg.docorg.storage.ExperimentalSelectedArchiveInput;
import dev.docorg.docorg.storage.ExperimentalEncryptedArchiveFile;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.nio.file.LinkOption;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.Arrays;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** Real generated host files + actual native owner. No Android/provider/auth or
 * archive authentication claim. Fault readers are test-only and never packaged.
 */
public final class SelectedArchiveInputProof {
    private static void require(boolean value){if(!value)throw new AssertionError("Generated archive-input assertion");}
    private static void denied(RecoveryKitFileProof.IO action)throws Exception{RecoveryKitFileProof.denied(action);}
    private static final byte[] DATA=new byte[100003];
    static {for(int i=0;i<DATA.length;i++)DATA[i]=(byte)(i%251);}
    private static final class Opener implements ExperimentalSelectedArchiveInput.Opener {
        final Path file;
        FileChannel channel;
        int opens,closes,reads;
        Long declaredSize;
        String changedIdentity;
        boolean zero,oversized,failClose,failInterrupt,failUncheckedInterrupt,forceTrailing;
        CountDownLatch opening,allowOpen,reading,allowRead;
        final CountDownLatch signalled=new CountDownLatch(1);
        Opener(Path root,String name)throws IOException {
            file=Files.createFile(root.resolve(name));Files.write(file,DATA);
        }
        public ExperimentalRecoveryKitFile.Reader openReader()throws IOException {
            opens++;
            if(opening!=null){opening.countDown();RecoveryKitFileProof.waitFor(allowOpen);}
            channel=FileChannel.open(file,StandardOpenOption.READ,LinkOption.NOFOLLOW_LINKS);
            final String identity=Files.readAttributes(file,BasicFileAttributes.class,LinkOption.NOFOLLOW_LINKS).fileKey().toString();
            return new ExperimentalRecoveryKitFile.Reader(){
                public String identity(){return changedIdentity==null?identity:changedIdentity;}
                public long size()throws IOException{return declaredSize==null?channel.size():declaredSize;}
                public int read(byte[] bytes,int offset,int count)throws IOException {
                    reads++;
                    if(reading!=null){reading.countDown();RecoveryKitFileProof.waitFor(allowRead);}
                    if(zero)return 0;if(oversized)return count+1;
                    int result=channel.read(ByteBuffer.wrap(bytes,offset,count));
                    if(result<0&&forceTrailing){bytes[offset]=7;return 1;}
                    return result;
                }
                public void close()throws IOException {
                    closes++;if(failClose)throw new IOException("Generated uncertain raw close");channel.close();
                }
            };
        }
        public void interrupt()throws IOException {
            signalled.countDown();if(failUncheckedInterrupt)throw new IllegalStateException("Generated unchecked interrupt failure");
            if(failInterrupt)throw new IOException("Generated interrupt failure");
        }
    }
    private static ExperimentalSelectedArchiveInput input(Opener opener,AtomicBoolean live) {
        return new ExperimentalSelectedArchiveInput(opener,()->{if(!live.get())throw new IllegalStateException("Generated revocation");});
    }
    public static void main(String[] args)throws Exception {
        Path root=Path.of(args[0]);int cases=0;
        Opener basic=new Opener(root,"basic");ExperimentalSelectedArchiveInput owner=input(basic,new AtomicBoolean(true));
        require(owner.begin()==DATA.length);denied(owner::begin);
        ByteArrayOutputStream bytes=new ByteArrayOutputStream();byte[] part;
        while((part=owner.read())!=null){require(part.length>0&&part.length<=65536);bytes.write(part);}
        require(Arrays.equals(bytes.toByteArray(),DATA));require(owner.read()==null&&basic.closes==1);owner.close();owner.close();
        require(basic.closes==1&&Arrays.equals(Files.readAllBytes(basic.file),DATA));cases++;

        for(long length:new long[]{-1,0,58,ExperimentalEncryptedArchiveFile.MAX_BYTES+1}) {
            Opener bounded=new Opener(root,"length-"+length);bounded.declaredSize=length;
            ExperimentalSelectedArchiveInput value=input(bounded,new AtomicBoolean(true));denied(value::begin);value.close();
            require(bounded.closes==1&&bounded.reads==0&&Files.size(bounded.file)==DATA.length);
        }cases++;

        Opener large=new Opener(root,"long-bound");large.declaredSize=ExperimentalEncryptedArchiveFile.MAX_BYTES;
        owner=input(large,new AtomicBoolean(true));require(owner.begin()==ExperimentalEncryptedArchiveFile.MAX_BYTES);owner.close();cases++;

        Opener unopened=new Opener(root,"before-begin");owner=input(unopened,new AtomicBoolean(true));denied(owner::read);owner.close();
        require(unopened.opens==0&&unopened.closes==0);cases++;

        Opener scoped=new Opener(root,"scope");AtomicBoolean live=new AtomicBoolean(false);owner=input(scoped,live);denied(owner::begin);
        require(scoped.opens==0);live.set(true);owner.begin();live.set(false);denied(owner::read);owner.close();require(scoped.closes==1);cases++;

        Opener truncated=new Opener(root,"truncated");owner=input(truncated,new AtomicBoolean(true));owner.begin();
        Files.write(truncated.file,new byte[59],StandardOpenOption.TRUNCATE_EXISTING);denied(owner::read);owner.close();require(Files.size(truncated.file)==59);cases++;

        Opener moved=new Opener(root,"identity");owner=input(moved,new AtomicBoolean(true));owner.begin();moved.changedIdentity="different";
        denied(owner::read);owner.close();require(Files.size(moved.file)==DATA.length);cases++;

        for(boolean malformed:new boolean[]{false,true}) {
            Opener bad=new Opener(root,"bad-read-"+malformed);bad.zero=!malformed;bad.oversized=malformed;
            ExperimentalSelectedArchiveInput value=input(bad,new AtomicBoolean(true));value.begin();denied(value::read);value.close();require(bad.closes==1);
        }cases++;

        Opener shortRead=new Opener(root,"declared-too-long");shortRead.declaredSize=(long)DATA.length+1;
        owner=input(shortRead,new AtomicBoolean(true));owner.begin();while(owner.read()!=null&&shortRead.channel.position()<DATA.length){}
        denied(owner::read);owner.close();cases++;

        Opener trailing=new Opener(root,"trailing");trailing.forceTrailing=true;owner=input(trailing,new AtomicBoolean(true));owner.begin();
        while(trailing.channel.position()<DATA.length)require(owner.read()!=null);
        denied(owner::read);owner.close();cases++;

        Opener late=new Opener(root,"late-open");late.opening=new CountDownLatch(1);late.allowOpen=new CountDownLatch(1);
        final ExperimentalSelectedArchiveInput opening=input(late,new AtomicBoolean(true));
        CompletableFuture<Boolean> rejected=RecoveryKitFileProof.deniedAsync(opening::begin);require(late.opening.await(5,TimeUnit.SECONDS));
        CompletableFuture<Boolean> closing=CompletableFuture.supplyAsync(()->{try{opening.close();return true;}catch(Exception error){return false;}});
        require(late.signalled.await(5,TimeUnit.SECONDS));require(!closing.isDone());late.allowOpen.countDown();
        require(closing.get(5,TimeUnit.SECONDS)&&rejected.get(5,TimeUnit.SECONDS));require(late.closes==1&&!late.channel.isOpen());cases++;

        Opener held=new Opener(root,"held-read");held.reading=new CountDownLatch(1);held.allowRead=new CountDownLatch(1);
        final ExperimentalSelectedArchiveInput reading=input(held,new AtomicBoolean(true));reading.begin();
        rejected=RecoveryKitFileProof.deniedAsync(reading::read);require(held.reading.await(5,TimeUnit.SECONDS));
        closing=CompletableFuture.supplyAsync(()->{try{reading.close();return true;}catch(Exception error){return false;}});
        require(held.signalled.await(5,TimeUnit.SECONDS));require(!closing.isDone());held.allowRead.countDown();
        require(closing.get(5,TimeUnit.SECONDS)&&rejected.get(5,TimeUnit.SECONDS));require(held.closes==1);cases++;

        Opener uncertain=new Opener(root,"uncertain-close");uncertain.failClose=true;owner=input(uncertain,new AtomicBoolean(true));owner.begin();
        denied(owner::close);denied(owner::close);uncertain.failClose=false;denied(owner::close);require(uncertain.closes==1);
        // Fixture knows the injected failure preceded raw close. Production does not.
        uncertain.channel.close();cases++;

        Opener signal=new Opener(root,"failed-interrupt");owner=input(signal,new AtomicBoolean(true));owner.begin();signal.failInterrupt=true;
        denied(owner::close);require(signal.closes==1);signal.failInterrupt=false;owner.close();require(signal.closes==1);cases++;

        Opener unchecked=new Opener(root,"unchecked-interrupt");owner=input(unchecked,new AtomicBoolean(true));owner.begin();unchecked.failUncheckedInterrupt=true;
        denied(owner::close);require(unchecked.closes==1&&!unchecked.channel.isOpen());unchecked.failUncheckedInterrupt=false;owner.close();cases++;

        Opener mutable=new Opener(root,"mutable-content");owner=input(mutable,new AtomicBoolean(true));owner.begin();
        byte[] changed=DATA.clone();changed[0]^=1;Files.write(mutable.file,changed);
        require(owner.read()[0]==changed[0]);owner.close();require(Arrays.equals(Files.readAllBytes(mutable.file),changed));cases++;

        require(cases==16);System.out.println("PASS_SELECTED_ARCHIVE_INPUT cases="+cases+" scope=actual-helper-host-files");
    }
}
