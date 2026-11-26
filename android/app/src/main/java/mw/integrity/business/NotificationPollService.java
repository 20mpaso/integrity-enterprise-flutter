package mw.integrity.business;
import android.app.job.*;
import android.os.Handler;
import android.os.Looper;
import org.json.*;
import java.net.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
public class NotificationPollService extends JobService {
 private volatile Object activeRun;
 private volatile HttpURLConnection activeConnection;
 @Override public boolean onStartJob(JobParameters params){
  final Object run=new Object();activeRun=run;
  new Thread(()->{
   boolean retry=false;HttpURLConnection connection=null;
   try{
    String config=NotificationJobs.config(this);if(config==null)return;String token=new JSONObject(config).getString("token");
    connection=(HttpURLConnection)new URL("https://jpyudgybisrpojbatxuz.supabase.co/rest/v1/rpc/integrity_notification_poll").openConnection();activeConnection=connection;
    connection.setConnectTimeout(12000);connection.setReadTimeout(12000);connection.setRequestMethod("POST");connection.setDoOutput(true);
    connection.setRequestProperty("apikey","sb_publishable_Wozr6D0vfnBk2rqC0SE6zg_l-Xt1PRe");connection.setRequestProperty("Content-Type","application/json");
    try(OutputStream out=connection.getOutputStream()){out.write(new JSONObject().put("p_token",token).toString().getBytes(StandardCharsets.UTF_8));}
    if(connection.getResponseCode()!=200){retry=true;return;}
    ByteArrayOutputStream buffer=new ByteArrayOutputStream();try(InputStream in=connection.getInputStream()){byte[] bytes=new byte[4096];int n;while((n=in.read(bytes))!=-1){if(buffer.size()+n>512*1024)throw new IOException("Response too large");buffer.write(bytes,0,n);}}
    JSONObject result=new JSONObject(buffer.toString("UTF-8"));
    if(activeRun==run){if(result.optBoolean("active"))NotificationJobs.show(this,result.getJSONArray("notifications"),token);else NotificationJobs.stopIfToken(this,token);}
   }catch(Exception ignored){retry=true;}
   finally{if(connection!=null)connection.disconnect();final boolean again=retry;if(activeRun==run)new Handler(Looper.getMainLooper()).post(()->{if(activeRun==run)jobFinished(params,again);});}
  },"integrity-notifications").start();return true;
 }
 @Override public boolean onStopJob(JobParameters params){activeRun=null;HttpURLConnection c=activeConnection;if(c!=null)c.disconnect();return true;}
}
