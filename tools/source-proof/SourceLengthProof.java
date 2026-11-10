import dev.docorg.docorg.source.ExperimentalSourceLength;
import java.io.IOException;
public final class SourceLengthProof {
    interface Action {void run() throws Exception;}
    static void refuses(Action action) throws Exception {
        try {action.run();throw new AssertionError("Expected source length refusal");} catch(IOException expected){}
    }
    public static void main(String[] args) throws Exception {
        long max=250L*1024*1024;
        var exact=new ExperimentalSourceLength(max,max);
        for(int i=0;i<4000;i++)exact.accept(65536);
        refuses(()->exact.accept(1));exact.finish();refuses(()->exact.accept(1));
        var empty=new ExperimentalSourceLength(max,0);empty.finish();refuses(()->empty.accept(1));
        var unknown=new ExperimentalSourceLength(max,-1);unknown.accept(7);unknown.finish();
        var truncated=new ExperimentalSourceLength(max,65537);truncated.accept(65536);refuses(truncated::finish);refuses(()->truncated.accept(1));
        var changed=new ExperimentalSourceLength(max,5);refuses(()->changed.accept(6));refuses(()->changed.accept(0));refuses(()->changed.accept(65537));
        refuses(()->new ExperimentalSourceLength(max,max+1));refuses(()->new ExperimentalSourceLength(max,-2));
        System.out.println("PASS: actual 250MiB accounting, one-byte overrun, known/unknown descriptor EOF, truncation, malformed chunks and no read after EOF");
    }
}
