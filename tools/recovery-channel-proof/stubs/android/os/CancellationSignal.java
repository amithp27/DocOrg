package android.os;
public final class CancellationSignal {public volatile boolean cancelled;public final java.util.concurrent.CountDownLatch cancellation=new java.util.concurrent.CountDownLatch(1);
 public void cancel(){cancelled=true;cancellation.countDown();}
 public void throwIfCanceled(){if(cancelled)throw new IllegalStateException("Generated cancellation");}}
