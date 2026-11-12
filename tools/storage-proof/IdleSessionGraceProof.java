import dev.docorg.docorg.storage.ExperimentalIdleSessionGrace;

public final class IdleSessionGraceProof {
    private static int checks;
    private static void require(boolean value) { checks++; if(!value)throw new AssertionError("Idle grace boundary"); }
    public static void main(String[] args) {
        Object original = new Object(), next = new Object();
        var grace = ExperimentalIdleSessionGrace.begin(original, 5000);
        require(grace.canResume(original,5000));
        require(grace.canResume(original,124999));
        require(!grace.canResume(original,125000));
        require(!grace.canResume(original,Long.MAX_VALUE));
        require(!grace.canResume(original,4999));
        require(!grace.canResume(next,5001));
        require(!grace.canResume(null,5001));
        var replacement = ExperimentalIdleSessionGrace.begin(next,6000);
        require(!grace.owns(next));
        require(replacement.canResume(next,6001));
        require(grace.owns(original));
        for(long invalid : new long[]{-1,Long.MAX_VALUE}) {
            try { ExperimentalIdleSessionGrace.begin(original,invalid);throw new AssertionError("Bad clock admitted"); }
            catch(IllegalArgumentException expected) { checks++; }
        }
        try { ExperimentalIdleSessionGrace.begin(null,0);throw new AssertionError("Missing owner admitted"); }
        catch(IllegalArgumentException expected) { checks++; }
        require(ExperimentalIdleSessionGrace.GRACE_MILLIS==120000L);
        System.out.println("PASS_IDLE_GRACE_DEADLINE_ONLY checks="+checks);
    }
}
