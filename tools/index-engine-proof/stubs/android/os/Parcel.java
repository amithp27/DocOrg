package android.os;
/** Host control proof only: not a Binder serialization implementation. */
public class Parcel {
 public int dataAvail(){return 0;}public int dataPosition(){return 0;}public void setDataPosition(int p){}
 public void enforceInterface(String s){}public int readInt(){return 0;}public long readLong(){return 0;}
 public String readString(){return null;}public IBinder readStrongBinder(){return null;}public byte[] createByteArray(){return null;}
 public void writeLong(long x){}public void writeInt(int x){status=x;}public void writeString(String x){}public void writeStrongBinder(IBinder x){}
 public Runnable beforeWrite;public int status;public byte[] output;
 public void writeNoException(){if(beforeWrite!=null)beforeWrite.run();}
 public void writeByteArray(byte[] x){output=x==null?null:x.clone();}
}
