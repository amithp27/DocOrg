package dev.docorg.docorg.keys;

import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** Candidate device-local envelope only. Provider/authentication policy is external.
 * Not a portable recovery envelope. Never serialize the wrapping key.
 */
public final class ExperimentalLocalRootEnvelope {
    private ExperimentalLocalRootEnvelope() {}
    public static final int BYTES = 100;
    private static final int HEADER = 40;
    private static final byte[] MAGIC = {'D','S','L','R','O','O','T',1};

    private static byte[] header(byte[] vault, byte[] keyId) throws GeneralSecurityException {
        if (vault == null || keyId == null || vault.length != 16 || keyId.length != 16 ||
                allZero(vault) || allZero(keyId)) throw new GeneralSecurityException("Identity bounds");
        byte[] result = new byte[HEADER];
        System.arraycopy(MAGIC, 0, result, 0, 8);
        System.arraycopy(vault, 0, result, 8, 16);
        System.arraycopy(keyId, 0, result, 24, 16);
        return result;
    }
    private static boolean allZero(byte[] bytes) {
        int combined = 0;
        for (byte value : bytes) combined |= value;
        return combined == 0;
    }
    private static void validate(byte[] envelope, byte[] vault, byte[] keyId) throws GeneralSecurityException {
        if (envelope == null || envelope.length != BYTES ||
                !MessageDigest.isEqual(header(vault, keyId), Arrays.copyOf(envelope, HEADER)))
            throw new GeneralSecurityException("Envelope context or bounds");
    }
    public static Cipher encryption(SecretKey key, byte[] vault, byte[] keyId) throws GeneralSecurityException {
        header(vault, keyId);
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        // Provider generates the nonce. Do not accept a caller-selected nonce.
        cipher.init(Cipher.ENCRYPT_MODE, key);
        if (cipher.getIV().length != 12) throw new GeneralSecurityException("Nonce bounds");
        return cipher;
    }
    /** Caller authenticates this exact cipher, owns/wipes root after use. */
    public static byte[] finishEncryption(Cipher cipher, byte[] root, byte[] vault, byte[] keyId)
            throws GeneralSecurityException {
        if (root == null || root.length != 32 || !"AES/GCM/NoPadding".equals(cipher.getAlgorithm()) ||
                cipher.getIV().length != 12) throw new GeneralSecurityException("Root or cipher bounds");
        byte[] aad = header(vault, keyId);
        cipher.updateAAD(aad); // Only after authorization of this exact cipher.
        byte[] body = cipher.doFinal(root);
        if (body.length != 48) throw new GeneralSecurityException("Tag bounds");
        byte[] output = new byte[BYTES];
        System.arraycopy(header(vault, keyId), 0, output, 0, HEADER);
        System.arraycopy(cipher.getIV(), 0, output, HEADER, 12);
        System.arraycopy(body, 0, output, HEADER + 12, 48);
        return output;
    }
    public static Cipher decryption(SecretKey key, byte[] envelope, byte[] vault, byte[] keyId)
            throws GeneralSecurityException {
        validate(envelope, vault, keyId);
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(128, envelope, HEADER, 12));
        return cipher;
    }
    /** Caller authenticates this exact cipher. Returned root must be scoped/wiped. */
    public static byte[] finishDecryption(Cipher cipher, byte[] envelope, byte[] vault, byte[] keyId)
            throws GeneralSecurityException {
        validate(envelope, vault, keyId);
        if (!"AES/GCM/NoPadding".equals(cipher.getAlgorithm()) ||
                !MessageDigest.isEqual(cipher.getIV(), Arrays.copyOfRange(envelope, HEADER, HEADER + 12)))
            throw new GeneralSecurityException("Cipher mismatch");
        cipher.updateAAD(Arrays.copyOf(envelope, HEADER));
        byte[] root = cipher.doFinal(envelope, HEADER + 12, 48);
        if (root.length != 32) { Arrays.fill(root, (byte)0); throw new GeneralSecurityException("Root bounds"); }
        return root;
    }
}
