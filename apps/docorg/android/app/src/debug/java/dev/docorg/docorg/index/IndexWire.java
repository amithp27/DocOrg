package dev.docorg.docorg.index;

import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import android.os.Process;

/** Same-UID control envelope. Tokens do not replace vault/root authentication. */
public final class IndexWire {
  public static final String TOKEN="docsafe.index.worker.v1";
  public static final int BOOT=IBinder.FIRST_CALL_TRANSACTION, OPEN=BOOT+1,
      BEGIN=BOOT+2, PUT=BOOT+3, REMOVE=BOOT+4, FLUSH=BOOT+5,
      FINISH=BOOT+6, ADMIT=BOOT+7, QUERY=BOOT+8, STOP=BOOT+9;
  public static final int OK=0, ARGUMENT=1, SQL=2, MISMATCH=3, INTERRUPTED=4,
      BUSY=5, CIPHER=6, INCOMPLETE=7;
  public static final int MAX_BYTES=524288;
  public static void boundary(Parcel data) {
    if(Binder.getCallingUid()!=Process.myUid() || data.dataAvail()>MAX_BYTES+4096)
      throw new SecurityException("Index owner boundary");
    data.enforceInterface(TOKEN);
  }
  public static byte[] bytes(Parcel data,int max,boolean nullable) {
    int at=data.dataPosition(),size=data.readInt();
    if(nullable && size==-1)return null;
    if(size<0 || size>max || data.dataAvail()<size)throw new IllegalArgumentException("Index byte bounds");
    data.setDataPosition(at);byte[] value=data.createByteArray();
    if(value==null || value.length!=size)throw new IllegalArgumentException("Index byte bounds");return value;
  }
  public static void end(Parcel data) { if(data.dataAvail()!=0)throw new IllegalArgumentException("Index trailing fields"); }
  public static final class Identity {
    public final long generation;
    public final String session,scope;
    public final IBinder client;
    public Identity(long generation,String session,String scope,IBinder client) {
      if(generation<1 || session==null || !session.matches("[0-9a-f-]{36}") || scope==null || !scope.matches("[0-9a-f]{64}") || client==null)
        throw new IllegalArgumentException("Index identity bounds");
      this.generation=generation;this.session=session;this.scope=scope;this.client=client;
    }
    public static Identity read(Parcel data) { return new Identity(data.readLong(),data.readString(),data.readString(),data.readStrongBinder()); }
    public void write(Parcel data) { data.writeLong(generation);data.writeString(session);data.writeString(scope);data.writeStrongBinder(client); }
    boolean same(Identity other) { return generation==other.generation && session.equals(other.session) && scope.equals(other.scope) && client==other.client; }
  }
  private IndexWire() {}
}
