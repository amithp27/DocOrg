import dev.docorg.docorg.keys.ExperimentalLocalRootEnvelope;
import dev.docorg.docorg.keys.ExperimentalLocalRootPolicy;
import java.security.GeneralSecurityException;
import java.util.Arrays;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;

public final class LocalRootEnvelopeProof {
    interface Attempt { void run() throws Exception; }
    static void rejects(Attempt attempt) throws Exception {
        try { attempt.run(); } catch (GeneralSecurityException expected) { return; }
        throw new AssertionError("Accepted invalid envelope");
    }
    public static void main(String[] args) throws Exception {
        if (!ExperimentalLocalRootPolicy.isSyntheticRootAlias("docsafe.synthetic.root." + "a".repeat(32))) throw new AssertionError("Alias allowlist");
        for (String alias : new String[]{"docsafe.production.root." + "a".repeat(32), "docsafe.synthetic.root.short",
            "docsafe.synthetic.probe." + "a".repeat(32), "docsafe.synthetic.root." + "A".repeat(32), "other"}) {
            if (ExperimentalLocalRootPolicy.isSyntheticRootAlias(alias)) throw new AssertionError("Broad alias cleanup");
        }
        for (int seconds : new int[]{-1,0}) ExperimentalLocalRootPolicy.requirePerOperation(true,seconds,true,3);
        for (int seconds : new int[]{-2,1,30,300}) rejects(() -> ExperimentalLocalRootPolicy.requirePerOperation(true,seconds,true,3));
        for (int types : new int[]{0,1,2,7}) rejects(() -> ExperimentalLocalRootPolicy.requirePerOperation(true,0,true,types));
        rejects(() -> ExperimentalLocalRootPolicy.requirePerOperation(false,0,true,3));
        rejects(() -> ExperimentalLocalRootPolicy.requirePerOperation(true,0,false,3));
        KeyGenerator generator = KeyGenerator.getInstance("AES"); generator.init(256);
        SecretKey key = generator.generateKey(), wrong = generator.generateKey();
        byte[] vault = new byte[16], id = new byte[16], root = new byte[32];
        vault[0] = 1; id[0] = 2; Arrays.fill(root, (byte)7);
        byte[] envelope = ExperimentalLocalRootEnvelope.finishEncryption(
            ExperimentalLocalRootEnvelope.encryption(key, vault, id), root, vault, id);
        byte[] restored = ExperimentalLocalRootEnvelope.finishDecryption(
            ExperimentalLocalRootEnvelope.decryption(key, envelope, vault, id), envelope, vault, id);
        if (!Arrays.equals(restored, root) || envelope.length != 100) throw new AssertionError("Round trip");
        for (int i = 0; i < envelope.length; i++) {
            byte[] changed = envelope.clone(); changed[i] ^= 1;
            rejects(() -> ExperimentalLocalRootEnvelope.finishDecryption(
                ExperimentalLocalRootEnvelope.decryption(key, changed, vault, id), changed, vault, id));
        }
        for (int length : new int[]{0, 99, 101, 4096}) {
            byte[] bad = Arrays.copyOf(envelope, length);
            rejects(() -> ExperimentalLocalRootEnvelope.decryption(key, bad, vault, id));
        }
        byte[] otherVault = vault.clone(), otherId = id.clone(); otherVault[1] = 1; otherId[1] = 1;
        rejects(() -> ExperimentalLocalRootEnvelope.decryption(key, envelope, otherVault, id));
        rejects(() -> ExperimentalLocalRootEnvelope.decryption(key, envelope, vault, otherId));
        rejects(() -> ExperimentalLocalRootEnvelope.finishDecryption(
            ExperimentalLocalRootEnvelope.decryption(wrong, envelope, vault, id), envelope, vault, id));
        byte[] second = ExperimentalLocalRootEnvelope.finishEncryption(
            ExperimentalLocalRootEnvelope.encryption(key, vault, id), root, vault, id);
        if (Arrays.equals(Arrays.copyOfRange(second,40,52), Arrays.copyOfRange(envelope,40,52)))
            throw new AssertionError("Repeated nonce");
        rejects(() -> ExperimentalLocalRootEnvelope.finishDecryption(
            ExperimentalLocalRootEnvelope.decryption(key, envelope, vault, id), second, vault, id));
        Arrays.fill(root,(byte)0); Arrays.fill(restored,(byte)0);
        System.out.println("PASS: local root round trip, 100 byte mutations, bounds/context/wrong-key/nonce/cipher mismatch; host JCE only, no Android authentication claim.");
    }
}
