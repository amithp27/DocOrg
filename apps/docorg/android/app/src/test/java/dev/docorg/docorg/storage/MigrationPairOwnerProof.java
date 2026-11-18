package dev.docorg.docorg.storage;

import java.io.IOException;
import java.util.concurrent.atomic.AtomicInteger;

/** Membership, phase and independently joined release-fault checks. */
public final class MigrationPairOwnerProof {
    private static int cases;
    private interface Attempt { void run() throws Exception; }
    private static void refuse(Attempt attempt) throws Exception {
        try { attempt.run(); } catch (Exception expected) { cases++; return; }
        throw new AssertionError("Expected refusal");
    }
    private static void check(boolean value) { if(!value)throw new AssertionError();cases++; }
    public static void main(String[] ignored) throws Exception {
        String a="00000000000000000000000000000001", b="00000000000000000000000000000002";
        Object source=new Object(), target=new Object();
        ExperimentalMigrationPair<Object> pair=new ExperimentalMigrationPair<>(a,source,b,target);
        check(pair.member(pair.token(),a)==source);
        check(pair.member(pair.token(),b)==target);
        check(pair.cleanupMember(null,a)==source);
        refuse(()->pair.cleanupMember(null,b));
        refuse(()->pair.member(a,a));
        refuse(()->pair.member(pair.token(),pair.token()));
        refuse(()->new ExperimentalMigrationPair<>(a,source,a,target));
        refuse(()->new ExperimentalMigrationPair<>(a,source,b,source));
        refuse(()->pair.checkMethod(source,"commit"));
        refuse(()->pair.checkMethod(source,"beginWrite"));
        refuse(()->pair.checkMethod(target,"pinPreservationSource"));
        refuse(()->pair.checkMethod(target,"commit"));
        refuse(pair::preservationFinished);
        pair.preservationBegan();
        refuse(()->pair.checkMethod(target,"beginWrite"));
        pair.preservationFinished();
        pair.checkMethod(target,"beginWrite");pair.checkMethod(target,"commit");cases++;
        AtomicInteger first=new AtomicInteger(),second=new AtomicInteger();
        refuse(()->ExperimentalMigrationPair.join(()->{first.incrementAndGet();throw new IOException("first");},()->{second.incrementAndGet();throw new IOException("second");}));
        check(first.get()==1 && second.get()==1);
        ExperimentalMigrationPair.join(first::incrementAndGet,second::incrementAndGet);
        check(first.get()==2 && second.get()==2);
        System.out.println("PASS_MIGRATION_PAIR_OWNER cases="+cases);
    }
}
