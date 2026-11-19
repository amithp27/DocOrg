package dev.docorg.docorg.index;

/** Worker-owned singleton only; never accepts or returns a native address.
 * Android Service loads the library and authenticates the exact Binder owner.
 * No method by itself grants vault/key/file authority. */
final class NativeIndex {
  static void load() { System.loadLibrary("docsafe_index"); }
  static native int open(String privatePath, byte[] transferredKey, boolean create);
  static native int begin(byte[] sourceCookie, byte[] previousCookie);
  static native int putBatch(byte[] ownedPacket);
  static native int remove(int kind, byte[] utf8Id);
  static native int flush();
  static native int finish(long[] expectedCounts);
  static native int admit(byte[] sourceCookie);
  static native byte[] query(byte[] ownedPacket);
  static native void interrupt();
  static native int close();
  private NativeIndex() {}
}
