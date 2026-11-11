package android.content;
import android.net.Uri;
public final class Intent {
 public static final String ACTION_CREATE_DOCUMENT="create",ACTION_OPEN_DOCUMENT="open-document",CATEGORY_OPENABLE="open",EXTRA_TITLE="title",EXTRA_LOCAL_ONLY="local";
 public static final int FLAG_GRANT_READ_URI_PERMISSION=1,FLAG_GRANT_WRITE_URI_PERMISSION=2;
 public String type;public boolean local;public String title;public Uri data;
 public Intent(){} public Intent(String action){}
 public Intent addCategory(String value){return this;}
 public Intent setType(String value){type=value;return this;}
 public Intent putExtra(String key,String value){title=value;return this;}
 public Intent putExtra(String key,boolean value){local=value;return this;}
 public Intent addFlags(int flags){return this;}
 public Uri getData(){return data;}
 public Intent setData(Uri value){data=value;return this;}
}
