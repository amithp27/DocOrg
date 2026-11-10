import dev.docorg.docorg.source.ExperimentalSourceInput;
import java.io.IOException;
import java.io.InputStream;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.atomic.AtomicReference;

public final class SourceInputProof {
    static final class Owned extends InputStream {
        int closes; boolean fail;
        @Override public int read() { return -1; }
        @Override public void close() throws IOException { closes++; if(fail)throw new IOException("Synthetic release failed"); }
    }
    static void require(boolean value) { if(!value)throw new AssertionError(); }
    public static void main(String[] args) throws Exception {
        var early = new ExperimentalSourceInput(); var late = new Owned(); early.close();
        try { early.install(late);throw new AssertionError(); } catch(IOException expected) { }
        require(late.closes==1 && early.get()==null);
        var regular = new ExperimentalSourceInput();var input=new Owned();regular.install(input);regular.close();regular.close();
        require(input.closes==1 && regular.get()==null);
        var retry = new ExperimentalSourceInput();input=new Owned();input.fail=true;retry.install(input);
        try {retry.close();throw new AssertionError();}catch(IOException expected){}
        require(retry.get()==input);input.fail=false;retry.close();require(retry.get()==null && input.closes==2);
        for(int i=0;i<100;i++) {
            var owner=new ExperimentalSourceInput();var pending=new Owned();
            var allocated=new CountDownLatch(1);var release=new CountDownLatch(1);var failure=new AtomicReference<Throwable>();
            Thread worker=new Thread(()->{
                allocated.countDown();
                try {release.await();owner.install(pending);failure.set(new AssertionError("Late open accepted"));}
                catch(IOException expected){}catch(Throwable error){failure.set(error);}
            });
            worker.start();allocated.await();owner.close();release.countDown();worker.join(5000);
            require(!worker.isAlive() && failure.get()==null && pending.closes==1 && owner.get()==null);
        }
        System.out.println("PASS: early/late input ownership, idempotence, failed-close retention/retry and 100 controlled delayed-open cancellations");
    }
}
