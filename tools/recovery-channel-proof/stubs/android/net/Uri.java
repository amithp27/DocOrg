package android.net;
import java.net.URI;
public final class Uri {
 private final URI uri;
 private Uri(String value){uri=URI.create(value);}
 public static Uri parse(String value){return new Uri(value);}
 public String getScheme(){return uri.getScheme();}
 public String getAuthority(){return uri.getAuthority();}
 public String getPath(){return uri.getPath();}
 @Override public String toString(){return uri.toString();}
}
