package mw.integrity.business;
import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.AtomicFile;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
/** Encrypted app-private cloud state, deliberately separate from the legacy ledger. */
final class CloudVault {
 private final Context context;
 CloudVault(Context context){this.context=context;}
 private AtomicFile file(String name)throws Exception{
  if(name==null||!name.matches("[A-Za-z0-9_.-]{1,180}"))throw new IOException("Invalid storage name.");
  return new AtomicFile(new File(context.getNoBackupFilesDir(),"cloud-"+name));
 }
 private SecretKey key()throws Exception{
  KeyStore store=KeyStore.getInstance("AndroidKeyStore");store.load(null);
  if(!store.containsAlias("integrity-cloud-v1")){
   KeyGenerator generator=KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore");
   generator.init(new KeyGenParameterSpec.Builder("integrity-cloud-v1",KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
    .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());generator.generateKey();
  }
  return (SecretKey)store.getKey("integrity-cloud-v1",null);
 }
 synchronized String read(String name)throws Exception{
  AtomicFile file=file(name);byte[] data;
  try(InputStream in=file.openRead();ByteArrayOutputStream buffer=new ByteArrayOutputStream()){
   byte[] chunk=new byte[8192];int count,total=0;while((count=in.read(chunk))!=-1){total+=count;if(total>25*1024*1024)throw new IOException("Offline cache exceeds limit.");buffer.write(chunk,0,count);}data=buffer.toByteArray();
  }catch(FileNotFoundException e){return null;}
  if(data.length<29||data[0]!=1)throw new IOException("Offline records need recovery.");
  Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");cipher.init(Cipher.DECRYPT_MODE,key(),new GCMParameterSpec(128,java.util.Arrays.copyOfRange(data,1,13)));
  cipher.updateAAD(name.getBytes(StandardCharsets.UTF_8));
  return new String(cipher.doFinal(data,13,data.length-13),StandardCharsets.UTF_8);
 }
 synchronized void write(String name,String text)throws Exception{
  AtomicFile file=file(name);byte[] raw=text.getBytes(StandardCharsets.UTF_8);
  if(raw.length>20*1024*1024)throw new IOException("Offline records exceed limit. Sync pending records first.");
  Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");cipher.init(Cipher.ENCRYPT_MODE,key());cipher.updateAAD(name.getBytes(StandardCharsets.UTF_8));
  byte[] encrypted=cipher.doFinal(raw);FileOutputStream out=null;
  try{out=file.startWrite();out.write(1);out.write(cipher.getIV());out.write(encrypted);file.finishWrite(out);}catch(Exception e){if(out!=null)file.failWrite(out);throw e;}
 }
 synchronized void delete(String name)throws Exception{file(name).delete();}
}
