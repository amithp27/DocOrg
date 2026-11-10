package android.os;
public final class Handler {
    public Handler(Looper ignored){}
    public boolean post(Runnable action){Looper.MAIN.execute(action);return true;}
}
