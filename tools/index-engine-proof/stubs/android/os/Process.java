package android.os;
public class Process { public static int myUid(){return 1000;}public static int myPid(){return 1;}public static void killProcess(int p){throw new AssertionError("Host must not run process control");} }
