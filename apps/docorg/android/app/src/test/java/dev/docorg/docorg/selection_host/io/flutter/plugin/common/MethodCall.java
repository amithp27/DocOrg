package io.flutter.plugin.common;

import java.util.Map;
/** Host map-only argument shim, not an actual StandardMethodCodec execution. */
public final class MethodCall {
    public final String method;
    public final Object arguments;
    public MethodCall(String method, Map<String,Object> arguments) {
        this.method = method; this.arguments = arguments;
    }
    @SuppressWarnings("unchecked") public <T> T argument(String name) {
        return (T) ((Map<?,?>) arguments).get(name);
    }
}
