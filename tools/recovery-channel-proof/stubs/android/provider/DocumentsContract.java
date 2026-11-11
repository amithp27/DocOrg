package android.provider;
import android.net.Uri;
import android.content.Context;
public final class DocumentsContract {
 public static boolean isDocumentUri(Context activity,Uri uri){return uri.getPath().startsWith("/document/");}}
