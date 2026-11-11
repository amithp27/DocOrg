package dev.docsafe.indexworkerprobe;

import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import android.os.Process;
import android.os.RemoteException;
import java.util.function.Consumer;

/** Public generated values only. Session/source tokens are not authentication. */
final class Wire {
  static final String TOKEN = "dev.docsafe.indexworkerprobe.generated.v1";
  static final int BOOT = IBinder.FIRST_CALL_TRANSACTION;
  static final int TRANSFER = BOOT + 1, QUEUE = BOOT + 2, REVOKE = BOOT + 3;
  static final int TERMINATE = BOOT + 4, CLOSE = BOOT + 5, QUERY = BOOT + 6;
  static final int DELIVER = BOOT + 7;
  static final int CALLBACK = BOOT + 20, CLIENT_ATTACH = BOOT + 30, CLIENT_EXIT = BOOT + 31;
  static final int OK = 1, REFUSED = 2, PENDING = 3, CLOSED = 4;
  static final int STARTED = 1, DONE = 2;

  static void boundary(Parcel data) {
    if (Binder.getCallingUid() != Process.myUid() || data.dataAvail() > 512)
      throw new SecurityException("Generated protocol boundary");
    data.enforceInterface(TOKEN);
  }

  static int call(IBinder binder, int code, Consumer<Parcel> fill) throws RemoteException {
    Parcel data = Parcel.obtain(), reply = Parcel.obtain();
    try {
      data.writeInterfaceToken(TOKEN); fill.accept(data);
      if (!binder.transact(code, data, reply, 0)) throw new RemoteException("Unknown probe transaction");
      reply.readException();
      return reply.readInt();
    } finally { data.recycle(); reply.recycle(); }
  }

  static final class Identity {
    final long generation;
    final String session, source;
    final IBinder client;
    Identity(long generation, String session, String source, IBinder client) {
      if (generation <= 0 || session == null || !session.matches("[0-9a-f-]{36}") ||
          source == null || !source.matches("[0-9a-f]{64}") || client == null)
        throw new IllegalArgumentException("Generated identity bounds");
      this.generation = generation; this.session = session; this.source = source; this.client = client;
    }
    static Identity read(Parcel data) {
      return new Identity(data.readLong(), data.readString(), data.readString(), data.readStrongBinder());
    }
    void write(Parcel data) {
      data.writeLong(generation); data.writeString(session); data.writeString(source);
      data.writeStrongBinder(client);
    }
    boolean same(Identity other) {
      return generation == other.generation && session.equals(other.session) &&
          source.equals(other.source) && client == other.client;
    }
  }

  static void end(Parcel data) {
    if (data.dataAvail() != 0) throw new IllegalArgumentException("Trailing generated protocol fields");
  }
  private Wire() {}
}
