package io.flutter.plugin.common;
import java.util.Map;
public final class MethodCall {
 public final String method; private final Map<String,Object> values;
 public MethodCall(String method,Map<String,Object> values){this.method=method;this.values=values;}
 @SuppressWarnings("unchecked") public <T> T argument(String name){return (T)values.get(name);}
}
