package mw.integrity.business;

import android.app.Activity;
import android.content.*;
import android.net.Uri;
import java.io.*;
import java.util.*;

/** Shares the exact Flutter-rendered receipt pages. WhatsApp controls final Send. */
public final class ReceiptImages {
 public static void share(Activity activity,String title,String phone,List<byte[]> pages) throws IOException {
  if(phone==null||!phone.matches("[1-9][0-9]{7,14}"))throw new IOException("Enter a valid WhatsApp number.");
  validate(pages);
  String pkg="com.whatsapp";
  try{activity.getPackageManager().getPackageInfo(pkg,0);}catch(Exception e){pkg="com.whatsapp.w4b";try{activity.getPackageManager().getPackageInfo(pkg,0);}catch(Exception missing){throw new IOException("Install WhatsApp or WhatsApp Business to share these images.");}}
  File dir=new File(activity.getCacheDir(),"receipts");if(!dir.exists()&&!dir.mkdirs())throw new IOException("Receipt image could not be saved.");
  File[] old=dir.listFiles();if(old!=null)for(File file:old)if(file.lastModified()<System.currentTimeMillis()-86400000L)file.delete();
  ArrayList<Uri> uris=new ArrayList<>();
  for(byte[] page:pages){File file=new File(dir,"receipt-"+UUID.randomUUID()+".png");try(FileOutputStream out=new FileOutputStream(file)){out.write(page);}uris.add(Uri.parse("content://"+activity.getPackageName()+".receipts/"+file.getName()));}
  Intent share=new Intent(pages.size()==1?Intent.ACTION_SEND:Intent.ACTION_SEND_MULTIPLE).setType("image/png").setPackage(pkg);
  if(uris.size()==1)share.putExtra(Intent.EXTRA_STREAM,uris.get(0));else share.putParcelableArrayListExtra(Intent.EXTRA_STREAM,uris);
  ClipData clip=ClipData.newRawUri("Receipt",uris.get(0));for(int i=1;i<uris.size();i++)clip.addItem(new ClipData.Item(uris.get(i)));share.setClipData(clip);share.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
  // Best-effort, undocumented recipient hint; user verifies destination in WhatsApp.
  share.putExtra("jid",phone+"@s.whatsapp.net");share.putExtra(Intent.EXTRA_TEXT,title);activity.startActivity(share);
 }
 static void validate(List<byte[]> pages)throws IOException{
  if(pages==null||pages.isEmpty()||pages.size()>100)throw new IOException("Receipt pages are missing.");
  long total=0;for(byte[] page:pages){if(page==null||page.length<8||page[0]!=(byte)137||page[1]!=80||page[2]!=78||page[3]!=71)throw new IOException("Invalid receipt image.");total+=page.length;}
  if(total>40*1024*1024)throw new IOException("Receipt images exceed 40 MB.");
 }
}
