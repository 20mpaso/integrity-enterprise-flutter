package mw.integrity.business;
import android.content.*;
import android.database.*;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import java.io.*;
public class ReceiptProvider extends ContentProvider {
 public boolean onCreate(){return true;}
 private File file(Uri uri) throws FileNotFoundException {
  if(uri.getPathSegments().size()!=1||!uri.getLastPathSegment().matches("receipt-[0-9a-f-]+\\.png"))throw new FileNotFoundException();
  File f=new File(new File(getContext().getCacheDir(),"receipts"),uri.getLastPathSegment());
  if(!f.isFile())throw new FileNotFoundException();return f;
 }
 public String getType(Uri uri){return "image/png";}
 public ParcelFileDescriptor openFile(Uri uri,String mode) throws FileNotFoundException {if(!"r".equals(mode))throw new FileNotFoundException();return ParcelFileDescriptor.open(file(uri),ParcelFileDescriptor.MODE_READ_ONLY);}
 public Cursor query(Uri uri,String[] projection,String selection,String[] args,String sort){
  try {File f=file(uri);String[] cols=projection==null?new String[]{OpenableColumns.DISPLAY_NAME,OpenableColumns.SIZE}:projection;MatrixCursor c=new MatrixCursor(cols);Object[] row=new Object[cols.length];for(int n=0;n<cols.length;n++)row[n]=OpenableColumns.DISPLAY_NAME.equals(cols[n])?f.getName():OpenableColumns.SIZE.equals(cols[n])?f.length():null;c.addRow(row);return c;}catch(FileNotFoundException e){return null;}
 }
 public Uri insert(Uri u,ContentValues v){throw new UnsupportedOperationException();}
 public int update(Uri u,ContentValues v,String s,String[] a){throw new UnsupportedOperationException();}
 public int delete(Uri u,String s,String[] a){throw new UnsupportedOperationException();}
}
