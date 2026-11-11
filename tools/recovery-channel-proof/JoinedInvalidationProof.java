import dev.docorg.docorg.storage.ExperimentalJoinedInvalidation;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

/** Actual portable native join helper; no Android/auth/store durability claim. */
public final class JoinedInvalidationProof {
    private static void require(boolean value){if(!value)throw new AssertionError("Generated invalidation assertion");}
    public static void main(String[] args)throws Exception {
        int cases=0;
        AtomicInteger started=new AtomicInteger(),completed=new AtomicInteger();
        ExperimentalJoinedInvalidation.join(List.of(
            done->{started.incrementAndGet();done.complete(null);},
            done->{started.incrementAndGet();done.complete(null);}),error->{require(error==null&&started.get()==2);completed.incrementAndGet();});
        require(completed.get()==1);cases++;

        AtomicReference<ExperimentalJoinedInvalidation.Completion> held=new AtomicReference<>();
        AtomicInteger others=new AtomicInteger(),joined=new AtomicInteger();
        ExperimentalJoinedInvalidation.join(List.of(held::set,done->{others.incrementAndGet();done.complete(null);}),error->joined.incrementAndGet());
        require(others.get()==1&&joined.get()==0);held.get().complete(null);require(joined.get()==1);cases++;

        AtomicInteger afterThrow=new AtomicInteger();AtomicReference<Exception> failed=new AtomicReference<>();
        ExperimentalJoinedInvalidation.join(List.of(done->{throw new IOException("Generated starter failure");},
            done->{afterThrow.incrementAndGet();done.complete(null);}),failed::set);
        require(afterThrow.get()==1&&failed.get() instanceof IOException);cases++;

        AtomicInteger lateThrow=new AtomicInteger();
        ExperimentalJoinedInvalidation.join(List.of(done->{done.complete(null);throw new IOException("Generated throw after callback");}),error->{
            require(error instanceof IOException);lateThrow.incrementAndGet();});require(lateThrow.get()==1);cases++;

        AtomicInteger duplicate=new AtomicInteger();
        ExperimentalJoinedInvalidation.join(List.of(done->{done.complete(null);done.complete(new IOException("Generated duplicate"));}),error->{require(error==null);duplicate.incrementAndGet();});
        require(duplicate.get()==1);cases++;

        AtomicInteger empty=new AtomicInteger();ExperimentalJoinedInvalidation.join(List.of(),error->{require(error==null);empty.incrementAndGet();});
        require(empty.get()==1);cases++;

        AtomicInteger lost=new AtomicInteger();ExperimentalJoinedInvalidation.join(List.of(done->done.complete(null)),error->{lost.incrementAndGet();throw new IllegalStateException("Generated lost reply");});
        require(lost.get()==1);cases++;

        for(int round=0;round<100;round++) {
            CountDownLatch ready=new CountDownLatch(3),release=new CountDownLatch(1),done=new CountDownLatch(1);
            AtomicInteger allStarted=new AtomicInteger(),once=new AtomicInteger();List<CompletableFuture<Void>> threads=new ArrayList<>();
            List<ExperimentalJoinedInvalidation.Group> groups=new ArrayList<>();
            for(int i=0;i<3;i++)groups.add(callback->{allStarted.incrementAndGet();threads.add(CompletableFuture.runAsync(()->{
                ready.countDown();try{require(release.await(5,TimeUnit.SECONDS));}catch(InterruptedException error){throw new RuntimeException(error);}
                callback.complete(null);callback.complete(null);
            }));});
            ExperimentalJoinedInvalidation.join(groups,error->{require(error==null&&allStarted.get()==3);once.incrementAndGet();done.countDown();});
            require(ready.await(5,TimeUnit.SECONDS));require(once.get()==0);release.countDown();require(done.await(5,TimeUnit.SECONDS));
            CompletableFuture.allOf(threads.toArray(new CompletableFuture<?>[0])).get(5,TimeUnit.SECONDS);require(once.get()==1);
        }cases++;

        AtomicReference<ExperimentalJoinedInvalidation.Completion> last=new AtomicReference<>();AtomicInteger errorDone=new AtomicInteger();
        ExperimentalJoinedInvalidation.join(List.of(callback->callback.complete(new IOException("Generated cleanup failure")),last::set),error->{require(error instanceof IOException);errorDone.incrementAndGet();});
        require(errorDone.get()==0);last.get().complete(null);require(errorDone.get()==1);cases++;

        require(cases==9);System.out.println("PASS_JOINED_INVALIDATION cases="+cases+" race_rounds=100");
    }
}
