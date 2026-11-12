package dev.docorg.docorg.share;

import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import android.os.Process;
import android.os.RemoteException;
import java.util.Arrays;
import java.util.Objects;

/** Private preparation transport candidate, not user authentication. Every
 * transaction checks exact app UID before parsing, including descriptor calls.
 * Dispatcher must retain exact source/head/generation ownership, join IO before
 * return and forbid publication until verified-copy + vault-lock acknowledgement.
 * No provider, grant, byte preparation or root-key access is implemented here.
 */
public final class ExperimentalShareControl extends Binder {
    public static final String DESCRIPTOR="dev.docsafe.private.original-share.v1";
    public static final int BEGIN=IBinder.FIRST_CALL_TRANSACTION,APPEND=BEGIN+1,SEAL=BEGIN+2,
            READBACK=BEGIN+3,CONFIRM=BEGIN+4,PUBLISH=BEGIN+5,REVOKE=BEGIN+6,CLOSE=BEGIN+7,TERMINATE=BEGIN+8;
    public static final int OK=1,REFUSED=2,CLEANUP_PENDING=3;
    public static final int MAX_CHUNK=65536,HEAD_BYTES=129,MAX_WIRE_BYTES=70000;

    public interface Dispatcher {
        /** Synchronous ownership handoff: returned bytes transfer to transport
         * for serialization/wiping. Never retain decoded request payloads. */
        Response execute(Request request)throws Exception;
        /** Control paths must not wait for buffer, preparation or callback IO. */
        void revoke(Header header)throws Exception;
        void terminate(Header header)throws Exception;
        /** Mark uncertain ownership; this is not a successful cleanup receipt. */
        void uncertain(Header header);
    }
    public static final class Header {
        public final String stage;
        public final long generation,request;
        public Header(String stage,long generation,long request) {
            if(!id(stage)||generation<1||request<1||request>4096)throw invalid();
            this.stage=stage;this.generation=generation;this.request=request;
        }
    }
    /** Opaque source context; structural bounds do not authenticate these bytes.
     * Head129 belongs to protocolv1/current catalog, not a new wallet format. */
    public static final class Binding {
        public final String enrollment;
        private final byte[] store,head,document,payload,digest;
        Binding(String enrollment,byte[] store,byte[] head,byte[] document,byte[] payload,byte[] digest) {
            if(!id(enrollment)||!identifier(store)||head.length!=HEAD_BYTES||
                    !identifier(document)||!identifier(payload)||digest.length!=32)throw invalid();
            this.enrollment=enrollment;this.store=store;this.head=head;this.document=document;this.payload=payload;this.digest=digest;
        }
        public byte[] store(){return store.clone();}
        public byte[] head(){return head.clone();}
        public byte[] document(){return document.clone();}
        public byte[] payload(){return payload.clone();}
        public byte[] digest(){return digest.clone();}
    }
    public static final class Request implements AutoCloseable {
        public final int code;
        public final Header header;
        public final Binding binding;
        public final IBinder parent;
        public final long bytes,durationMillis;
        public final int media;
        private final byte[] payload;
        private Request(int code,Header header,Binding binding,IBinder parent,long bytes,long durationMillis,int media,byte[] payload) {
            this.code=code;this.header=header;this.binding=binding;this.parent=parent;
            this.bytes=bytes;this.durationMillis=durationMillis;this.media=media;this.payload=payload;
        }
        /** Borrow only during Dispatcher.execute; transport clears on return. */
        public byte[] borrowedPayload(){return payload;}
        @Override public void close(){if(payload!=null)Arrays.fill(payload,(byte)0);}
    }
    public static final class Response {
        public final int status;
        private final byte[] bytes;
        /** Transfers exclusive payload ownership, including on invalid output. */
        public Response(int status,byte[] bytes) {
            if((status!=OK&&status!=REFUSED&&status!=CLEANUP_PENDING)||
                    (bytes!=null&&(bytes.length<1||bytes.length>MAX_CHUNK||status!=OK))) {
                if(bytes!=null)Arrays.fill(bytes,(byte)0);
                throw invalid();
            }
            this.status=status;this.bytes=bytes;
        }
    }
    private final Dispatcher dispatcher;
    public ExperimentalShareControl(Dispatcher dispatcher){this.dispatcher=Objects.requireNonNull(dispatcher);}
    private static boolean id(String id){return id!=null&&id.matches("[0-9a-f]{32}")&&!id.equals("00000000000000000000000000000000");}
    private static boolean identifier(byte[] value){
        if(value==null||value.length!=16)return false;
        for(byte b:value)if(b!=0)return true;return false;
    }
    private static IllegalArgumentException invalid(){return new IllegalArgumentException("Private share control unavailable");}
    public static void requireOwnUid(){
        if(Binder.getCallingUid()!=Process.myUid())throw new SecurityException("Private share control unavailable");
    }
    public static void writeHeader(Parcel data,Header header){
        data.writeInterfaceToken(DESCRIPTOR);data.writeString(header.stage);
        data.writeLong(header.generation);data.writeLong(header.request);
    }
    private static byte[] bytes(Parcel data,int minimum,int maximum) {
        int length=data.readInt();
        if(length<minimum||length>maximum)throw invalid();
        byte[] owned=new byte[length];boolean transferred=false;
        try{data.readByteArray(owned);transferred=true;return owned;}
        finally{if(!transferred)Arrays.fill(owned,(byte)0);}
    }
    private static Request decode(int code,Parcel data) {
        data.enforceInterface(DESCRIPTOR);
        Header header=new Header(data.readString(),data.readLong(),data.readLong());
        Binding binding=null;IBinder parent=null;long size=0,duration=0;int media=0;
        byte[] payload=null;boolean transferred=false;
        try {
            if(code==BEGIN) {
                parent=data.readStrongBinder();
                String enrollment=data.readString();
                byte[] store=bytes(data,16,16),head=bytes(data,HEAD_BYTES,HEAD_BYTES),
                        document=bytes(data,16,16),asset=bytes(data,16,16),digest=bytes(data,32,32);
                binding=new Binding(enrollment,store,head,document,asset,digest);
                size=data.readLong();duration=data.readLong();media=data.readInt();
                if(parent==null||size<1||size>ExperimentalShareLease.MAX_BYTES||duration<1||
                        duration>ExperimentalShareLease.MAX_LEASE_MILLIS||media<0||media>3)throw invalid();
            } else if(code==APPEND)payload=bytes(data,1,MAX_CHUNK);
            else if(code==CONFIRM)payload=bytes(data,32,32);
            if(data.dataAvail()!=0)throw invalid();
            Request request=new Request(code,header,binding,parent,size,duration,media,payload);
            transferred=true;return request;
        }finally{if(!transferred&&payload!=null)Arrays.fill(payload,(byte)0);}
    }
    @Override protected boolean onTransact(int code,Parcel data,Parcel reply,int flags)throws RemoteException {
        requireOwnUid(); // Before even descriptor metadata, size or payload reads.
        if(code==INTERFACE_TRANSACTION){if(reply!=null)reply.writeString(DESCRIPTOR);return true;}
        if(code<BEGIN||code>TERMINATE)return false;
        if(data==null||data.dataAvail()>MAX_WIRE_BYTES||data.hasFileDescriptors()||
                (flags==0&&reply==null)||
                (flags!=0&&!(flags==IBinder.FLAG_ONEWAY&&(code==REVOKE||code==TERMINATE))))throw invalid();
        Request request=null;Response response=null;
        try {
            request=decode(code,data);
            if(code==REVOKE){dispatcher.revoke(request.header);response=new Response(OK,null);}
            else if(code==TERMINATE){dispatcher.terminate(request.header);response=new Response(OK,null);}
            else response=Objects.requireNonNull(dispatcher.execute(request));
            if(response.bytes!=null&&code!=READBACK)throw invalid();
            if(reply!=null) {
                reply.writeNoException();reply.writeString(request.header.stage);
                reply.writeLong(request.header.generation);reply.writeLong(request.header.request);
                reply.writeInt(response.status);reply.writeByteArray(response.bytes);
            }
            return true;
        }catch(Exception error) {
            if(request!=null) {
                try{dispatcher.uncertain(request.header);}catch(RuntimeException ignored){}
            }
            if(reply!=null) {
                reply.setDataSize(0);reply.setDataPosition(0);
                reply.writeException(new IllegalStateException("Private share operation uncertain"));
            }
            return true;
        }catch(Error fatal) {
            if(request!=null)try{dispatcher.uncertain(request.header);}catch(Throwable ignored){}
            throw fatal;
        }finally {
            if(request!=null)request.close();
            if(response!=null&&response.bytes!=null)Arrays.fill(response.bytes,(byte)0);
        }
    }
}
