package mw.integrity.business;
import android.graphics.*;
import android.graphics.pdf.PdfDocument;
import android.os.*;
import android.print.*;
import java.io.*;
import java.util.*;
/** Prints the exact receipt artwork, one image per PDF page. */
public final class ReceiptPrintAdapter extends PrintDocumentAdapter {
 private final String title;private final List<byte[]> pages;
 ReceiptPrintAdapter(String title,List<byte[]> pages)throws IOException{ReceiptImages.validate(pages);this.title=title;this.pages=pages;}
 @Override public void onLayout(PrintAttributes oldA,PrintAttributes newA,CancellationSignal cancel,LayoutResultCallback callback,Bundle extras){
  if(cancel.isCanceled()){callback.onLayoutCancelled();return;}
  callback.onLayoutFinished(new PrintDocumentInfo.Builder(title).setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT).setPageCount(pages.size()).build(),true);
 }
 @Override public void onWrite(PageRange[] ranges,ParcelFileDescriptor dest,CancellationSignal cancel,WriteResultCallback callback){
  PdfDocument pdf=new PdfDocument();
  try(FileOutputStream out=new FileOutputStream(dest.getFileDescriptor())){
   ArrayList<PageRange> written=new ArrayList<>();
   for(int n=0;n<pages.size();n++){
    if(cancel.isCanceled()){callback.onWriteCancelled();return;}
    boolean requested=false;for(PageRange range:ranges)if(n>=range.getStart()&&n<=range.getEnd())requested=true;if(!requested)continue;
    byte[] raw=pages.get(n);Bitmap image=BitmapFactory.decodeByteArray(raw,0,raw.length);if(image==null)throw new IOException("Cannot read receipt image.");
    PdfDocument.Page page=pdf.startPage(new PdfDocument.PageInfo.Builder(595,842,n+1).create());float scale=Math.min(575f/image.getWidth(),822f/image.getHeight());float w=image.getWidth()*scale,h=image.getHeight()*scale;
    page.getCanvas().drawBitmap(image,null,new RectF((595-w)/2,10,(595+w)/2,10+h),new Paint(Paint.FILTER_BITMAP_FLAG));image.recycle();pdf.finishPage(page);written.add(new PageRange(n,n));
   }
   pdf.writeTo(out);callback.onWriteFinished(written.toArray(new PageRange[0]));
  }catch(Exception e){callback.onWriteFailed(e.getMessage());}finally{pdf.close();}
 }
}
