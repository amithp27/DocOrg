package dev.docsafe.indexworkerprobe;

import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import dev.docorg.docorg.share.ExperimentalShareControl;
import java.io.IOException;
import java.util.Arrays;
import java.util.function.Consumer;

/** Actual Android Parcel/local Binder codec, public values only. This does not
 * establish foreign-UID rejection, provider grants, actor IO or vault locking. */
final class ShareControlCodecProof {
    private final Consumer<Boolean> check;
    private final Spy spy=new Spy();
    private final ExperimentalShareControl control=new ExperimentalShareControl(spy);
    private final ExperimentalShareControl.Header header=
            new ExperimentalShareControl.Header("11111111111111111111111111111111",1,1);
    private final class Spy implements ExperimentalShareControl.Dispatcher {
        int calls,revoke,terminate,uncertain;
        byte[] decoded,output;
        boolean fail,unexpectedPayload;
        ExperimentalShareControl.Binding binding;
        @Override public ExperimentalShareControl.Response execute(ExperimentalShareControl.Request request)throws Exception {
            calls++;decoded=request.borrowedPayload();binding=request.binding;
            if(fail)throw new IOException("PRIVATE-FIXTURE");
            output=(request.code==ExperimentalShareControl.READBACK||unexpectedPayload)?new byte[]{1,2,3}:null;
            return new ExperimentalShareControl.Response(ExperimentalShareControl.OK,output);
        }
        @Override public void revoke(ExperimentalShareControl.Header header){revoke++;}
        @Override public void terminate(ExperimentalShareControl.Header header){terminate++;}
        @Override public void uncertain(ExperimentalShareControl.Header header){uncertain++;}
    }
    ShareControlCodecProof(Consumer<Boolean> check){this.check=check;}
    private void bytes(Parcel data,byte[] bytes){data.writeInt(bytes.length);data.writeByteArray(bytes);}
    private byte[] identifier(int last){byte[] bytes=new byte[16];bytes[15]=(byte)last;return bytes;}
    private void begin(Parcel data,boolean parent,long size,long duration,int media) {
        data.writeStrongBinder(parent?new Binder():null);
        data.writeString("22222222222222222222222222222222");
        bytes(data,identifier(1));bytes(data,new byte[129]);bytes(data,identifier(2));bytes(data,identifier(3));bytes(data,new byte[32]);
        data.writeLong(size);data.writeLong(duration);data.writeInt(media);
    }
    private byte[] call(int code,Consumer<Parcel> body,boolean rejected)throws Exception {
        Parcel data=Parcel.obtain(),reply=Parcel.obtain();
        try {
            ExperimentalShareControl.writeHeader(data,header);body.accept(data);
            boolean failed=false;byte[] result=null;
            try {
                check.accept(control.transact(code,data,reply,0));reply.readException();
                check.accept(header.stage.equals(reply.readString()));
                check.accept(reply.readLong()==header.generation&&reply.readLong()==header.request);
                check.accept(reply.readInt()==ExperimentalShareControl.OK);
                result=reply.createByteArray();check.accept(reply.dataAvail()==0);
            }catch(Exception error){
                failed=true;check.accept(error.getMessage()==null||!error.getMessage().contains("PRIVATE-FIXTURE"));
            }
            check.accept(failed==rejected);return result;
        }finally{data.recycle();reply.recycle();}
    }
    private void malformed(int code,Consumer<Parcel> body)throws Exception {
        int calls=spy.calls;call(code,body,true);check.accept(spy.calls==calls);
    }
    void run()throws Exception {
        Parcel descriptor=Parcel.obtain(),reply=Parcel.obtain();
        try {
            check.accept(control.transact(IBinder.INTERFACE_TRANSACTION,descriptor,reply,0));
            check.accept(ExperimentalShareControl.DESCRIPTOR.equals(reply.readString()));
        }finally{descriptor.recycle();reply.recycle();}
        call(ExperimentalShareControl.BEGIN,p->begin(p,true,3,100,0),false);
        check.accept(spy.binding!=null&&spy.binding.store()[15]==1&&spy.binding.document()[15]==2&&spy.binding.payload()[15]==3);
        byte[] changed=spy.binding.head();changed[0]=9;check.accept(spy.binding.head()[0]==0);
        check.accept(spy.binding.digest().length==32);

        byte[] maximum=new byte[65536];Arrays.fill(maximum,(byte)7);
        call(ExperimentalShareControl.APPEND,p->bytes(p,maximum),false);
        check.accept(spy.decoded!=null&&Arrays.equals(spy.decoded,new byte[65536]));
        check.accept(maximum[0]==7); // Borrowed caller input was not cleared.
        call(ExperimentalShareControl.SEAL,p->{},false);
        byte[] copied=call(ExperimentalShareControl.READBACK,p->{},false);
        check.accept(Arrays.equals(copied,new byte[]{1,2,3})&&Arrays.equals(spy.output,new byte[3]));
        Arrays.fill(copied,(byte)0);Arrays.fill(maximum,(byte)0);
        byte[] confirmation=new byte[32];Arrays.fill(confirmation,(byte)7);
        call(ExperimentalShareControl.CONFIRM,p->bytes(p,confirmation),false);
        check.accept(Arrays.equals(spy.decoded,new byte[32]));
        check.accept(confirmation[0]==7);Arrays.fill(confirmation,(byte)0);
        call(ExperimentalShareControl.PUBLISH,p->{},false);
        call(ExperimentalShareControl.CLOSE,p->{},false);

        malformed(ExperimentalShareControl.BEGIN,p->begin(p,false,3,100,0));
        malformed(ExperimentalShareControl.BEGIN,p->begin(p,true,0,100,0));
        malformed(ExperimentalShareControl.BEGIN,p->begin(p,true,16L*1024*1024+1,100,0));
        malformed(ExperimentalShareControl.BEGIN,p->begin(p,true,3,300001,0));
        malformed(ExperimentalShareControl.BEGIN,p->begin(p,true,3,100,4));
        malformed(ExperimentalShareControl.APPEND,p->{p.writeInt(65537);p.writeByteArray(new byte[1]);});
        malformed(ExperimentalShareControl.APPEND,p->{p.writeInt(1);p.writeByteArray(new byte[2]);});
        malformed(ExperimentalShareControl.APPEND,p->{bytes(p,new byte[]{1});p.writeInt(1);});
        malformed(ExperimentalShareControl.CONFIRM,p->bytes(p,new byte[31]));

        spy.fail=true;int uncertain=spy.uncertain;
        call(ExperimentalShareControl.APPEND,p->bytes(p,new byte[]{7,8,9}),true);
        check.accept(spy.uncertain==uncertain+1&&Arrays.equals(spy.decoded,new byte[3]));spy.fail=false;
        spy.unexpectedPayload=true;uncertain=spy.uncertain;
        call(ExperimentalShareControl.SEAL,p->{},true);
        check.accept(spy.uncertain==uncertain+1&&Arrays.equals(spy.output,new byte[3]));spy.unexpectedPayload=false;

        for(int code:new int[]{ExperimentalShareControl.REVOKE,ExperimentalShareControl.TERMINATE}) {
            Parcel data=Parcel.obtain();
            try{ExperimentalShareControl.writeHeader(data,header);check.accept(control.transact(code,data,null,IBinder.FLAG_ONEWAY));}
            finally{data.recycle();}
        }
        check.accept(spy.revoke==1&&spy.terminate==1);
        Parcel noAck=Parcel.obtain();int before=spy.calls;
        try {
            ExperimentalShareControl.writeHeader(noAck,header);boolean denied=false;
            try{control.transact(ExperimentalShareControl.APPEND,noAck,null,IBinder.FLAG_ONEWAY);}
            catch(Exception expected){denied=true;}
            check.accept(denied&&spy.calls==before);
        }finally{noAck.recycle();}
    }
}
