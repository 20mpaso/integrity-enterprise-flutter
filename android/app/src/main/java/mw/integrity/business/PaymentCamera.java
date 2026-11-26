package mw.integrity.business;
import android.app.Activity;
import android.content.*;
import android.graphics.*;
import android.media.ExifInterface;
import android.net.Uri;
import android.provider.MediaStore;
import java.io.*;
import java.util.UUID;
final class PaymentCamera {
 static final int REQUEST=503,GALLERY=504;
 private File file;
 void start(Activity activity)throws IOException {
  File dir=new File(activity.getCacheDir(),"payment-camera");if(!dir.exists()&&!dir.mkdirs())throw new IOException("Cannot open payment camera.");
  file=new File(dir,UUID.randomUUID()+".jpg");if(!file.createNewFile())throw new IOException("Cannot prepare camera.");
  Uri uri=Uri.parse("content://"+activity.getPackageName()+".payment-camera/"+file.getName());
  Intent intent=new Intent(MediaStore.ACTION_IMAGE_CAPTURE).putExtra(MediaStore.EXTRA_OUTPUT,uri);
  intent.setClipData(ClipData.newRawUri("Payment photo",uri));intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
  try{activity.startActivityForResult(intent,REQUEST);}catch(Exception e){discard();throw new IOException("No camera app is available. Install or enable a camera app.");}
 }
 void gallery(Activity activity) {
  Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE);
  activity.startActivityForResult(intent,GALLERY);
 }
 byte[] selected(Activity activity,Uri uri)throws IOException {
  File dir=new File(activity.getCacheDir(),"payment-camera");if(!dir.exists()&&!dir.mkdirs())throw new IOException("Cannot open selected photo.");
  file=new File(dir,UUID.randomUUID()+".image");
  try(InputStream in=activity.getContentResolver().openInputStream(uri);OutputStream out=new FileOutputStream(file)){
   if(in==null)throw new IOException("Photo unavailable. Choose another image.");byte[] b=new byte[8192];int n,total=0;
   while((n=in.read(b))!=-1){total+=n;if(total>30*1024*1024)throw new IOException("Choose an image smaller than 30 MB.");out.write(b,0,n);}
  }catch(IOException e){discard();throw e;}
  return finish();
 }
 byte[] finish()throws IOException {
  if(file==null||!file.isFile())throw new IOException("Photo not available. Retake it.");
  try {
   BitmapFactory.Options bounds=new BitmapFactory.Options();bounds.inJustDecodeBounds=true;BitmapFactory.decodeFile(file.getPath(),bounds);
   if(bounds.outWidth<1||bounds.outHeight<1)throw new IOException("Camera did not save a photo. Retake it.");
   BitmapFactory.Options opt=new BitmapFactory.Options();opt.inSampleSize=1;while(Math.max(bounds.outWidth,bounds.outHeight)/opt.inSampleSize>2200)opt.inSampleSize*=2;
   Bitmap bitmap=BitmapFactory.decodeFile(file.getPath(),opt);if(bitmap==null)throw new IOException("Cannot read photo.");
   Matrix matrix=new Matrix();int orientation=1;try{orientation=new ExifInterface(file.getPath()).getAttributeInt(ExifInterface.TAG_ORIENTATION,1);}catch(IOException ignored){}
   switch(orientation){case 2:matrix.setScale(-1,1);break;case 3:matrix.setRotate(180);break;case 4:matrix.setScale(1,-1);break;case 5:matrix.setRotate(90);matrix.postScale(-1,1);break;case 6:matrix.setRotate(90);break;case 7:matrix.setRotate(270);matrix.postScale(-1,1);break;case 8:matrix.setRotate(270);break;}
   Bitmap rotated=Bitmap.createBitmap(bitmap,0,0,bitmap.getWidth(),bitmap.getHeight(),matrix,true);if(rotated!=bitmap){bitmap.recycle();bitmap=rotated;}
   float scale=Math.min(1f,1600f/Math.max(bitmap.getWidth(),bitmap.getHeight()));if(scale<1){Bitmap small=Bitmap.createScaledBitmap(bitmap,Math.round(bitmap.getWidth()*scale),Math.round(bitmap.getHeight()*scale),true);bitmap.recycle();bitmap=small;}
   byte[] result=null;for(int quality=85;quality>=40;quality-=15){ByteArrayOutputStream out=new ByteArrayOutputStream();bitmap.compress(Bitmap.CompressFormat.JPEG,quality,out);result=out.toByteArray();if(result.length<=1048576)break;}bitmap.recycle();
   if(result==null||result.length>1048576)throw new IOException("Photo is too large. Retake it closer to the payment details.");return result;
  }finally{discard();}
 }
 void discard(){if(file!=null)file.delete();file=null;}
}
