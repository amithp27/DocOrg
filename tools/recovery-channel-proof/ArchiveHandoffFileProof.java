import dev.docorg.docorg.storage.ExperimentalEncryptedArchiveFile;
import dev.docorg.docorg.storage.ExperimentalOwnedArchive;
import dev.docorg.docorg.storage.ExperimentalPublishedArchiveInput;
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** Actual native helper classes/real host files and directory leases; generated
 * transport bytes only. Does not prove Android provider/authentication or AEAD.
 */
public final class ArchiveHandoffFileProof {
    private static void require(boolean value){if(!value)throw new AssertionError("Generated archive-file assertion");}
    private static void denied(RecoveryKitFileProof.IO action)throws Exception{RecoveryKitFileProof.denied(action);}
    private static void sync(Path directory)throws IOException {
        try(FileChannel channel=FileChannel.open(directory,StandardOpenOption.READ)){channel.force(true);}
    }
    private static final byte[] DATA=new byte[100003];
    static {for(int i=0;i<DATA.length;i++)DATA[i]=(byte)(i%251);}
    private static void write(ExperimentalEncryptedArchiveFile file)throws IOException {
        file.begin();file.append(Arrays.copyOfRange(DATA,0,65536));file.append(Arrays.copyOfRange(DATA,65536,DATA.length));file.finishWrites();
    }
    private static byte[] read(ExperimentalEncryptedArchiveFile file)throws IOException {
        file.openReadback();ByteArrayOutputStream output=new ByteArrayOutputStream();byte[] part;
        while((part=file.read())!=null)output.write(part,0,part.length);return output.toByteArray();
    }
    private static final String ARCHIVE="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    private static Path published(Path parent,String name)throws Exception {
        Path root=Files.createDirectory(parent.resolve(name));
        ExperimentalOwnedArchive owner=ExperimentalOwnedArchive.acquire(root,ARCHIVE,ArchiveHandoffFileProof::sync,step->{},()->{});
        try {
            owner.begin();owner.append(Arrays.copyOfRange(DATA,0,65536));owner.append(Arrays.copyOfRange(DATA,65536,DATA.length));owner.seal();
            owner.openReadback();while(owner.read()!=null){}owner.publish(()->{});
        } finally {owner.close();}
        return root;
    }
    private static ExperimentalPublishedArchiveInput source(Path root,boolean[] live)throws Exception {
        ExperimentalStorageCoordinator.Lease lease=ExperimentalStorageCoordinator.acquire(root,ArchiveHandoffFileProof::sync);
        return new ExperimentalPublishedArchiveInput(root,ARCHIVE,DATA.length,lease,()->{if(!live[0])throw new IOException("Generated scope revoked");});
    }
    public static void main(String[] args)throws Exception {
        Path root=Path.of(args[0]);int cases=0;
        RecoveryKitFileProof.Opener opener=RecoveryKitFileProof.newFile(root,"archive-new");
        ExperimentalEncryptedArchiveFile file=new ExperimentalEncryptedArchiveFile(opener,()->{});write(file);
        require(Arrays.equals(read(file),DATA)&&file.readbackComplete());final ExperimentalEncryptedArchiveFile sealed=file;denied(()->sealed.append(new byte[]{1}));
        file.close();file.close();require(Arrays.equals(Files.readAllBytes(opener.file),DATA));cases++;

        opener=RecoveryKitFileProof.newFile(root,"archive-old");Files.write(opener.file,new byte[]{7,8,9});
        ExperimentalEncryptedArchiveFile old=new ExperimentalEncryptedArchiveFile(opener,()->{});denied(old::begin);old.close();
        require(Arrays.equals(Files.readAllBytes(opener.file),new byte[]{7,8,9}));cases++;

        opener=RecoveryKitFileProof.newFile(root,"archive-changed");file=new ExperimentalEncryptedArchiveFile(opener,()->{});write(file);
        byte[] changed=DATA.clone();changed[0]=99;Files.write(opener.file,changed);
        require(Arrays.equals(read(file),changed));file.close();cases++;

        opener=RecoveryKitFileProof.newFile(root,"archive-replaced");file=new ExperimentalEncryptedArchiveFile(opener,()->{});write(file);
        Files.move(opener.file,root.resolve("retained-original"));Files.write(opener.file,DATA);
        denied(file::openReadback);file.close();require(Arrays.equals(Files.readAllBytes(root.resolve("retained-original")),DATA));cases++;

        opener=RecoveryKitFileProof.newFile(root,"archive-truncated");file=new ExperimentalEncryptedArchiveFile(opener,()->{});write(file);
        Files.write(opener.file,new byte[]{7});denied(file::openReadback);file.close();cases++;

        opener=RecoveryKitFileProof.newFile(root,"archive-trailing");file=new ExperimentalEncryptedArchiveFile(opener,()->{});write(file);file.openReadback();
        Files.write(opener.file,new byte[]{7},StandardOpenOption.APPEND);final ExperimentalEncryptedArchiveFile trailing=file;
        denied(()->{while(trailing.read()!=null){}});require(!file.readbackComplete());file.close();cases++;

        final RecoveryKitFileProof.Opener opening=RecoveryKitFileProof.newFile(root,"archive-late-open");
        opening.opening=new CountDownLatch(1);opening.allowOpen=new CountDownLatch(1);
        ExperimentalEncryptedArchiveFile late=new ExperimentalEncryptedArchiveFile(opening,()->{});
        CompletableFuture<Boolean> failed=RecoveryKitFileProof.deniedAsync(late::begin);
        require(opening.opening.await(5,TimeUnit.SECONDS));CompletableFuture<Boolean> joined=CompletableFuture.supplyAsync(()->{
            try{late.interrupt();return true;}catch(Exception error){throw new RuntimeException(error);}});
        require(opening.signalled.await(5,TimeUnit.SECONDS));require(!joined.isDone());opening.allowOpen.countDown();
        require(joined.get(5,TimeUnit.SECONDS)&&failed.get(5,TimeUnit.SECONDS));late.close();require(Files.size(opening.file)==0);cases++;

        final RecoveryKitFileProof.Opener writing=RecoveryKitFileProof.newFile(root,"archive-held-write");
        writing.writing=new CountDownLatch(1);writing.allowWrite=new CountDownLatch(1);
        ExperimentalEncryptedArchiveFile held=new ExperimentalEncryptedArchiveFile(writing,()->{});held.begin();
        failed=RecoveryKitFileProof.deniedAsync(()->held.append(new byte[]{7,8,9}));require(writing.writing.await(5,TimeUnit.SECONDS));
        joined=CompletableFuture.supplyAsync(()->{try{held.interrupt();return true;}catch(Exception error){throw new RuntimeException(error);}});
        require(writing.signalled.await(5,TimeUnit.SECONDS));writing.allowWrite.countDown();require(joined.get(5,TimeUnit.SECONDS)&&failed.get(5,TimeUnit.SECONDS));
        held.close();require(Files.size(writing.file)==0);cases++;

        final RecoveryKitFileProof.Opener uncertain=RecoveryKitFileProof.newFile(root,"archive-unknown-close");
        ExperimentalEncryptedArchiveFile unknown=new ExperimentalEncryptedArchiveFile(uncertain,()->{});unknown.begin();unknown.append(new byte[]{7});uncertain.failClose=true;
        denied(unknown::finishWrites);int closes=uncertain.closes;denied(unknown::close);denied(unknown::close);require(uncertain.closes==closes);
        // Test-only release: injected failure is known to occur before raw close.
        uncertain.active.close();cases++;

        Path privateRoot=published(root,"private-valid");ExperimentalPublishedArchiveInput input=source(privateRoot,new boolean[]{true});input.begin();
        final Path leasedRoot=privateRoot;denied(()->ExperimentalStorageCoordinator.acquire(leasedRoot,ArchiveHandoffFileProof::sync));
        ByteArrayOutputStream output=new ByteArrayOutputStream();byte[] part;while((part=input.read())!=null)output.write(part,0,part.length);
        require(Arrays.equals(output.toByteArray(),DATA));input.close();input.close();
        require(Arrays.equals(Files.readAllBytes(privateRoot.resolve(ARCHIVE+".dsafe")),DATA));
        ExperimentalStorageCoordinator.acquire(privateRoot,ArchiveHandoffFileProof::sync).close();cases++;

        privateRoot=published(root,"private-missing");Files.delete(privateRoot.resolve(ARCHIVE+".dsafe"));
        input=source(privateRoot,new boolean[]{true});denied(input::begin);input.close();
        require(!Files.exists(privateRoot.resolve(ARCHIVE+".dsafe")));cases++;

        privateRoot=published(root,"private-revoked");boolean[] live={true};input=source(privateRoot,live);input.begin();require(input.read()!=null);live[0]=false;
        denied(input::read);input.close();require(Files.size(privateRoot.resolve(ARCHIVE+".dsafe"))==DATA.length);cases++;

        privateRoot=published(root,"private-symlink");Path original=privateRoot.resolve("original-retained");Files.move(privateRoot.resolve(ARCHIVE+".dsafe"),original);
        Files.createSymbolicLink(privateRoot.resolve(ARCHIVE+".dsafe"),original);input=source(privateRoot,new boolean[]{true});denied(input::begin);input.close();
        require(Arrays.equals(Files.readAllBytes(original),DATA));cases++;

        privateRoot=published(root,"private-size");Files.write(privateRoot.resolve(ARCHIVE+".dsafe"),new byte[]{9});
        input=source(privateRoot,new boolean[]{true});denied(input::begin);input.close();
        require(Arrays.equals(Files.readAllBytes(privateRoot.resolve(ARCHIVE+".dsafe")),new byte[]{9}));cases++;

        System.out.println("PASS_ARCHIVE_HANDOFF_FILES cases="+cases+" scope=actual-helpers-host-files");
    }
}
