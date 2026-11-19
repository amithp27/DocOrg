package dev.docorg.docorg.keys;

import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.util.Arrays;

/** Existing-only, key-free metadata reader. Syntax/binding is NOT authentication.
 * Register this owner before read(); close failures retain each exact lease for
 * retry. A borrowed live registry is checked but never closed or replaced. */
public final class ExperimentalRetainedWalletStateReader implements AutoCloseable {
    private final Path appRoot;
    private final byte[] enrollment,store;
    private final ExperimentalStorageCoordinator.DirectorySync sync;
    private ExperimentalEnrollmentRegistry ownedRegistry;
    private ExperimentalStorageCoordinator.Lease storeLease;
    private boolean started,closed;
    public static final class UntrustedState {
        private final byte[] record,head;
        private UntrustedState(byte[] record,byte[] head){this.record=record.clone();this.head=head.clone();}
        public byte[] record(){return record.clone();}
        public byte[] head(){return head.clone();}
    }
    public ExperimentalRetainedWalletStateReader(Path appRoot,byte[] enrollment,byte[] store,
            ExperimentalStorageCoordinator.DirectorySync sync)throws IOException {
        id(enrollment);id(store);this.appRoot=appRoot.toAbsolutePath().normalize();
        this.enrollment=enrollment.clone();this.store=store.clone();this.sync=sync;
    }
    private static void id(byte[] bytes)throws IOException {
        if(bytes==null||bytes.length!=16)throw new IOException("Retained identity bounds");
        int value=0;for(byte b:bytes)value|=b;if(value==0)throw new IOException("Zero retained identity");
    }
    private static String hex(byte[] bytes){StringBuilder out=new StringBuilder();for(byte b:bytes)out.append(String.format(java.util.Locale.ROOT,"%02x",b&255));return out.toString();}
    private static void existing(Path root)throws IOException {
        if(!Files.isDirectory(root,LinkOption.NOFOLLOW_LINKS)||!root.equals(root.toRealPath())||
                !Files.isRegularFile(root.resolve("coordinator.lock"),LinkOption.NOFOLLOW_LINKS))
            throw new IOException("Missing/aliased retained directory or lock");
    }
    public UntrustedState read(ExperimentalEnrollmentRegistry borrowed,
            ExperimentalStorageCoordinator.ActiveSession active)throws IOException {
        if(started||closed)throw new IOException("Retained reader one-shot");started=true;
        active.check();
        if(!Files.isDirectory(appRoot,LinkOption.NOFOLLOW_LINKS)||!appRoot.equals(appRoot.toRealPath()))throw new IOException("Retained app identity");
        Path enrollmentRoot=appRoot.resolve("docsafe-enrollment-proof-"+hex(enrollment));
        Path storeRoot=appRoot.resolve("docsafe-enrolled-store-"+hex(store));
        existing(enrollmentRoot);existing(storeRoot);
        ExperimentalEnrollmentRegistry registry=borrowed;
        if(registry==null){ownedRegistry=ExperimentalEnrollmentRegistry.open(enrollmentRoot,sync);registry=ownedRegistry;}
        registry.checkDirectory(enrollmentRoot);active.check();
        ExperimentalEnrollmentRegistry.Snapshot snapshot=registry.load();
        if(!Arrays.equals(snapshot.reservation.enrollmentId(),enrollment)||!Arrays.equals(snapshot.reservation.storeId(),store))
            throw new IOException("Retained reservation binding mismatch");
        byte[] record=snapshot.record();
        if(record==null||record.length!=ExperimentalEnrollmentRegistry.RECORD_BYTES)throw new IOException("Missing retained enrollment publication");
        active.check();registry.checkDirectory(enrollmentRoot);
        storeLease=ExperimentalStorageCoordinator.acquire(storeRoot,sync);
        byte[] head;
        if(record[4]==2) {
            // Public v2 syntax selects untrusted control transport only. Core must
            // later authenticate record/head/guards before any packed document IO.
            head=storeLease.readUntrustedHeadControl(active);
            registry.checkDirectory(enrollmentRoot);active.check();
            if(!Arrays.equals(head,storeLease.readUntrustedHeadControl(active)))throw new IOException("Retained metadata head changed before delivery");
            registry.checkDirectory(enrollmentRoot);active.check();
        }else {
            storeLease.checkOwnership();active.check();head=storeLease.readHead();
            storeLease.checkOwnership();registry.checkDirectory(enrollmentRoot);active.check();
        }
        if(head==null||head.length!=129||head[0]!='D'||head[1]!='S'||head[2]!='W'||head[3]!='H'||
                (head[4]!=1&&head[4]!=2)||!Arrays.equals(Arrays.copyOfRange(head,5,21),snapshot.reservation.vaultId()))
            throw new IOException("Missing/malformed/unsupported retained head");
        return new UntrustedState(record,head);
    }
    @Override public void close()throws IOException {
        if(closed)return;
        // Clear only successfully joined exact resources. Never discard a failed close.
        if(storeLease!=null){storeLease.close();storeLease=null;}
        if(ownedRegistry!=null){ownedRegistry.close();ownedRegistry=null;}
        closed=true;
    }
}
