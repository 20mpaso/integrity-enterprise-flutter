package mw.integrity.business;
import android.content.Intent;
import android.graphics.*;
import android.graphics.pdf.PdfDocument;
import android.os.Bundle;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;
import android.print.*;
import android.util.AtomicFile;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
/** Platform services only. UI and business rules are Flutter/Dart. */
public class MainActivity extends FlutterActivity {
 private static final int LIMIT=20*1024*1024,EXPORT=501,IMPORT=502;
 private CloudVault cloudVault;
 private final PaymentCamera paymentCamera=new PaymentCamera();
 private MethodChannel.Result photoReply;
 private MethodChannel.Result pending;private File exportFile;private AtomicFile database;
 @Override protected void onNewIntent(Intent intent){super.onNewIntent(intent);setIntent(intent);}
 @Override public void configureFlutterEngine(FlutterEngine engine){
  super.configureFlutterEngine(engine);cloudVault=new CloudVault(this);database=new AtomicFile(new File(getFilesDir(),"integrity-v1.json"));
  new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),"mw.integrity.business/device").setMethodCallHandler((call,result)->{
   try{switch(call.method){
    case "configureNotifications":NotificationJobs.configure(this,call.argument("token"),call.argument("scope"));result.success(null);break;
    case "showNotifications":String config=NotificationJobs.config(this);if(config!=null)NotificationJobs.show(this,new org.json.JSONArray((String)call.argument("items")),new org.json.JSONObject(config).getString("token"));result.success(null);break;
    case "takeNotificationTap":boolean tapped="mw.integrity.NOTIFICATIONS".equals(getIntent().getAction());if(tapped)getIntent().setAction(Intent.ACTION_MAIN);result.success(tapped);break;
    case "capturePaymentProof":if(photoReply!=null)throw new IOException("Finish the current photo first.");photoReply=result;try{paymentCamera.start(this);}catch(Exception e){photoReply=null;throw e;}break;
    case "selectPaymentProof":if(photoReply!=null)throw new IOException("Finish the current photo first.");photoReply=result;try{paymentCamera.gallery(this);}catch(Exception e){photoReply=null;throw e;}break;
    case "secureLoad":result.success(cloudVault.read(call.argument("key")));break;
    case "secureSave":cloudVault.write(call.argument("key"),call.argument("content"));result.success(null);break;
    case "secureDelete":if("session".equals(call.argument("key")))NotificationJobs.stop(this);cloudVault.delete(call.argument("key"));result.success(null);break;
    case "load":try{result.success(new String(readLimited(database.openRead()),StandardCharsets.UTF_8));}catch(FileNotFoundException e){result.success(null);}break;
    case "save":String raw=call.argument("content");byte[] bytes=raw.getBytes(StandardCharsets.UTF_8);if(bytes.length>LIMIT)throw new IOException("Records exceed 20 MB. Export a backup.");FileOutputStream out=null;try{out=database.startWrite();out.write(bytes);database.finishWrite(out);}catch(Exception e){if(out!=null)database.failWrite(out);throw e;}result.success(null);break;
    case "import":case "export":
     if(pending!=null)throw new IOException("Finish the current file operation first.");Intent i;
     if(call.method.equals("export")){String content=call.argument("content");byte[] data=content.getBytes(StandardCharsets.UTF_8);if(data.length>LIMIT)throw new IOException("Export exceeds 20 MB.");exportFile=new File(getCacheDir(),"pending-flutter-export");try(FileOutputStream f=new FileOutputStream(exportFile)){f.write(data);}i=new Intent(Intent.ACTION_CREATE_DOCUMENT);i.setType(call.argument("mime"));String name=call.argument("name");i.putExtra(Intent.EXTRA_TITLE,name.replaceAll("[^a-zA-Z0-9._-]","_"));}
     else{i=new Intent(Intent.ACTION_OPEN_DOCUMENT);i.setType("*/*");i.putExtra(Intent.EXTRA_MIME_TYPES,new String[]{"application/json","text/plain","application/octet-stream"});}
     i.addCategory(Intent.CATEGORY_OPENABLE);pending=result;try{startActivityForResult(i,call.method.equals("export")?EXPORT:IMPORT);}catch(Exception e){pending=null;throw e;}break;
    case "shareReceipt":ReceiptImages.share(this,call.argument("title"),call.argument("phone"),call.argument("pages"));result.success(null);break;
    case "share":Intent share=new Intent(Intent.ACTION_SEND);share.setType("text/plain");share.putExtra(Intent.EXTRA_TEXT,(String)call.argument("text"));startActivity(Intent.createChooser(share,"Share receipt"));result.success(null);break;
    case "printReceipt":PrintManager receipts=(PrintManager)getSystemService(PRINT_SERVICE);receipts.print(call.argument("title"),new ReceiptPrintAdapter(call.argument("title"),call.argument("pages")),new PrintAttributes.Builder().setMediaSize(PrintAttributes.MediaSize.ISO_A4).build());result.success(null);break;
    case "print":String title=call.argument("title"),text=call.argument("text");PrintManager pm=(PrintManager)getSystemService(PRINT_SERVICE);pm.print(title,new BusinessPrintAdapter(title,text),new PrintAttributes.Builder().setMediaSize(PrintAttributes.MediaSize.ISO_A4).setMinMargins(new PrintAttributes.Margins(250,250,250,250)).build());result.success(null);break;
    default:result.notImplemented();
   }}catch(Exception e){result.error("device_io",e.getMessage(),null);}
  });
 }
 private byte[] readLimited(InputStream source)throws IOException{if(source==null)throw new IOException("Cannot open file.");try(InputStream in=source;ByteArrayOutputStream out=new ByteArrayOutputStream()){byte[] b=new byte[8192];int n,total=0;while((n=in.read(b))!=-1){total+=n;if(total>LIMIT)throw new IOException("File exceeds 20 MB.");out.write(b,0,n);}return out.toByteArray();}}
 @Override protected void onActivityResult(int req,int code,Intent data){super.onActivityResult(req,code,data);if(req==PaymentCamera.REQUEST||req==PaymentCamera.GALLERY){MethodChannel.Result r=photoReply;photoReply=null;if(r==null){paymentCamera.discard();return;}try{if(code==RESULT_OK){if(req==PaymentCamera.GALLERY){if(data==null||data.getData()==null)r.success(null);else r.success(paymentCamera.selected(this,data.getData()));}else r.success(paymentCamera.finish());}else{paymentCamera.discard();r.success(null);}}catch(Exception e){r.error("camera_io",e.getMessage(),null);}return;}if(req!=EXPORT&&req!=IMPORT)return;MethodChannel.Result reply=pending;pending=null;if(reply==null)return;if(code!=RESULT_OK||data==null||data.getData()==null){reply.success(req==EXPORT?false:null);return;}try{if(req==IMPORT){reply.success(new String(readLimited(getContentResolver().openInputStream(data.getData())),StandardCharsets.UTF_8));}else{try(OutputStream out=getContentResolver().openOutputStream(data.getData(),"wt")){if(out==null)throw new IOException("Cannot write to selected file.");out.write(readLimited(new FileInputStream(exportFile)));}exportFile.delete();reply.success(true);}}catch(Exception e){reply.error("file_io",e.getMessage(),null);}}
 private class BusinessPrintAdapter extends PrintDocumentAdapter{
  final String title,text;final ArrayList<String> lines=new ArrayList<>();final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);int pages;
  BusinessPrintAdapter(String title,String text){this.title=title;this.text=text;}
  @Override public void onLayout(PrintAttributes oldA,PrintAttributes newA,CancellationSignal cancel,LayoutResultCallback callback,Bundle extras){if(cancel.isCanceled()){callback.onLayoutCancelled();return;}lines.clear();paint.setTextSize(11);paint.setTypeface(Typeface.create("sans-serif",Typeface.NORMAL));for(String original:text.split("\n",-1)){String rest=original;if(rest.isEmpty()){lines.add("");continue;}while(!rest.isEmpty()){int count=paint.breakText(rest,true,499,null);if(count==0)count=1;if(count<rest.length()){int space=rest.lastIndexOf(' ',count);if(space>count/2)count=space;}lines.add(rest.substring(0,count));rest=rest.substring(count).trim();}}pages=Math.max(1,(lines.size()+37)/38);callback.onLayoutFinished(new PrintDocumentInfo.Builder(title+".pdf").setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT).setPageCount(pages).build(),true);}
  @Override public void onWrite(PageRange[] ranges,ParcelFileDescriptor dest,CancellationSignal cancel,WriteResultCallback callback){PdfDocument pdf=new PdfDocument();ArrayList<PageRange> written=new ArrayList<>();try{Bitmap logo=null;try(InputStream in=getAssets().open("flutter_assets/assets/logo.png")){logo=BitmapFactory.decodeStream(in);}catch(Exception ignored){}
   for(int p=0;p<pages;p++){boolean include=false;for(PageRange r:ranges)if(p>=r.getStart()&&p<=r.getEnd())include=true;if(!include)continue;if(cancel.isCanceled()){callback.onWriteCancelled();return;}
    PdfDocument.Page page=pdf.startPage(new PdfDocument.PageInfo.Builder(595,842,p+1).create());Canvas c=page.getCanvas();paint.setColor(Color.rgb(20,92,67));c.drawRect(0,0,595,12,paint);
    if(logo!=null){float width=84,height=84f*logo.getHeight()/logo.getWidth();if(height>72){width*=72/height;height=72;}c.drawBitmap(logo,null,new RectF(48,28,48+width,28+height),null);}
    paint.setTypeface(Typeface.create("sans-serif",Typeface.BOLD));paint.setTextSize(17);c.drawText(title,150,60,paint);paint.setColor(Color.LTGRAY);c.drawLine(48,114,547,114,paint);
    int first=p*38,last=Math.min(lines.size(),first+38);float y=140;for(int j=first;j<last;j++){String line=lines.get(j);boolean total=line.startsWith("TOTAL PAID:");paint.setTextSize(total?12:11);paint.setTypeface(Typeface.create("sans-serif",total?Typeface.BOLD:Typeface.NORMAL));if(total){paint.setColor(Color.rgb(20,92,67));c.drawRoundRect(42,y-14,553,y+6,4,4,paint);paint.setColor(Color.WHITE);}else paint.setColor(Color.rgb(25,45,36));c.drawText(line,48,y,paint);y+=16;}
    paint.setTextSize(9);paint.setColor(Color.GRAY);paint.setTypeface(Typeface.DEFAULT);c.drawText("Integrity Enterprise  |  "+(p+1)+" / "+pages,48,810,paint);pdf.finishPage(page);written.add(new PageRange(p,p));
   }try(FileOutputStream output=new FileOutputStream(dest.getFileDescriptor())){pdf.writeTo(output);}callback.onWriteFinished(written.toArray(new PageRange[0]));}catch(Exception e){callback.onWriteFailed(e.getMessage());}finally{pdf.close();}}
 }
}
