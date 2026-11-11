import dev.docorg.docorg.storage.ExperimentalPlaintextDocumentFile;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.Arrays;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/** Real generated host files, small bounded heap, no Android provider or auth. */
public final class PlaintextDocumentFileProof {
    interface IO {void run()throws Exception;}
    static void require(boolean value){if(!value)throw new AssertionError("Generated plaintext-owner assertion");}
    static void denied(IO action)throws Exception{try{action.run();throw new AssertionError("Expected denial");}catch(IOException expected){}}
    static void waitFor(CountDownLatch latch)throws IOException {
        try{if(!latch.await(5,TimeUnit.SECONDS))throw new IOException("Generated wait timeout");}
        catch(InterruptedException error){Thread.currentThread().interrupt();throw new IOException(error);}
    }
    static boolean zero(byte[] data){for(byte value:data)if(value!=0)return false;return true;}
    static CompletableFuture<Boolean> deniedAsync(IO action){return CompletableFuture.supplyAsync(()->{
        try{action.run();return false;}catch(Exception expected){return true;}
    });}
    static final byte[] DATA=new byte[100003];
    static{for(int i=0;i<DATA.length;i++)DATA[i]=(byte)(i%251);}
    static final class Opener implements ExperimentalPlaintextDocumentFile.Opener {
        final Path file;
        FileChannel rawWriter,rawReader;
        byte[] borrowedWrite,borrowedRead;
        int writerCloses,readerCloses,opens,readMode;
        boolean failWriterClose,failReaderClose,failWrite,failRead,failSync;
        CountDownLatch opening,allowOpen,reading,allowRead,writing,allowWrite;
        boolean holdReaderOpen;
        final CountDownLatch interrupted=new CountDownLatch(1);
        Opener(Path root,String name)throws IOException{file=Files.createFile(root.resolve(name));}
        String identity()throws IOException{return Files.readAttributes(file,BasicFileAttributes.class,LinkOption.NOFOLLOW_LINKS).fileKey().toString();}
        void opening(boolean reader)throws IOException{opens++;if(opening!=null&&reader==holdReaderOpen){opening.countDown();waitFor(allowOpen);}}
        public ExperimentalPlaintextDocumentFile.Writer openWriter()throws IOException {
            opening(false);rawWriter=FileChannel.open(file,StandardOpenOption.READ,StandardOpenOption.WRITE,LinkOption.NOFOLLOW_LINKS);
            final FileChannel channel=rawWriter;final String id=identity();
            return new ExperimentalPlaintextDocumentFile.Writer(){
                public String identity(){return id;}
                public long size()throws IOException{return channel.size();}
                public void write(byte[] data)throws IOException {
                    borrowedWrite=data;if(writing!=null){writing.countDown();waitFor(allowWrite);}
                    if(failWrite){channel.write(ByteBuffer.wrap(data,0,1));throw new IOException("Generated partial write");}
                    ByteBuffer buffer=ByteBuffer.wrap(data);while(buffer.hasRemaining())require(channel.write(buffer)>0);
                }
                public void sync()throws IOException{if(failSync)throw new IOException("Generated sync failure");channel.force(true);}
                public void close()throws IOException{writerCloses++;if(failWriterClose)throw new IOException("Generated uncertain close");channel.close();}
            };
        }
        public ExperimentalPlaintextDocumentFile.Reader openReader()throws IOException {
            opening(true);rawReader=FileChannel.open(file,StandardOpenOption.READ,LinkOption.NOFOLLOW_LINKS);
            final FileChannel channel=rawReader;final String id=identity();
            return new ExperimentalPlaintextDocumentFile.Reader(){
                public String identity(){return id;}
                public long size()throws IOException{return channel.size();}
                public int read(byte[] data,int offset,int length)throws IOException {
                    borrowedRead=data;if(reading!=null){reading.countDown();waitFor(allowRead);}
                    if(failRead){Arrays.fill(data,(byte)77);throw new IOException("Generated read failure");}
                    if(readMode==1)return 0;if(readMode==2)return length+1;
                    return channel.read(ByteBuffer.wrap(data,offset,length));
                }
                public void close()throws IOException{readerCloses++;if(failReaderClose)throw new IOException("Generated uncertain close");channel.close();}
            };
        }
        public void interrupt(){interrupted.countDown();}
    }
    static ExperimentalPlaintextDocumentFile owner(Opener opener){return new ExperimentalPlaintextDocumentFile(opener,DATA.length,()->{});}
    static void write(ExperimentalPlaintextDocumentFile owner,Opener opener)throws Exception {
        owner.begin();
        for(int offset=0;offset<DATA.length;offset+=65536){
            byte[] input=Arrays.copyOfRange(DATA,offset,Math.min(offset+65536,DATA.length)),snapshot=input.clone();
            owner.append(input);require(Arrays.equals(input,snapshot)&&zero(opener.borrowedWrite));
        }
        owner.finishWrites();
    }
    static byte[] read(ExperimentalPlaintextDocumentFile owner,Opener opener)throws Exception {
        owner.openReadback();byte[] output=new byte[DATA.length];int offset=0;byte[] chunk;
        while((chunk=owner.read())!=null){require(zero(opener.borrowedRead));System.arraycopy(chunk,0,output,offset,chunk.length);offset+=chunk.length;Arrays.fill(chunk,(byte)0);}
        require(offset==DATA.length&&zero(opener.borrowedRead));return output;
    }
    public static void main(String[] args)throws Exception {
        Path root=Path.of(args[0]);int cases=0;
        Opener basic=new Opener(root,"basic");ExperimentalPlaintextDocumentFile good=owner(basic);write(good,basic);
        require(Arrays.equals(read(good,basic),DATA)&&good.readbackComplete());denied(good::openReadback);
        good.close();good.close();require(basic.writerCloses==1&&basic.readerCloses==1&&Arrays.equals(Files.readAllBytes(basic.file),DATA));cases++;

        Opener old=new Opener(root,"old");Files.write(old.file,new byte[]{8,9});ExperimentalPlaintextDocumentFile refusing=owner(old);
        denied(refusing::begin);refusing.close();require(Arrays.equals(Files.readAllBytes(old.file),new byte[]{8,9}));cases++;

        for(long length:new long[]{0,-1,ExperimentalPlaintextDocumentFile.MAX_BYTES+1}){
            try{new ExperimentalPlaintextDocumentFile(basic,length,()->{});throw new AssertionError("Expected bounds");}catch(IllegalArgumentException expected){}
        }
        new ExperimentalPlaintextDocumentFile(basic,ExperimentalPlaintextDocumentFile.MAX_BYTES,()->{}).close();cases++;

        Opener bounds=new Opener(root,"bounds");ExperimentalPlaintextDocumentFile bounded=new ExperimentalPlaintextDocumentFile(bounds,2,()->{});
        denied(()->bounded.append(new byte[]{1}));bounded.begin();denied(()->bounded.append(null));denied(()->bounded.append(new byte[0]));
        denied(()->bounded.append(new byte[65537]));denied(()->bounded.append(new byte[3]));bounded.append(new byte[]{4,5});
        bounded.finishWrites();bounded.close();require(Arrays.equals(Files.readAllBytes(bounds.file),new byte[]{4,5}));cases++;

        Opener early=new Opener(root,"early");ExperimentalPlaintextDocumentFile incomplete=owner(early);incomplete.begin();incomplete.append(new byte[]{1});
        denied(incomplete::finishWrites);denied(()->incomplete.append(new byte[]{2}));incomplete.close();require(Files.size(early.file)==1);cases++;

        Opener replaced=new Opener(root,"replaced");ExperimentalPlaintextDocumentFile changed=owner(replaced);write(changed,replaced);
        Path retained=root.resolve("retained");Files.move(replaced.file,retained);Files.write(replaced.file,DATA);denied(changed::openReadback);changed.close();
        require(Arrays.equals(Files.readAllBytes(retained),DATA));cases++;

        Opener modified=new Opener(root,"modified");ExperimentalPlaintextDocumentFile actual=owner(modified);write(actual,modified);
        byte[] different=DATA.clone();different[0]^=1;Files.write(modified.file,different);
        require(Arrays.equals(read(actual,modified),different));actual.close(); // Caller MUST compare content digest.
        cases++;

        for(int delta:new int[]{-1,1}){
            Opener sized=new Opener(root,"length"+delta);ExperimentalPlaintextDocumentFile exact=owner(sized);write(exact,sized);
            Files.write(sized.file,new byte[DATA.length+delta]);denied(exact::openReadback);exact.close();
        }cases++;

        Opener stale=new Opener(root,"stale");ExperimentalPlaintextDocumentFile revoked=new ExperimentalPlaintextDocumentFile(stale,1,()->{throw new IllegalStateException();});
        denied(revoked::begin);revoked.close();require(stale.opens==0&&Files.size(stale.file)==0);cases++;

        Opener late=new Opener(root,"late-writer");late.opening=new CountDownLatch(1);late.allowOpen=new CountDownLatch(1);
        ExperimentalPlaintextDocumentFile opening=owner(late);CompletableFuture<Boolean> operation=deniedAsync(opening::begin);waitFor(late.opening);
        CompletableFuture<Void> closing=CompletableFuture.runAsync(()->{try{opening.close();}catch(IOException error){throw new RuntimeException(error);}});
        waitFor(late.interrupted);require(!closing.isDone());late.allowOpen.countDown();closing.get(5,TimeUnit.SECONDS);
        require(operation.get(5,TimeUnit.SECONDS)&&!late.rawWriter.isOpen()&&Files.size(late.file)==0);cases++;

        Opener held=new Opener(root,"held-write");held.writing=new CountDownLatch(1);held.allowWrite=new CountDownLatch(1);
        ExperimentalPlaintextDocumentFile writing=owner(held);writing.begin();byte[] input=new byte[]{13,14};
        operation=deniedAsync(()->writing.append(input));waitFor(held.writing);
        closing=CompletableFuture.runAsync(()->{try{writing.close();}catch(IOException error){throw new RuntimeException(error);}});
        waitFor(held.interrupted);require(!closing.isDone());held.allowWrite.countDown();closing.get(5,TimeUnit.SECONDS);
        require(operation.get(5,TimeUnit.SECONDS)&&zero(held.borrowedWrite)&&Arrays.equals(input,new byte[]{13,14}));cases++;

        Opener lateRead=new Opener(root,"late-reader");ExperimentalPlaintextDocumentFile reading=owner(lateRead);write(reading,lateRead);
        lateRead.opening=new CountDownLatch(1);lateRead.allowOpen=new CountDownLatch(1);lateRead.holdReaderOpen=true;
        operation=deniedAsync(reading::openReadback);waitFor(lateRead.opening);
        closing=CompletableFuture.runAsync(()->{try{reading.close();}catch(IOException error){throw new RuntimeException(error);}});
        waitFor(lateRead.interrupted);require(!closing.isDone());lateRead.allowOpen.countDown();closing.get(5,TimeUnit.SECONDS);
        require(operation.get(5,TimeUnit.SECONDS)&&!lateRead.rawReader.isOpen());cases++;

        Opener heldRead=new Opener(root,"held-read");ExperimentalPlaintextDocumentFile inRead=owner(heldRead);write(inRead,heldRead);inRead.openReadback();
        heldRead.reading=new CountDownLatch(1);heldRead.allowRead=new CountDownLatch(1);operation=deniedAsync(inRead::read);waitFor(heldRead.reading);
        closing=CompletableFuture.runAsync(()->{try{inRead.close();}catch(IOException error){throw new RuntimeException(error);}});
        waitFor(heldRead.interrupted);require(!closing.isDone());heldRead.allowRead.countDown();closing.get(5,TimeUnit.SECONDS);
        require(operation.get(5,TimeUnit.SECONDS)&&zero(heldRead.borrowedRead)&&!inRead.readbackComplete());cases++;

        Opener uncertain=new Opener(root,"uncertain-writer");ExperimentalPlaintextDocumentFile retainedOwner=owner(uncertain);
        retainedOwner.begin();retainedOwner.append(new byte[]{7});uncertain.failWriterClose=true;denied(retainedOwner::close);
        uncertain.failWriterClose=false;denied(retainedOwner::close);denied(()->retainedOwner.append(new byte[]{8}));require(uncertain.writerCloses==1);
        uncertain.rawWriter.close();cases++; // Only fixture knows injected throw preceded close.

        Opener uncertainRead=new Opener(root,"uncertain-reader");ExperimentalPlaintextDocumentFile failedReader=owner(uncertainRead);write(failedReader,uncertainRead);
        failedReader.openReadback();while(true){byte[] chunk=failedReader.read();require(chunk!=null);Arrays.fill(chunk,(byte)0);if(uncertainRead.rawReader.position()==DATA.length)break;}
        uncertainRead.failReaderClose=true;denied(failedReader::read);require(!failedReader.readbackComplete()&&zero(uncertainRead.borrowedRead));denied(failedReader::close);
        uncertainRead.failReaderClose=false;denied(failedReader::close);require(uncertainRead.readerCloses==1);uncertainRead.rawReader.close();cases++;

        Opener partial=new Opener(root,"partial");ExperimentalPlaintextDocumentFile partialOwner=owner(partial);partialOwner.begin();partial.failWrite=true;
        byte[] original=new byte[]{20,21};denied(()->partialOwner.append(original));require(zero(partial.borrowedWrite)&&Arrays.equals(original,new byte[]{20,21}));
        denied(partialOwner::finishWrites);partialOwner.close();require(Arrays.equals(Files.readAllBytes(partial.file),new byte[]{20}));cases++;

        for(int mode=0;mode<3;mode++){
            Opener badRead=new Opener(root,"bad-read"+mode);ExperimentalPlaintextDocumentFile bad=owner(badRead);write(bad,badRead);bad.openReadback();
            badRead.failRead=mode==0;badRead.readMode=mode;denied(bad::read);require(zero(badRead.borrowedRead)&&!bad.readbackComplete());bad.close();cases++;
        }
        Opener unsynced=new Opener(root,"unsynced");ExperimentalPlaintextDocumentFile sync=new ExperimentalPlaintextDocumentFile(unsynced,1,()->{});
        sync.begin();sync.append(new byte[]{44});unsynced.failSync=true;denied(sync::finishWrites);denied(sync::openReadback);sync.close();require(Files.size(unsynced.file)==1);cases++;
        Opener reentrant=new Opener(root,"reentrant");ExperimentalPlaintextDocumentFile[] holder=new ExperimentalPlaintextDocumentFile[1];
        holder[0]=new ExperimentalPlaintextDocumentFile(reentrant,1,()->{try{holder[0].close();}catch(IOException error){throw new IllegalStateException(error);}});
        denied(holder[0]::begin);require(reentrant.opens==0&&Files.size(reentrant.file)==0);holder[0].close();cases++;
        require(cases==21);System.out.println("PASS_PLAINTEXT_DOCUMENT_FILE cases="+cases+" android_provider_and_auth=false");
    }
}
