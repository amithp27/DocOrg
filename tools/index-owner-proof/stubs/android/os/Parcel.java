package android.os;
import java.util.ArrayList;
import java.util.Arrays;
/** Test ledger only, not Android marshaling or Binder acceptance. */
public class Parcel {
 public static final java.util.List<byte[]> createdArrays=new java.util.concurrent.CopyOnWriteArrayList<>();
 private final ArrayList<Object> values=new ArrayList<>();private int at;
 public static Parcel obtain(){return new Parcel();}
 public void recycle(){for(Object v:values)if(v instanceof byte[])Arrays.fill((byte[])v,(byte)0);values.clear();}
 public int dataPosition(){return at;}public void setDataPosition(int n){at=n;}
 public int dataAvail(){int n=0;for(int i=at;i<values.size();i++){Object v=values.get(i);n+=v instanceof byte[]?((byte[])v).length:8;}return n;}
 public void writeInt(int n){values.add(n);}public int readInt(){return (Integer)values.get(at++);}
 public void writeLong(long n){values.add(n);}public long readLong(){return (Long)values.get(at++);}
 public void writeString(String s){values.add(s);}public String readString(){return (String)values.get(at++);}
 public void writeStrongBinder(IBinder b){values.add(b);}public IBinder readStrongBinder(){return (IBinder)values.get(at++);}
 public void writeByteArray(byte[] b){writeInt(b==null?-1:b.length);if(b!=null)values.add(b.clone());}
 public byte[] createByteArray(){int n=readInt();if(n==-1)return null;byte[] b=(byte[])values.get(at++);if(n!=b.length)throw new IllegalArgumentException();byte[] copy=b.clone();createdArrays.add(copy);return copy;}
 public void writeInterfaceToken(String s){writeString(s);}public void enforceInterface(String s){if(!s.equals(readString()))throw new SecurityException();}
 public void writeNoException(){writeInt(0);}public void readException(){if(readInt()!=0)throw new IllegalStateException();}
}
