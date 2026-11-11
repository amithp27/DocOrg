package dev.docorg.docorg.storage;

import java.util.ArrayList;
import java.util.List;
import java.util.Objects;

/** Start EVERY revocation before joining. Caller releases the underlying store
 * only after the single completion; a failed group never skips another group.
 */
public final class ExperimentalJoinedInvalidation {
    @FunctionalInterface public interface Completion { void complete(Exception error); }
    @FunctionalInterface public interface Group { void revoke(Completion completion)throws Exception; }
    private final List<Group> groups;
    private final Completion complete;
    private final boolean[] joined;
    private int remaining;
    private boolean starting=true,dispatched;
    private Exception failure;
    private ExperimentalJoinedInvalidation(List<Group> groups,Completion complete) {
        this.groups=new ArrayList<>(groups);this.complete=Objects.requireNonNull(complete);
        joined=new boolean[this.groups.size()];remaining=joined.length;
    }
    public static void join(List<Group> groups,Completion complete) {
        new ExperimentalJoinedInvalidation(groups,complete).start();
    }
    private void start() {
        for(int i=0;i<groups.size();i++) {
            final int index=i;
            try{groups.get(i).revoke(error->acknowledge(index,error));}
            catch(Exception error){
                synchronized(this){if(failure==null)failure=error;}
                acknowledge(index,error);
            }
        }
        synchronized(this){starting=false;}
        dispatch();
    }
    private void acknowledge(int index,Exception error) {
        synchronized(this) {
            if(joined[index])return;
            joined[index]=true;remaining--;
            if(error!=null&&failure==null)failure=error;
        }
        dispatch();
    }
    private void dispatch() {
        Exception error;
        synchronized(this) {
            if(starting||remaining!=0||dispatched)return;
            dispatched=true;error=failure;
        }
        // A lost caller reply cannot revive already joined owners or trigger a
        // second release. Caller still retains its capability until an ack.
        try{complete.complete(error);}catch(RuntimeException ignored){}
    }
}
